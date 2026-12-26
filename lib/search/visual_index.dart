import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_image_labeling/google_mlkit_image_labeling.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';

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

  Future<T> _withStorage<T>(Future<T> Function() action) {
    final result = _storageTail.then((_) => action());
    // A failed operation must not poison the subsequent queue.
    _storageTail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }
  static const modelVersion = 'mlkit-base-v1';
  final Map<String, _Record> _entries = {};
  bool _loaded = false;
  bool _running = false;
  bool _cancel = false;
  bool _disposed = false;
  int _requestEpoch = 0;
  int progress = 0;
  int total = 0;
  int errors = 0;

  bool get isRunning => _running;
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

  Future<void> load() => _withStorage(() async {
    if (_loaded) return;
    final epoch = _storageEpoch;
    final f = await _file();
    if (epoch != _storageEpoch) return;
    if (!await f.exists()) { _loaded = true; return; }
    try {
      final json = jsonDecode(await f.readAsString());
      if (epoch != _storageEpoch) return;
      if (json is! Map || json['model'] != modelVersion ||
          json['assets'] is! Map) {
        _loaded = true; return;
      }
      for (final row in (json['assets'] as Map).entries) {
        final value = row.value;
        if (row.key is! String || value is! Map ||
            value['revision'] is! int || value['labels'] is! List) continue;
        _entries[row.key as String] = _Record(
          value['revision'] as int,
          (value['labels'] as List).whereType<String>().toList());
      }
    } catch (_) {
      // Corrupt derived cache is ignored; users can re-index safely.
      if (epoch == _storageEpoch) _entries.clear();
    }
    if (epoch != _storageEpoch) return;
    _loaded = true;
    _emit();
  });

  Future<void> _persist(int epoch) => _withStorage(() async {
    if (epoch != _storageEpoch) return;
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
    if (_running || _disposed || _pendingMutations != 0) return;
    final revision = _requestEpoch;
    final epoch = _storageEpoch;
    try {
      await load();
    } catch (_) {
      errors++;
      _emit();
      return;
    }
    if (_running || _disposed || _pendingMutations != 0 ||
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
    File? cleanupInput;
    ImageLabeler? cleanupLabeler;
    try {
      final cache = await getTemporaryDirectory();
      if (_cancel || revision != _requestEpoch) return;
      final tmp = cleanupInput = File('${cache.path}/gallerydrift_mlkit_input.jpg');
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
            await tmp.writeAsBytes(bytes, flush:true);
            if (_cancel || revision != _requestEpoch) break;
            final labels = await labeler.processImage(
              InputImage.fromFilePath(tmp.path));
            if (_cancel) break;
            _entries[asset.id] = _Record(
              asset.modifiedDateTime.millisecondsSinceEpoch,
              labels.where((label) => label.confidence >= 0.45)
                .map((label) => label.label.toLowerCase()).toList());
          }
        } catch (_) {
          errors++;
        } finally {
          if (await tmp.exists()) await tmp.delete();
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
        final tmp = cleanupInput;
        if (labeler != null) await _finishStep(labeler.close);
        if (tmp != null) {
          await _finishStep(() async {
            if (await tmp.exists()) await tmp.delete();
          });
        }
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
    cancel();
    _storageEpoch++;
    _pendingMutations++;
    _entries.clear();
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
      });
    } catch (_) {
      errors++;
    } finally {
      _pendingMutations--;
      _emit();
    }
  }

  Future<void> forget(String id) async {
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
