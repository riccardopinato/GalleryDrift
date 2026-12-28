import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gallerydrift/services/gallery_thumbnail_cache.dart';
import 'package:gallerydrift/widgets/local_photo.dart';
import 'package:photo_manager/photo_manager.dart';

class _ControlledPhoto extends AssetEntity {
  _ControlledPhoto(String id)
    : super(id: id, typeInt: 1, width: 10, height: 10);

  final result = Completer<Uint8List?>();

  @override
  Future<Uint8List?> thumbnailDataWithSize(
    ThumbnailSize size, {
    ThumbnailFormat format = ThumbnailFormat.jpeg,
    int quality = 100,
    PMProgressHandler? progressHandler,
    PMCancelToken? cancelToken,
    int frame = 0,
  }) => result.future;
}

class _RetryPhoto extends AssetEntity {
  _RetryPhoto(String id, this.responses)
      : super(id: id, typeInt: 1, width: 10, height: 10);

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
