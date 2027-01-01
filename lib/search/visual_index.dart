import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_image_labeling/google_mlkit_image_labeling.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';

/// Give one awaited native image operation an exclusively allocated local
/// input path. Never scan/delete cache siblings or recursively delete entries.
Future<T> withVisualIndexInput<T>(
  Directory cache,
  List<int> bytes,
  Future<T> Function(File) use,
) async {
  final directory = await cache.createTemp('gallerydrift_mlkit_');
  final input = File('${directory.path}/input.jpg');
  var created = false;
  try {
    await input.create(exclusive: true);
    created = true;
    await input.writeAsBytes(bytes, flush: true);
    // Keep the file alive until the native operation finishes (or fails).
    return await use(input);
  } finally {
    if (await FileSystemEntity.type(directory.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw FileSystemException('Visual input directory changed', directory.path);
    }
    final type = await FileSystemEntity.type(input.path, followLinks: false);
    if (created && type == FileSystemEntityType.file) {
      await input.delete();
    } else if (type != FileSystemEntityType.notFound) {
      throw FileSystemException('Visual input entry changed', input.path);
    }
    // Not recursive: unexpected contents remain untouched.
    await directory.delete();
  }
}

/// Explicit, foreground, cancelable on-device image labeling.
class VisualIndex extends ChangeNotifier {
  VisualIndex({Future<void> Function(File, File)? replaceIndexFile})
      : _replaceIndexFile = replaceIndexFile ?? _replaceFile;

  static Future<void> _replaceFile(File staging, File target) async {
    // Android app-private storage: use replacement rename without first
    // deleting the valid derived index. No guarantee for arbitrary providers.
    await staging.rename(target.path);
  }

  final Future<void> Function(File, File) _replaceIndexFile;
  Future<void> _storageTail = Future<void>.value();
  int _storageEpoch = 0;
  int _pendingMutations = 0;
  // A partial Clear may already have removed the primary file. Until its
  // retry confirms both owned paths absent, never recreate that file from
  // the retained last-known labels.
  bool _clearUncertain = false;

  Future<T> _withStorage<T>(Future<T> Function() action) {
    final result = _storageTail.then((_) => action());
    // A failed operation must not poison the subsequent queue.
    _storageTail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }
  static const modelVersion = 'mlkit-base-v1';
  final Map<String, _Record> _entries = {};
  bool _loaded = false;
  bool _loadUnavailable = false;
  bool _running = false;
  bool _cancel = false;
  bool _disposed = false;
  int _requestEpoch = 0;
  int progress = 0;
  int total = 0;
  int errors = 0;

  bool get isRunning => _running;
  bool get loadUnavailable => _loadUnavailable;
  bool isIndexed(AssetEntity asset) =>
      _entries[asset.id]?.revision == asset.modifiedDateTime.millisecondsSinceEpoch;

  void _emit() { if (!_disposed) notifyListeners(); }

  List<String> labelsFor(AssetEntity asset) {
    final record = _entries[asset.id];
    return record != null &&
        record.revision == asset.modifiedDateTime.millisecondsSinceEpoch
      ? record.labels : const [];
  }

  Future<File> _file() async {
    final root = await getApplicationSupportDirectory();
    return File('${root.path}/gallerydrift_visual_index_v1.json');
  }

  /// Optional startup/search preload. Strict [load] still propagates storage
  /// failures to mutation callers, which must not overwrite an unread index.
  Future<void> preload() async {
    try {
      await load();
    } catch (_) {
      // load() has published the retryable unavailable state.
    }
  }

  Future<void> load() => _withStorage(() async {
    if (_loaded) return;
    final epoch = _storageEpoch;
    try {
      final f = await _file();
      if (epoch != _storageEpoch) return;
      final exists = await f.exists();
      if (epoch != _storageEpoch) return;
      if (!exists) {
        // File.exists alone is not proof of absence. Confirm that the
        // app-private directory is readable and contains no such entry.
        final fileName = f.uri.pathSegments.last;
        final present = await f.parent.list(followLinks: false).any(
          (entry) => entry.uri.pathSegments
              .where((segment) => segment.isNotEmpty).last == fileName);
        if (epoch != _storageEpoch) return;
        if (present) throw FileSystemException(
          'Visual index unavailable', f.path);
      } else {
        // Actual I/O failure is different from corrupt derived JSON.
        final bytes = await f.readAsBytes();
        if (epoch != _storageEpoch) return;
        try {
          final json = jsonDecode(utf8.decode(bytes));
          if (json is Map && json['model'] == modelVersion &&
              json['assets'] is Map) {
            for (final row in (json['assets'] as Map).entries) {
              final value = row.value;
              if (row.key is! String || value is! Map ||
                  value['revision'] is! int || value['labels'] is! List) continue;
              _entries[row.key as String] = _Record(
                value['revision'] as int,
                (value['labels'] as List).whereType<String>().toList());
            }
          }
        } on FormatException {
          // Corrupt derived cache is ignored; users can re-index safely.
          _entries.clear();
        }
      }
      if (epoch != _storageEpoch) return;
      _loaded = true;
      _loadUnavailable = false;
      _emit();
    } catch (_) {
      if (epoch == _storageEpoch) {
        _loadUnavailable = true;
        _emit();
      }
      rethrow;
    }
  });

  Future<void> _persist(int epoch) => _withStorage(() async {
    if (epoch != _storageEpoch) return;
    if (_clearUncertain) throw StateError('Visual index clear must be retried');
    final file = await _file();
    if (epoch != _storageEpoch) return;
    // The single app-owned VisualIndex serializes all staging, replacement
    // and deletion. The same staging pathname is never used concurrently.
    final staging = File('${file.path}.tmp');
    try {
      await staging.writeAsString(jsonEncode({
        'model': modelVersion,
        'assets': {
          for (final entry in _entries.entries)
            entry.key: {'revision': entry.value.revision,
              'labels': entry.value.labels},
        },
      }), flush:true);
      if (epoch != _storageEpoch) return;
      await _replaceIndexFile(staging, file);
    } finally {
      if (await staging.exists()) await staging.delete();
    }
  });

  Future<void> index(List<AssetEntity> selectedPhotos) async {
    if (_running || _disposed || _pendingMutations != 0 || _clearUncertain) return;
    final revision = _requestEpoch;
    final epoch = _storageEpoch;
    try {
      await load();
    } catch (_) {
      errors++;
      _emit();
      return;
    }
    if (_running || _disposed || _pendingMutations != 0 || _clearUncertain ||
        revision != _requestEpoch || epoch != _storageEpoch) return;
    _running = true; _cancel = false; errors = 0; progress = 0;
    // Only the currently selected album bootstrap is indexed. The gallery
    // viewer may page beyond 800; a full-library discovery pass is separate.
    final allowed = selectedPhotos.map((a) => a.id).toSet();
    _entries.removeWhere((id, _) => !allowed.contains(id));
    final work = selectedPhotos.where((asset) {
      final record = _entries[asset.id];
      return record == null ||
        record.revision != asset.modifiedDateTime.millisecondsSinceEpoch;
    }).toList();
    total = work.length;
    _emit();
    ImageLabeler? cleanupLabeler;
    try {
      final cache = await getTemporaryDirectory();
      if (_cancel || revision != _requestEpoch) return;
      final labeler = cleanupLabeler = ImageLabeler(
        options: ImageLabelerOptions(confidenceThreshold: 0.45));
      for (final asset in work) {
        if (_cancel) break;
        try {
          final bytes = await asset.thumbnailDataWithSize(
            const ThumbnailSize(384,384), quality: 83);
          if (_cancel) break;
          if (bytes == null || bytes.isEmpty) {
            errors++;
          } else {
            final labels = await withVisualIndexInput<List<ImageLabel>?>(
              cache, bytes, (tmp) async {
                if (_cancel || revision != _requestEpoch) return null;
                return await labeler.processImage(
                  InputImage.fromFilePath(tmp.path));
              },
            );
            if (_cancel || revision != _requestEpoch || labels == null) break;
            _entries[asset.id] = _Record(
              asset.modifiedDateTime.millisecondsSinceEpoch,
              labels.where((label) => label.confidence >= 0.45)
                .map((label) => label.label.toLowerCase()).toList());
          }
        } catch (_) {
          errors++;
        } finally {
          progress++;
          if (progress % 12 == 0) {
            await _persist(epoch);
          }
          _emit();
        }
      }
    } catch (_) {
      errors++;
    } finally {
      // One failure must not stop subsequent cleanup, persistence or the
      // state reset that re-enables Analyze and Clear.
      try {
        final labeler = cleanupLabeler;
        if (labeler != null) await _finishStep(labeler.close);
        if (labeler != null) await _finishStep(() => _persist(epoch));
      } finally {
        _running = false;
        _emit();
      }
    }
  }

  Future<void> _finishStep(Future<void> Function() step) async {
    try {
      await step();
    } catch (_) {
      errors++;
    }
  }

  void cancel() {
    _requestEpoch++;
    _cancel = true;
  }

  Future<void> clear() async {
    // Do not turn an unconfirmed read into an implicit empty index.
    if (_loadUnavailable) return;
    if (!_loaded) {
      try {
        await load();
      } catch (_) {
        return;
      }
      if (!_loaded || _loadUnavailable) return;
    }
    cancel();
    final clearEpoch = ++_storageEpoch;
    _clearUncertain = true;
    _pendingMutations++;
    // Freeze incoming index work immediately, but retain the last known
    // labels until persistent deletion is acknowledged. A failed Clear
    // must not show zero indexed photos while the old file can reappear.
    _loaded = true; // An already-started load cannot restore cleared labels.
    _emit();
    try {
      await _withStorage(() async {
        final f = await _file();
        final staging = File('${f.path}.tmp');
        try {
          if (await staging.exists()) await staging.delete();
        } finally {
          if (await f.exists()) await f.delete();
        }
        // File.exists() is not proof of absence after an I/O failure or
        // a non-file entry. Confirm the owned paths are absent without
        // deleting any other entry from the app-private directory.
        final names = {f.uri.pathSegments.last, staging.uri.pathSegments.last};
        final remains = await f.parent.list(followLinks: false).any(
          (entry) => names.contains(entry.uri.pathSegments
              .where((segment) => segment.isNotEmpty).last));
        if (remains) throw FileSystemException('Visual index deletion unconfirmed', f.path);
        _entries.clear();
        // An overlapping newer Clear owns the fence until its own result.
        if (clearEpoch == _storageEpoch) _clearUncertain = false;
      });
    } catch (_) {
      errors++;
    } finally {
      _pendingMutations--;
      _emit();
    }
  }

  Future<void> forget(String id) async {
    if (_clearUncertain) {
      // The confirmed trash workflow must not report metadata removal as
      // complete or persist old labels after an uncertain partial deletion.
      throw StateError('Visual index clear must be retried');
    }
    // A result from an in-progress ML pass must not reinsert a trashed photo.
    cancel();
    final epoch = _storageEpoch;
    _pendingMutations++;
    try {
      await load();
      if (epoch != _storageEpoch) return;
      _entries.remove(id);
      _emit();
      await _persist(epoch);
    } catch (_) {
      errors++;
      // The confirmed trash workflow must not mistake an unsuccessful
      // persistent metadata removal for a completed reconciliation.
      rethrow;
    } finally {
      _pendingMutations--;
      _emit();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cancel = true;
    super.dispose();
  }
}

class _Record {
  const _Record(this.revision, this.labels);
  final int revision;
  final List<String> labels;
}
