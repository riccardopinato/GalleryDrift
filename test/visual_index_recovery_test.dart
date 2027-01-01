import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gallerydrift/search/visual_index.dart';
import 'package:photo_manager/photo_manager.dart';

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
  late bool failSupportLookup;
  Completer<void>? replaceEntered;
  Completer<void>? replaceRelease;
  late bool failRename;
  late int opens;
  late int closes;

  VisualIndex createIndex() => VisualIndex(replaceIndexFile: (staging, target) async {
    final entered = replaceEntered;
    final release = replaceRelease;
    replaceEntered = replaceRelease = null;
    if (entered != null) {
      entered.complete();
      await release!.future;
    }
    if (failRename) throw FileSystemException('SYNTHETIC_RENAME', target.path);
    await staging.rename(target.path);
  });

  Future<void> seedIndex() async {
    index.dispose();
    await cacheFile.writeAsString(jsonEncode({
      'model': VisualIndex.modelVersion,
      'assets': {
        for (final id in ['a', 'b']) id: {'revision': 1, 'labels': ['fixture']},
      },
    }));
    index = createIndex();
    await index.load();
  }

  Future<AssetEntity> seedSinglePhoto() async {
    index.dispose();
    final photo = AssetEntity(id: 'a', title: 'fixture', width: 10,
        height: 10, typeInt: 1, modifiedDateSecond: 100);
    await cacheFile.writeAsString(jsonEncode({
      'model': VisualIndex.modelVersion,
      'assets': {
        photo.id: {
          'revision': photo.modifiedDateTime.millisecondsSinceEpoch,
          'labels': ['fixture'],
        },
      },
    }));
    index = createIndex();
    await index.load();
    return photo;
  }

  Map<String, dynamic> persistedAssets() =>
      (jsonDecode(cacheFile.readAsStringSync())['assets'] as Map<String, dynamic>);

  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('gallery-visual-index-');
    cacheFile = File('${sandbox.path}/gallerydrift_visual_index_v1.json');
    failTemp = failClose = failPersist = failSupportLookup = false;
    opens = closes = 0;
    replaceEntered = replaceRelease = null;
    failRename = false;
    messenger.setMockMethodCallHandler(paths, (call) async {
      switch (call.method) {
        case 'getTemporaryDirectory':
          opens++;
          if (failTemp) throw PlatformException(code: 'SYNTHETIC_TEMP');
          return sandbox.path;
        case 'getApplicationSupportDirectory':
          if (failSupportLookup) throw PlatformException(code: 'SYNTHETIC_SUPPORT');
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
    index = createIndex();
    await index.load();
  });

  tearDown(() async {
    index.dispose();
    messenger.setMockMethodCallHandler(paths, null);
    messenger.setMockMethodCallHandler(ml, null);
    await sandbox.delete(recursive: true);
  });

  test('concurrent visual inputs survive until their own callback settles',
      () async {
    final enteredA = Completer<File>();
    final enteredB = Completer<File>();
    final releaseA = Completer<void>();
    final releaseB = Completer<void>();
    final unrelated = await File('${sandbox.path}/unrelated.jpg')
        .writeAsBytes([9]);
    final first = withVisualIndexInput(sandbox, [1, 2], (file) async {
      enteredA.complete(file);
      await releaseA.future;
      return file.readAsBytes();
    });
    final second = withVisualIndexInput(sandbox, [3, 4], (file) async {
      enteredB.complete(file);
      await releaseB.future;
      return file.readAsBytes();
    });
    final a = await enteredA.future;
    final b = await enteredB.future;
    expect(a.path, isNot(b.path));
    expect(a.parent.path, isNot(b.parent.path));
    expect(await a.readAsBytes(), [1, 2]);
    expect(await b.readAsBytes(), [3, 4]);

    releaseA.complete();
    expect(await first, [1, 2]);
    expect(await a.parent.exists(), isFalse);
    expect(await b.readAsBytes(), [3, 4]);
    releaseB.complete();
    expect(await second, [3, 4]);
    expect(await b.parent.exists(), isFalse);
    expect(await unrelated.readAsBytes(), [9]);
  });

  test('visual input failure awaits callback and cleans only its own file',
      () async {
    final entered = Completer<File>();
    final release = Completer<void>();
    final operation = withVisualIndexInput<void>(sandbox, [7], (file) async {
      entered.complete(file);
      await release.future;
      throw StateError('synthetic native failure');
    });
    final assertion = expectLater(operation, throwsStateError);
    final file = await entered.future;
    expect(await file.readAsBytes(), [7]);
    release.complete();
    await assertion;
    expect(await file.parent.exists(), isFalse);
  });

  test('visual input cleanup does not recursively remove other entries',
      () async {
    late File unrelated;
    late File input;
    await expectLater(
      withVisualIndexInput<void>(sandbox, [8], (file) async {
        input = file;
        unrelated = await File('${file.parent.path}/keep.txt')
            .writeAsString('keep');
      }),
      throwsA(isA<FileSystemException>()),
    );
    expect(await input.exists(), isFalse);
    expect(await unrelated.readAsString(), 'keep');
  });

  test('visual input cleanup refuses unexpected non-file entry', () async {
    late Directory blocker;
    await expectLater(
      withVisualIndexInput<void>(sandbox, [8], (file) async {
        await file.delete();
        blocker = await Directory(file.path).create();
      }),
      throwsA(isA<FileSystemException>()),
    );
    expect(await blocker.exists(), isTrue);
  });

  test('cancelled callback keeps input until its awaited operation settles',
      () async {
    final entered = Completer<File>();
    final release = Completer<void>();
    var cancelled = false;
    final operation = withVisualIndexInput<String?>(
      sandbox, [6], (file) async {
        entered.complete(file);
        await release.future;
        return cancelled ? null : 'labels';
      },
    );
    final file = await entered.future;
    cancelled = true;
    expect(await file.readAsBytes(), [6]);
    release.complete();
    expect(await operation, isNull);
    expect(await file.parent.exists(), isFalse);
  });

  test('visual input cleanup does not follow a replaced input symlink',
      () async {
    final original = await File('${sandbox.path}/original.jpg')
        .writeAsBytes([5]);
    late Link link;
    await expectLater(
      withVisualIndexInput<void>(sandbox, [8], (file) async {
        await file.delete();
        link = await Link(file.path).create(original.path);
      }),
      throwsA(isA<FileSystemException>()),
    );
    expect(await link.exists(), isTrue);
    expect(await original.readAsBytes(), [5]);
  }, skip: Platform.isWindows);

  test('startup preload failure preserves durable index and permits retry', () async {
    await seedIndex();
    final original = await cacheFile.readAsString();
    index.dispose();
    index = createIndex();
    failSupportLookup = true;
    await index.preload();
    expect(index.loadUnavailable, isTrue);
    expect(await cacheFile.readAsString(), original);

    await index.index(const []);
    expect(index.isRunning, isFalse);
    expect(opens, 0);
    await expectLater(index.forget('a'), throwsA(isA<PlatformException>()));
    await index.clear();
    expect(await cacheFile.readAsString(), original);

    failSupportLookup = false;
    await index.preload();
    expect(index.loadUnavailable, isFalse);
    await index.forget('a');
    expect(persistedAssets().keys, ['b']);
    expect(opens, 0);
  });

  test('non-file entry is not mistaken for an absent visual index', () async {
    index.dispose();
    final blocked = await Directory(cacheFile.path).create();
    index = createIndex();
    await index.preload();
    expect(index.loadUnavailable, isTrue);
    await index.index(const []);
    expect(opens, 0);
    expect(await blocked.exists(), isTrue);
    await blocked.delete();
    await index.preload();
    expect(index.loadUnavailable, isFalse);
  });

  test('corrupt derived JSON remains recoverable after a successful read', () async {
    index.dispose();
    await cacheFile.writeAsString('{invalid-json');
    index = createIndex();
    await index.preload();
    expect(index.loadUnavailable, isFalse);
    await index.index(const []);
    expect(persistedAssets(), isEmpty);
    expect(opens, 1);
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
  test('failed clear retains indexed state until a durable retry succeeds', () async {
    final photo = await seedSinglePhoto();
    final original = await cacheFile.readAsString();
    expect(index.isIndexed(photo), isTrue);
    expect(index.labelsFor(photo), ['fixture']);

    failSupportLookup = true;
    await index.clear();
    expect(index.errors, 1);
    expect(index.isIndexed(photo), isTrue);
    expect(index.labelsFor(photo), ['fixture']);
    expect(await cacheFile.readAsString(), original);

    failSupportLookup = false;
    await index.clear();
    expect(index.isIndexed(photo), isFalse);
    expect(index.labelsFor(photo), isEmpty);
    expect(await cacheFile.exists(), isFalse);
    index.dispose();
    index = createIndex();
    await index.load();
    expect(index.labelsFor(photo), isEmpty);
  });

  test('clear does not report absence for a non-file index entry', () async {
    final photo = await seedSinglePhoto();
    await cacheFile.delete();
    final blocker = await Directory(cacheFile.path).create();
    final unrelated = await File('${sandbox.path}/unrelated.txt')
        .writeAsString('keep');

    await index.clear();
    expect(index.errors, 1);
    expect(index.isIndexed(photo), isTrue);
    expect(await blocker.exists(), isTrue);
    expect(await unrelated.readAsString(), 'keep');

    await blocker.delete();
    await index.clear();
    expect(index.isIndexed(photo), isFalse);
    expect(await unrelated.readAsString(), 'keep');
  });

  test('partial clear fences index and forget until explicit retry', () async {
    final photo = await seedSinglePhoto();
    final stagingBlocker = await Directory('${cacheFile.path}.tmp').create();

    await index.clear();
    expect(index.errors, 1);
    expect(index.isIndexed(photo), isTrue);
    expect(await cacheFile.exists(), isFalse); // Main gone, staging remains.
    expect(await stagingBlocker.exists(), isTrue);

    await stagingBlocker.delete();
    final previousOpens = opens;
    await expectLater(index.forget(photo.id), throwsStateError);
    await index.index(const []);
    expect(opens, previousOpens);
    expect(index.isRunning, isFalse);
    expect(await cacheFile.exists(), isFalse);
    expect(index.isIndexed(photo), isTrue); // Retained, not persisted again.

    await index.clear();
    expect(index.isIndexed(photo), isFalse);
    expect(await cacheFile.exists(), isFalse);
    // Normal operations are allowed again only after confirmed Clear.
    await index.index(const []);
    expect(opens, previousOpens + 1);
    expect(persistedAssets(), isEmpty);
  });

  test('clear waits out staged forget and no old labels survive', () async {
    await seedIndex();
    final entered = replaceEntered = Completer<void>();
    final release = replaceRelease = Completer<void>();
    final forgetting = index.forget('a');
    await entered.future;
    expect(await File('${cacheFile.path}.tmp').exists(), isTrue);
    final clearing = index.clear();
    release.complete();
    await Future.wait([forgetting, clearing]);
    expect(await cacheFile.exists(), isFalse);
    expect(await File('${cacheFile.path}.tmp').exists(), isFalse);
    index.dispose();
    index = createIndex();
    await index.load();
    expect(await cacheFile.exists(), isFalse);
  });

  test('overlapping forget requests serialize and retain the second result', () async {
    await seedIndex();
    final entered = replaceEntered = Completer<void>();
    final release = replaceRelease = Completer<void>();
    final first = index.forget('a');
    await entered.future;
    final second = index.forget('b');
    release.complete();
    await Future.wait([first, second]);
    expect(persistedAssets(), isEmpty);
    expect(await File('${cacheFile.path}.tmp').exists(), isFalse);
    expect(index.errors, 0);
  });

  test('replacement failure preserves prior cache and permits retry', () async {
    await seedIndex();
    final original = await cacheFile.readAsString();
    failRename = true;
    await expectLater(index.forget('a'), throwsA(isA<FileSystemException>()));
    expect(index.errors, 1);
    expect(await cacheFile.readAsString(), original);
    expect(await File('${cacheFile.path}.tmp').exists(), isFalse);
    failRename = false;
    await index.forget('a');
    expect(persistedAssets().keys, ['b']);
  });

  test('forget storage I/O failure is reported and queue remains usable', () async {
    await seedIndex();
    failPersist = true;
    await expectLater(index.forget('a'), throwsA(isA<FileSystemException>()));
    expect(index.errors, 1);
    expect(persistedAssets().keys, ['a', 'b']);
    failPersist = false;
    await index.forget('b');
    expect(persistedAssets(), isEmpty);
  });
  test('clear cancels a running pass with a pending final replacement', () async {
    final entered = replaceEntered = Completer<void>();
    final release = replaceRelease = Completer<void>();
    final indexing = index.index(const []);
    await entered.future;
    expect(index.isRunning, isTrue);
    final clearing = index.clear();
    release.complete();
    await Future.wait([indexing, clearing]);
    expect(index.isRunning, isFalse);
    expect(await cacheFile.exists(), isFalse);
    expect(await File('${cacheFile.path}.tmp').exists(), isFalse);
  });
}
