import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gallerydrift/services/gallery_thumbnail_cache.dart';
import 'package:photo_manager/photo_manager.dart';

class ControlledPhoto extends AssetEntity {
  ControlledPhoto() : super(id: 'synthetic', typeInt: 1, width: 10, height: 10);
  final thumbnailResult = Completer<Uint8List?>();

  @override
  Future<Uint8List?> thumbnailDataWithSize(
    ThumbnailSize size, {
    ThumbnailFormat format = ThumbnailFormat.jpeg,
    int quality = 100,
    PMProgressHandler? progressHandler,
    PMCancelToken? cancelToken,
    int frame = 0,
  }) => thumbnailResult.future;
}

void main() {
  test('in-flight old thumbnail cannot be returned or repopulate cache', () async {
    final cache = GalleryThumbnailCache.instance;
    cache.clear();
    addTearDown(cache.clear);
    final old = ControlledPhoto();
    final pending = cache.thumbnail(old);
    cache.clear();
    final fresh = ControlledPhoto();
    final visible = cache.thumbnail(fresh);
    old.thumbnailResult.complete(Uint8List.fromList([1]));
    expect(await pending, isNull);
    expect(cache.peek(old.id), isNull);
    final allowed = Uint8List.fromList([2]);
    fresh.thumbnailResult.complete(allowed);
    expect(await visible, same(allowed));
    expect(cache.peek(fresh.id), same(allowed));
  });
}
