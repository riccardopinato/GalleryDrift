import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gallerydrift/widgets/local_photo.dart';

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
}
