import 'dart:async';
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
class _CountRetryAlbum extends AssetPathEntity {
  _CountRetryAlbum(this.photos) : super(id: 'count-fixture', name: 'Count fixture');
  final List<AssetEntity> photos;
  final retryCount = Completer<int>();
  final _countCalls = <int>[];
  int get countCalls => _countCalls.length;
  @override
  Future<int> get assetCountAsync {
    _countCalls.add(countCalls + 1);
    if (countCalls == 1) {
      return Future<int>.error(StateError('temporary album count failure'));
    }
    return retryCount.future;
  }
  @override
  Future<List<AssetEntity>> getAssetListRange({
    required int start, required int end, RequestType? type,
  }) async => photos.sublist(start, end.clamp(start, photos.length).toInt());
}
void main() {
  testWidgets('Retry album count preserves image, suppresses duplicate requests and restores swiping', (tester) async {
    final photos = [_Photo('first'), _Photo('second')];
    final album = _CountRetryAlbum(photos);
    await tester.pumpWidget(MaterialApp(home: PhotoDetail(
      asset: photos.first, album: album, isFavorite: (_) => false,
      onFavorite: (_) async {}, onTrashed: (_) async {},
    )));
    await tester.pumpAndSettle();
    final countRetry = find.byKey(const Key('gallerydrift-album-count-retry'));
    final pageView = find.byKey(const Key('gallerydrift-album-pageview'));
    expect(album.countCalls, 1);
    expect(find.text(GalleryLocale.t('albumReadError')), findsOneWidget);
    expect(find.textContaining('first'), findsOneWidget);
    expect(tester.widget<PageView>(pageView).childrenDelegate.estimatedChildCount, 1);
    final stale = tester.widget<TextButton>(countRetry).onPressed!;
    stale();
    stale();
    await tester.pump();
    expect(album.countCalls, 2);
    expect(tester.widget<TextButton>(countRetry).onPressed, isNull);
    expect(find.textContaining('first'), findsOneWidget);
    album.retryCount.complete(photos.length);
    await tester.pumpAndSettle();
    expect(find.text(GalleryLocale.t('albumReadError')), findsNothing);
    expect(countRetry, findsNothing);
    stale();
    await tester.pump();
    expect(album.countCalls, 2);
    final pager = tester.widget<PageView>(pageView);
    expect(pager.childrenDelegate.estimatedChildCount, 2);
    pager.controller!.jumpToPage(1);
    await tester.pumpAndSettle();
    expect(find.textContaining('second'), findsOneWidget);
    expect(album.countCalls, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('late restored album count never updates disposed viewer', (tester) async {
    final photos = [_Photo('first'), _Photo('second')];
    final album = _CountRetryAlbum(photos);
    await tester.pumpWidget(MaterialApp(home: PhotoDetail(
      asset: photos.first, album: album, isFavorite: (_) => false,
      onFavorite: (_) async {}, onTrashed: (_) async {},
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('gallerydrift-album-count-retry')));
    await tester.pump();
    expect(album.countCalls, 2);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(find.byType(PhotoDetail), findsNothing);
    album.retryCount.complete(photos.length);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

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

  testWidgets('stale trash callbacks make one request and reconcile after viewer disposal',
      (tester) async {
    final photo = _Photo('confirmed');
    final response = Completer<List<String>>();
    final requests = <List<String>>[];
    final reconciled = <String>[];
    await tester.pumpWidget(MaterialApp(home: PhotoDetail(
      asset: photo, isFavorite: (_) => false,
      onFavorite: (_) async {},
      onTrashed: (asset) async { reconciled.add(asset.id); },
      moveToTrashForTest: (assets) {
        requests.add(assets.map((asset) => asset.id).toList());
        return response.future;
      },
    )));
    await tester.pumpAndSettle();
    final trash = find.byWidgetPredicate(
      (widget) => widget is IconButton &&
          widget.tooltip == GalleryLocale.t('trash'),
    );
    expect(trash, findsOneWidget);
    final stale = tester.widget<IconButton>(trash).onPressed!;
    stale();
    stale();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog, skipOffstage: false), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, GalleryLocale.t('trash')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog, skipOffstage: false), findsNothing);
    expect(requests, [[photo.id]]);
    expect(reconciled, isEmpty);

    // Permission change or leaving the route can dispose the viewer before
    // Android delivers the result. It must not lose a confirmed operation.
    await tester.pumpWidget(const SizedBox.shrink());
    expect(find.byType(PhotoDetail), findsNothing);
    response.complete([photo.id]);
    await tester.pumpAndSettle();
    expect(reconciled, [photo.id]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('confirmed native trash closes viewer even when metadata write fails',
      (tester) async {
    final photo = _Photo('confirmed-metadata-failure');
    final confirmed = <String>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(
        onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => PhotoDetail(
            asset: photo,
            isFavorite: (_) => false,
            onFavorite: (_) async {},
            onTrashed: (asset) async {
              confirmed.add(asset.id);
              throw StateError('auxiliary metadata persistence failure');
            },
            moveToTrashForTest: (assets) async => [assets.single.id],
          ),
        )),
        child: const Text('Open confirmed trash fixture'),
      ),
    ))));
    await tester.tap(find.text('Open confirmed trash fixture'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(GalleryLocale.t('trash')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, GalleryLocale.t('trash')));
    await tester.pumpAndSettle();
    expect(confirmed, [photo.id]);
    expect(find.byType(PhotoDetail), findsNothing);
    expect(find.text('Open confirmed trash fixture'), findsOneWidget);
    expect(find.text(GalleryLocale.t('trashMetadataError')), findsOneWidget);
    expect(find.text(GalleryLocale.t('error')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancel and unconfirmed native result never reconcile a trash',
      (tester) async {
    final photo = _Photo('not-confirmed');
    final response = Completer<List<String>>();
    final requests = <List<String>>[];
    final reconciled = <String>[];
    await tester.pumpWidget(MaterialApp(home: PhotoDetail(
      asset: photo, isFavorite: (_) => false,
      onFavorite: (_) async {},
      onTrashed: (asset) async { reconciled.add(asset.id); },
      moveToTrashForTest: (assets) {
        requests.add(assets.map((asset) => asset.id).toList());
        return response.future;
      },
    )));
    await tester.pumpAndSettle();
    final trash = find.byTooltip(GalleryLocale.t('trash'));
    await tester.tap(trash);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, GalleryLocale.t('cancel')));
    await tester.pumpAndSettle();
    expect(requests, isEmpty);
    expect(reconciled, isEmpty);

    await tester.tap(trash);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, GalleryLocale.t('trash')));
    await tester.pumpAndSettle();
    expect(requests, [[photo.id]]);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(find.byType(PhotoDetail), findsNothing);
    response.complete(['unrelated-id']);
    await tester.pumpAndSettle();
    expect(reconciled, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
