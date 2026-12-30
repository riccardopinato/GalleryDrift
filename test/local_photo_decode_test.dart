import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gallerydrift/services/gallery_thumbnail_cache.dart';
import 'package:gallerydrift/widgets/local_photo.dart';
import 'package:photo_manager/photo_manager.dart';

class _ControlledPhoto extends AssetEntity {
  _ControlledPhoto(String id, {int? modifiedDateSecond})
    : super(id: id, typeInt: 1, width: 10, height: 10,
        modifiedDateSecond: modifiedDateSecond);

  final result = Completer<Uint8List?>();
  final _reads = <int>[0];
  int get reads => _reads[0];

  @override
  Future<Uint8List?> thumbnailDataWithSize(
    ThumbnailSize size, {
    ThumbnailFormat format = ThumbnailFormat.jpeg,
    int quality = 100,
    PMProgressHandler? progressHandler,
    PMCancelToken? cancelToken,
    int frame = 0,
  }) {
    _reads[0]++;
    return result.future;
  }
}

class _RetryPhoto extends AssetEntity {
  _RetryPhoto(String id, this.responses, {int? modifiedDateSecond})
      : super(id: id, typeInt: 1, width: 10, height: 10,
          modifiedDateSecond: modifiedDateSecond);

  final List<Future<Uint8List?> Function()> responses;
  final _reads = <int>[0];
  int get reads => _reads[0];

  @override
  Future<Uint8List?> thumbnailDataWithSize(
    ThumbnailSize size, {
    ThumbnailFormat format = ThumbnailFormat.jpeg,
    int quality = 100,
    PMProgressHandler? progressHandler,
    PMCancelToken? cancelToken,
    int frame = 0,
  }) {
    expect(size.width, 1500);
    expect(size.height, 1800);
    expect(quality, 85);
    return responses[_reads[0]++]();
  }
}

