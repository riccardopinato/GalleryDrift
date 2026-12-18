import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gallerydrift/search/visual_index.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const ml = MethodChannel('google_mlkit_image_labeler');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory sandbox;
  late VisualIndex index;
  late File cacheFile;
  late bool failTemp;
  late bool failClose;
  late bool failPersist;
  late int opens;
  late int closes;

  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('gallery-visual-index-');
    cacheFile = File('${sandbox.path}/gallerydrift_visual_index_v1.json');
    failTemp = failClose = failPersist = false;
    opens = closes = 0;
    messenger.setMockMethodCallHandler(paths, (call) async {
      switch (call.method) {
        case 'getTemporaryDirectory':
          opens++;
          if (failTemp) throw PlatformException(code: 'SYNTHETIC_TEMP');
          return sandbox.path;
        case 'getApplicationSupportDirectory':
          return failPersist ? '${sandbox.path}/absent' : sandbox.path;
        default:
          throw StateError('Unexpected path lookup: ${call.method}');
      }
    });
    messenger.setMockMethodCallHandler(ml, (call) async {
      expect(call.method, 'vision#closeImageLabelDetector');
      closes++;
      if (failClose) throw PlatformException(code: 'SYNTHETIC_CLOSE');
      return null;
    });
    index = VisualIndex();
    await index.load();
  });

  tearDown(() async {
    index.dispose();
    messenger.setMockMethodCallHandler(paths, null);
    messenger.setMockMethodCallHandler(ml, null);
    await sandbox.delete(recursive: true);
  });

  test('a temp provider error returns search controls and permits retry',
      () async {
    final running = <bool>[];
    index.addListener(() => running.add(index.isRunning));
    failTemp = true;
    await index.index(const []);
    expect(running, [true, false]);
    expect(index.isRunning, isFalse);
    expect(index.errors, 1);
    expect(closes, 0);
    expect(await cacheFile.exists(), isFalse);

    failTemp = false;
    await index.index(const []);
    expect(index.isRunning, isFalse);
    expect(index.errors, 0);
    expect(opens, 2);
    expect(closes, 1);
    expect(await cacheFile.exists(), isTrue);
    await index.clear();
    expect(await cacheFile.exists(), isFalse);
  });

  test('a native close error still persists and unlocks controls', () async {
    failClose = true;
    await index.index(const []);
    expect(index.isRunning, isFalse);
    expect(index.errors, 1);
    expect(await cacheFile.exists(), isTrue);

    failClose = false;
    await index.index(const []);
    expect(index.isRunning, isFalse);
    expect(index.errors, 0);
    expect(closes, 2);
  });

  test('a write failure unlocks the index without replacing the prior cache',
      () async {
    await index.index(const []);
    final original = await cacheFile.readAsString();
    failPersist = true;
    await index.index(const []);
    expect(index.isRunning, isFalse);
    expect(index.errors, 1);
    expect(await cacheFile.readAsString(), original);

    failPersist = false;
    await index.index(const []);
    expect(index.isRunning, isFalse);
    expect(index.errors, 0);
    expect(closes, 3);
  });
}
