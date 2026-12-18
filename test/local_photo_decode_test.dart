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
}