void main() {
  // A tiny valid PNG is sufficient: the test verifies the decode request,
  // not native MediaStore or the size of the original compressed file.
  // Valid 1x1 RGBA PNG: verified chunk sizes, zlib data and CRCs.
  final png = Uint8List.fromList(const <int>[
    137, 80, 78, 71, 13, 10, 26, 10,
    0, 0, 0, 13, 73, 72, 68, 82,
    0, 0, 0, 1, 0, 0, 0, 1, 8, 6, 0, 0, 0,
    31, 21, 196, 137,
    0, 0, 0, 11, 73, 68, 65, 84,
    120, 156, 99, 248, 15, 4, 0, 9, 251, 3, 253,
    251, 94, 107, 43,
    0, 0, 0, 0, 73, 69, 78, 68,
    174, 66, 96, 130,
  ]);

  testWidgets('canvas thumbnails request bounded decoded width', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LocalPhoto.decodedImage(png, contain: false),
    ));
    final image = tester.widget<Image>(find.byType(Image));
    final provider = image.image;
    expect(provider, isA<ResizeImage>());
    expect((provider as ResizeImage).width, LocalPhoto.tileDecodeWidth);
    expect(image.fit, BoxFit.cover);
  });

  testWidgets('album detail requests bounded larger decode', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LocalPhoto.decodedImage(png, contain: true),
    ));
    final image = tester.widget<Image>(find.byType(Image));
    final provider = image.image;
    expect(provider, isA<ResizeImage>());
    expect((provider as ResizeImage).width, LocalPhoto.detailDecodeWidth);
    expect(image.fit, BoxFit.contain);
    expect(LocalPhoto.detailDecodeWidth, greaterThan(LocalPhoto.tileDecodeWidth));
  });

  testWidgets('a recycled search row never displays the previous asset', (
    tester,
  ) async {
    final cache = GalleryThumbnailCache.instance;
    cache.clear();
    addTearDown(cache.clear);

    final original = _ControlledPhoto('original');
    final skipped = _ControlledPhoto('skipped');
    final current = _ControlledPhoto('current');
    final selected = ValueNotifier<AssetEntity>(original);
    addTearDown(selected.dispose);
    await tester.pumpWidget(MaterialApp(
      home: ValueListenableBuilder<AssetEntity>(
        valueListenable: selected,
        builder: (_, photo, child) => LocalPhoto(asset: photo),
      ),
    ));
    final rowState = tester.state(find.byType(LocalPhoto));
    Future<void> show(AssetEntity photo) async {
      selected.value = photo;
      await tester.pump();
      expect(tester.state(find.byType(LocalPhoto)), same(rowState));
    }

    original.result.complete(Uint8List.fromList(png));
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);

    // Search results change while a ListView keeps the same element at index 0.
    await show(skipped);
    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.image_outlined), findsOneWidget);

    await show(current);
    skipped.result.complete(Uint8List.fromList(png));
    await tester.pump();
    expect(find.byType(Image), findsNothing);

    final currentBytes = Uint8List.fromList(png);
    current.result.complete(currentBytes);
    // The platform result must travel through the cache's asynchronous
    // completer and FutureBuilder before the replacement frame is visible.
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    final fitted =
        tester.widget<Image>(find.byType(Image)).image as ResizeImage;
    expect((fitted.imageProvider as MemoryImage).bytes, same(currentBytes));
  });
  const retryKey = Key('gallerydrift-detail-image-retry');

  for (final failure in ['null', 'empty', 'error', 'sync']) {
    testWidgets('detail retry obtains fresh bytes after $failure', (tester) async {
      final recovery = Completer<Uint8List?>();
      final photo = _RetryPhoto('detail-$failure', [
        () {
          if (failure == 'sync') throw StateError('synchronous read failure');
          if (failure == 'error') {
            return Future<Uint8List?>.error(StateError('thumbnail read failure'));
          }
          return Future<Uint8List?>.value(
            failure == 'empty' ? Uint8List(0) : null,
          );
        },
        () => recovery.future,
      ]);
      await tester.pumpWidget(MaterialApp(
        home: LocalPhoto(asset: photo, contain: true),
      ));
      await tester.pumpAndSettle();
      final button = find.byKey(retryKey);
      expect(button, findsOneWidget);
      expect(find.byType(Image), findsNothing);
      final stale = tester.widget<TextButton>(button).onPressed!;
      stale();
      stale();
      await tester.pump();
      expect(photo.reads, 2);
      expect(button, findsNothing);
      recovery.complete(png);
      await tester.pumpAndSettle();
      expect(button, findsNothing);
      final image = tester.widget<Image>(find.byType(Image));
      final provider = image.image as ResizeImage;
      expect((provider.imageProvider as MemoryImage).bytes, same(png));
      expect(provider.width, LocalPhoto.detailDecodeWidth);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('same-ID detail reloads only when a known revision changes', (tester) async {
    final originalBytes = Uint8List.fromList(png);
    final editedBytes = Uint8List.fromList(png);
    final pending = Completer<Uint8List?>();
    final original = _RetryPhoto('same-id', [
      () => Future<Uint8List?>.value(originalBytes),
    ], modifiedDateSecond: 100);
    final unknown = _RetryPhoto('same-id', []);
    final zero = _RetryPhoto('same-id', [], modifiedDateSecond: 0);
    final sameRevision = _RetryPhoto('same-id', [], modifiedDateSecond: 100);
    final edited = _RetryPhoto('same-id', [
      () => pending.future,
    ], modifiedDateSecond: 101);
    final photos = [original, unknown, zero, sameRevision, edited];
    final selected = ValueNotifier<int>(0);
    addTearDown(selected.dispose);
    await tester.pumpWidget(MaterialApp(
      home: ValueListenableBuilder<int>(
        valueListenable: selected,
        builder: (_, index, child) => LocalPhoto(
          key: ValueKey(photos[index].id), asset: photos[index], contain: true,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final retainedState = tester.state(find.byType(LocalPhoto));
    Uint8List visibleBytes() {
      final image = tester.widget<Image>(find.byType(Image));
      return ((image.image as ResizeImage).imageProvider as MemoryImage).bytes;
    }

    expect(visibleBytes(), same(originalBytes));
    expect(original.reads, 1);
    for (final index in [1, 2, 3]) {
      selected.value = index;
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(LocalPhoto)), same(retainedState));
      expect(photos[index].reads, 0);
      expect(visibleBytes(), same(originalBytes));
    }

    // Repeat the unknown gap before a changed known revision; comparing
    // only oldWidget's immediate timestamp would miss this actual edit.
    selected.value = 1;
    await tester.pumpAndSettle();
    selected.value = 2;
    await tester.pumpAndSettle();
    expect(unknown.reads, 0);
    expect(zero.reads, 0);
    selected.value = 4;
    await tester.pump();
    expect(tester.state(find.byType(LocalPhoto)), same(retainedState));
    expect(edited.reads, 1);
    expect(find.byType(Image), findsNothing,
        reason: 'do not display stale bytes while edited image is loading');
    pending.complete(editedBytes);
    await tester.pumpAndSettle();
    expect(visibleBytes(), same(editedBytes));
    expect(edited.reads, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('late old same-ID detail response cannot replace revised image', (tester) async {
    final oldResponse = Completer<Uint8List?>();
    final newResponse = Completer<Uint8List?>();
    final original = _RetryPhoto('same-id-pending', [
      () => oldResponse.future,
    ], modifiedDateSecond: 100);
    final edited = _RetryPhoto('same-id-pending', [
      () => newResponse.future,
    ], modifiedDateSecond: 101);
    final photos = [original, edited];
    final selected = ValueNotifier<int>(0);
    addTearDown(selected.dispose);
    await tester.pumpWidget(MaterialApp(
      home: ValueListenableBuilder<int>(
        valueListenable: selected,
        builder: (_, index, child) => LocalPhoto(
          key: ValueKey(photos[index].id), asset: photos[index], contain: true,
        ),
      ),
    ));
    expect(original.reads, 1);
    selected.value = 1;
    await tester.pump();
    expect(edited.reads, 1);
    oldResponse.complete(Uint8List.fromList(png));
    await tester.pump();
    expect(find.byType(Image), findsNothing,
        reason: 'late earlier revision must not become visible');
    final editedBytes = Uint8List.fromList(png);
    newResponse.complete(editedBytes);
    await tester.pumpAndSettle();
    final image = tester.widget<Image>(find.byType(Image));
    final provider = image.image as ResizeImage;
    expect((provider.imageProvider as MemoryImage).bytes, same(editedBytes));
    expect(edited.reads, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('first known detail revision establishes a baseline after identity switch', (tester) async {
    final original = _RetryPhoto('old-id', [
      () => Future<Uint8List?>.value(png),
    ], modifiedDateSecond: 100);
    final unknown = _RetryPhoto('new-id', [
      () => Future<Uint8List?>.value(png),
    ]);
    final firstKnown = _RetryPhoto('new-id', [], modifiedDateSecond: 500);
    final changed = _RetryPhoto('new-id', [
      () => Future<Uint8List?>.value(png),
    ], modifiedDateSecond: 501);
    final photos = [original, unknown, firstKnown, changed];
    final selected = ValueNotifier<int>(0);
    addTearDown(selected.dispose);
    await tester.pumpWidget(MaterialApp(
      home: ValueListenableBuilder<int>(
        valueListenable: selected,
        builder: (_, index, child) => LocalPhoto(
          asset: photos[index], contain: true,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final retainedState = tester.state(find.byType(LocalPhoto));
    expect(original.reads, 1);
    selected.value = 1;
    await tester.pumpAndSettle();
    expect(unknown.reads, 1);
    selected.value = 2;
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(LocalPhoto)), same(retainedState));
    expect(firstKnown.reads, 0);
    selected.value = 3;
    await tester.pumpAndSettle();
    expect(changed.reads, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('same-ID tile revision does not change canvas cache policy', (tester) async {
    final cache = GalleryThumbnailCache.instance;
    cache.clear();
    addTearDown(cache.clear);
    final original = _ControlledPhoto('tile-revision', modifiedDateSecond: 100);
    final changed = _ControlledPhoto('tile-revision', modifiedDateSecond: 101);
    final photos = [original, changed];
    final selected = ValueNotifier<int>(0);
    addTearDown(selected.dispose);
    await tester.pumpWidget(MaterialApp(
      home: ValueListenableBuilder<int>(
        valueListenable: selected,
        builder: (_, index, child) => LocalPhoto(asset: photos[index]),
      ),
    ));
    expect(original.reads, 1);
    final originalBytes = Uint8List.fromList(png);
    original.result.complete(originalBytes);
    await tester.pumpAndSettle();
    selected.value = 1;
    await tester.pumpAndSettle();
    expect(changed.reads, 0);
    final image = tester.widget<Image>(find.byType(Image));
    final provider = image.image as ResizeImage;
    expect((provider.imageProvider as MemoryImage).bytes, same(originalBytes));
    expect(tester.takeException(), isNull);
  });

  testWidgets('cold and warm canvas thumbnails handle codec failures locally', (tester) async {
    final cache = GalleryThumbnailCache.instance;
    cache.clear();
    addTearDown(cache.clear);
    final photo = _ControlledPhoto('tile-decode-error');
    Widget host() => MaterialApp(home: LocalPhoto(asset: photo));

    await tester.pumpWidget(host());
    expect(find.byType(FutureBuilder<Uint8List?>), findsOneWidget);
    photo.result.complete(Uint8List.fromList(png));
    await tester.pumpAndSettle();

    void checkInstalledFallback() {
      final finder = find.byType(Image);
      final image = tester.widget<Image>(finder);
      // Exercise the real Image error callback as in the detail test;
      // codec scheduling itself is platform-dependent.
      expect(image.errorBuilder, isNotNull);
      final failed = image.errorBuilder!(
        tester.element(finder), StateError('synthetic codec failure'), StackTrace.current,
      ) as ColoredBox;
      final icon = (failed.child as Center).child as Icon;
      expect(icon.icon, Icons.image_outlined);
      expect(tester.takeException(), isNull);
    }

    // The pending future completed within its FutureBuilder.
    expect(find.byType(FutureBuilder<Uint8List?>), findsOneWidget);
    checkInstalledFallback();

    // Rebuilding the same tile exercises the synchronous warmed cache path.
    await tester.pumpWidget(host());
    await tester.pumpAndSettle();
    expect(find.byType(FutureBuilder<Uint8List?>), findsNothing);
    checkInstalledFallback();
    expect(photo.reads, 1);
  });

  testWidgets('detail decoder error builder exposes the same guarded retry', (tester) async {
    final recovery = Completer<Uint8List?>();
    final photo = _RetryPhoto('decode-failure', [
      () => Future<Uint8List?>.value(png),
      () => recovery.future,
    ]);
    await tester.pumpWidget(MaterialApp(
      home: LocalPhoto(asset: photo, contain: true),
    ));
    await tester.pumpAndSettle();
    final finder = find.byType(Image);
    final image = tester.widget<Image>(finder);
    // Exercise the real installed Image.errorBuilder without depending on
    // platform codec scheduling or deliberately throwing an uncaught error.
    final failed = image.errorBuilder!(
      tester.element(finder), StateError('synthetic decode error'), StackTrace.current,
    ) as ColoredBox;
    final button = (failed.child as Center).child as TextButton;
    expect(button.key, retryKey);
    button.onPressed!();
    button.onPressed!();
    await tester.pump();
    expect(photo.reads, 2);
    recovery.complete(png);
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('detail callback cannot retry while another route covers it', (tester) async {
    final photo = _RetryPhoto('covered-detail', [
      () => Future<Uint8List?>.value(null),
    ]);
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: nav,
      home: LocalPhoto(asset: photo, contain: true),
    ));
    await tester.pumpAndSettle();
    final stale = tester.widget<TextButton>(find.byKey(retryKey)).onPressed!;
    unawaited(nav.currentState!.push<void>(
      MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Cover'))),
    ));
    await tester.pumpAndSettle();
    stale();
    expect(photo.reads, 1);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('detail retry rejects revoked access, stale image and closed route', (tester) async {
    var scopeCurrent = true;
    final oldPhoto = _RetryPhoto('old-detail', [
      () => Future<Uint8List?>.value(null),
    ]);
    final currentPhoto = _RetryPhoto('current-detail', [
      () => Future<Uint8List?>.value(null),
    ]);
    final selected = ValueNotifier<AssetEntity>(oldPhoto);
    addTearDown(selected.dispose);
    await tester.pumpWidget(MaterialApp(
      home: ValueListenableBuilder<AssetEntity>(
        valueListenable: selected,
        builder: (_, photo, child) => LocalPhoto(
          asset: photo, contain: true, canRetry: () => scopeCurrent,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final stale = tester.widget<TextButton>(find.byKey(retryKey)).onPressed!;
    scopeCurrent = false;
    stale(); // The permission scope changed before a rendered callback ran.
    expect(oldPhoto.reads, 1);
    scopeCurrent = true;
    selected.value = currentPhoto;
    await tester.pumpAndSettle();
    stale();
    expect(oldPhoto.reads, 1);
    expect(currentPhoto.reads, 1);
    final closed = tester.widget<TextButton>(find.byKey(retryKey)).onPressed!;
    await tester.pumpWidget(const SizedBox.shrink());
    closed();
    expect(currentPhoto.reads, 1);
    expect(tester.takeException(), isNull);
  });
}
