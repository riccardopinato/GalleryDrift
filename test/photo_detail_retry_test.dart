import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gallerydrift/localization.dart';
import 'package:gallerydrift/screens/photo_detail.dart';
import 'package:photo_manager/photo_manager.dart';

class _Photo extends AssetEntity {
  _Photo(String id) : super(id: id, title: id, width: 10, height: 10, typeInt: 1);
  @override
  Future<Uint8List?> thumbnailDataWithSize(ThumbnailSize size, {
    ThumbnailFormat format = ThumbnailFormat.jpeg, int quality = 100,
    PMProgressHandler? progressHandler, PMCancelToken? cancelToken, int frame = 0,
  }) async => null;
}
class _Album extends AssetPathEntity {
  _Album(this.empty, this.photos) : super(id: 'fixture', name: 'Fixture');
  final bool empty;
  final List<AssetEntity> photos;
  final _calls = <int>[];
  int get calls => _calls.length;
  @override Future<int> get assetCountAsync async => photos.length;
  @override Future<List<AssetEntity>> getAssetListRange({required int start, required int end, RequestType? type}) async {
    _calls.add(start);
    if (calls == 1) {
      if (empty) return [];
      throw StateError('temporary MediaStore failure');
    }
    return photos.sublist(start, end.clamp(start, photos.length).toInt());
  }
}
void main() {
  for (final empty in [false, true]) {
    testWidgets('Retry recovers active metadata and favorite from ${empty ? "empty range" : "error"}', (tester) async {
      final photos = [_Photo('first'), _Photo('recovered')];
      final album = _Album(empty, photos);
      final favored = <String>[];
      await tester.pumpWidget(MaterialApp(home: PhotoDetail(
        asset: photos.first, album: album, isFavorite: (_) => false,
        onFavorite: (asset) async { favored.add(asset.id); },
        onTrashed: (_) async {},
      )));
      await tester.pumpAndSettle();
      final pager = tester.widget<PageView>(find.byKey(const Key('gallerydrift-album-pageview')));
      pager.controller!.jumpToPage(1);
      await tester.pumpAndSettle();
      final favorite = find.byWidgetPredicate((widget) =>
          widget is IconButton && widget.tooltip == GalleryLocale.t('favorites'));
      expect(tester.widget<IconButton>(favorite).onPressed, isNull);
      final retry = find.text(GalleryLocale.t('retry'));
      expect(retry, findsOneWidget);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.textContaining('recovered'), findsOneWidget);
      expect(tester.widget<IconButton>(favorite).onPressed, isNotNull);
      await tester.tap(favorite);
      await tester.pumpAndSettle();
      expect(favored, ['recovered']);
      expect(album.calls, 2);
    });
  }
}
