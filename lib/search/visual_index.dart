import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_image_labeling/google_mlkit_image_labeling.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';

/// Explicit, foreground, cancelable on-device image labeling.
class VisualIndex extends ChangeNotifier {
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

  Future<void> load() async {
    if (_loaded) return;
    final f = await _file();
    if (!await f.exists()) { _loaded = true; return; }
    try {
      final json = jsonDecode(await f.readAsString());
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
      _entries.clear();
    }
    _loaded = true;
    _emit();
  }

  Future<void> _persist() async {
    final file = await _file();
    final staging = File('${file.path}.tmp');
    await staging.writeAsString(jsonEncode({
      'model': modelVersion,
      'assets': {
        for (final entry in _entries.entries)
          entry.key: {'revision': entry.value.revision,
            'labels': entry.value.labels},
      },
    }), flush:true);
    if (await file.exists()) await file.delete();
    await staging.rename(file.path);
  }

  Future<void> index(List<AssetEntity> selectedPhotos) async {
    if (_running || _disposed) return;
    final revision = _requestEpoch;
    await load();
    if (_running || _disposed || revision != _requestEpoch) return;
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
            await _persist();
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
        if (labeler != null) await _finishStep(_persist);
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
    if (_running) return;
    _entries.clear();
    final f = await _file();
    if (await f.exists()) await f.delete();
    _emit();
  }

  void forget(String id) {
    _entries.remove(id);
    _emit();
    unawaited(_persist());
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
