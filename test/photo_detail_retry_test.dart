import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gallerydrift/localization.dart';
import 'package:gallerydrift/screens/photo_detail.dart';
import 'package:photo_manager/photo_manager.dart';

class _Photo extends AssetEntity {
  _Photo(String id) : super(id: id, title: id, width: 10, height: 10, typeInt: 1);
  final _thumbnailReads = <int>[0];
  int get thumbnailReads => _thumbnailReads[0];
  @override
  Future<Uint8List?> thumbnailDataWithSize(ThumbnailSize size, {
    ThumbnailFormat format = ThumbnailFormat.jpeg, int quality = 100,
    PMProgressHandler? progressHandler, PMCancelToken? cancelToken, int frame = 0,
  }) async {
    _thumbnailReads[0]++;
    return null;
  }
}
class _Album extends AssetPathEntity {
  _Album(this.empty, this.photos) : super(id: 'fixture', name: 'Fixture');
  final bool empty;
  final List<AssetEntity> photos;
  final _calls = <int>[];
  final _anchorCalls = <int>[];
  int get anchorCalls => _anchorCalls.length;
  int get calls => _calls.length;
  @override Future<int> get assetCountAsync async => photos.length;
  @override Future<List<AssetEntity>> getAssetListRange({required int start, required int end, RequestType? type}) async {
    if (start == 0 && end == 1) {
      _anchorCalls.add(anchorCalls + 1);
      return photos.sublist(0, 1);
    }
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
class _StrictBoundAlbum extends AssetPathEntity {
  _StrictBoundAlbum(this.photos) : super(id: 'strict-count', name: 'Strict count');
  final List<AssetEntity> photos;
  final count = Completer<int>();
  final ranges = <String>[];

  @override
  Future<int> get assetCountAsync => count.future;

  @override
  Future<List<AssetEntity>> getAssetListRange({
    required int start, required int end, RequestType? type,
  }) async {
    ranges.add('$start:$end');
    if (!count.isCompleted || start < 0 || end > photos.length) {
      throw RangeError('Unknown or exceeded provider count');
    }
    return photos.sublist(start, end);
  }
}

class _AnchorRetryAlbum extends AssetPathEntity {
  _AnchorRetryAlbum(this.photos) : super(id: 'anchor-retry', name: 'Anchor retry');
  final List<AssetEntity> photos;
  final _anchorCalls = <int>[];
  int get anchorCalls => _anchorCalls.length;

  @override
  Future<int> get assetCountAsync async => photos.length;

  @override
  Future<List<AssetEntity>> getAssetListRange({
    required int start, required int end, RequestType? type,
  }) async {
    if (start == 0 && end == 1) {
      _anchorCalls.add(anchorCalls + 1);
      if (anchorCalls == 1) return [];
    }
    return photos.sublist(start, end);
  }
}

class _ChangingCountAlbum extends AssetPathEntity {
  _ChangingCountAlbum(this.photos) : super(id: 'changing-count', name: 'Changing count');
  final List<AssetEntity> photos;
  final firstAnchor = Completer<List<AssetEntity>>();
  final _countCalls = <int>[];
  int get countCalls => _countCalls.length;
  final _anchorCalls = <int>[];
  int get anchorCalls => _anchorCalls.length;

  @override
  Future<int> get assetCountAsync async {
    _countCalls.add(countCalls + 1);
    return countCalls == 1 ? photos.length : photos.length - 1;
  }

  @override
  Future<List<AssetEntity>> getAssetListRange({
    required int start, required int end, RequestType? type,
  }) async {
    if (start == 0 && end == 1) {
      _anchorCalls.add(anchorCalls + 1);
      if (anchorCalls == 1) return firstAnchor.future;
    }
    return photos.sublist(start, end);
  }
}

void main() {
  testWidgets('Direct jump to partial final page waits for count and stays bounded', (tester) async {
    final photos = [for (var i = 0; i < 65; i++) _Photo('strict-$i')];
    final album = _StrictBoundAlbum(photos);
    await tester.pumpWidget(MaterialApp(home: PhotoDetail(
      asset: photos[60], album: album, initialIndex: 60,
      isFavorite: (_) => false,
      onFavorite: (_) async {}, onTrashed: (_) async {},
    )));
    await tester.pumpAndSettle();
    final pageView = find.byKey(const Key('gallerydrift-album-pageview'));
    expect(album.ranges, isEmpty);
    expect(find.textContaining('strict-60'), findsOneWidget);
    expect(tester.widget<PageView>(pageView).physics, isA<NeverScrollableScrollPhysics>());
    album.count.complete(photos.length);
    await tester.pumpAndSettle();
    final pager = tester.widget<PageView>(pageView);
    expect(pager.physics, isNot(isA<NeverScrollableScrollPhysics>()));
    pager.controller!.jumpToPage(64);
    await tester.pumpAndSettle();
    expect(find.textContaining('strict-64'), findsOneWidget);
    expect(album.ranges, contains('64:65'));
    expect(album.ranges, isNot(contains('64:128')));
    expect(tester.takeException(), isNull);
  });

  for (final shrunk in [false, true]) {
    testWidgets('stale album anchor cannot admit ghost pages (shrunk=$shrunk)', (tester) async {
      final original = _Photo('opened-from-old-catalog');
      final photos = [_Photo('current-first'), _Photo('current-second')];
      final album = _StrictBoundAlbum(photos);
      final favored = <String>[];
      var scopeChanges = 0;
      await tester.pumpWidget(MaterialApp(home: PhotoDetail(
        asset: original, album: album, initialIndex: shrunk ? 5 : 0,
        isFavorite: (_) => false,
        onFavorite: (asset) async { favored.add(asset.id); },
        onTrashed: (_) async {},
        onAlbumScopeChanged: () => scopeChanges++,
      )));
      await tester.pumpAndSettle();
      final favorite = find.byWidgetPredicate((widget) =>
          widget is IconButton && widget.tooltip == GalleryLocale.t('favorites'));
      expect(tester.widget<IconButton>(favorite).onPressed, isNull);
      expect(album.ranges, isEmpty);
      album.count.complete(photos.length);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('gallerydrift-album-pageview')), findsNothing);
      expect(find.text(GalleryLocale.t('albumChanged')), findsOneWidget);
      expect(favorite, findsNothing);
      expect(favored, isEmpty);
      expect(scopeChanges, 1);
      expect(album.ranges, shrunk ? isEmpty : ['0:1']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('temporary empty anchor remains retryable without admitting mutations', (tester) async {
    final photos = [_Photo('initial'), _Photo('following')];
    final album = _AnchorRetryAlbum(photos);
    final favored = <String>[];
    await tester.pumpWidget(MaterialApp(home: PhotoDetail(
      asset: photos.first, album: album,
      isFavorite: (_) => false,
      onFavorite: (asset) async { favored.add(asset.id); },
      onTrashed: (_) async {},
    )));
    await tester.pumpAndSettle();
    final countRetry = find.byKey(const Key('gallerydrift-album-count-retry'));
    final favorite = find.byWidgetPredicate((widget) =>
        widget is IconButton && widget.tooltip == GalleryLocale.t('favorites'));
    final pageView = find.byKey(const Key('gallerydrift-album-pageview'));
    expect(album.anchorCalls, 1);
    expect(countRetry, findsOneWidget);
    expect(tester.widget<IconButton>(favorite).onPressed, isNull);
    expect(tester.widget<PageView>(pageView).physics, isA<NeverScrollableScrollPhysics>());
    await tester.tap(countRetry);
    await tester.pumpAndSettle();
    expect(album.anchorCalls, 2);
    expect(countRetry, findsNothing);
    expect(tester.widget<IconButton>(favorite).onPressed, isNotNull);
    await tester.tap(favorite);
    await tester.pumpAndSettle();
    expect(favored, ['initial']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('count shrink during delayed anchor requires a fresh admission', (tester) async {
    final photos = [_Photo('anchor'), _Photo('next'), _Photo('removed-last')];
    final album = _ChangingCountAlbum(photos);
    await tester.pumpWidget(MaterialApp(home: PhotoDetail(
      asset: photos.first, album: album,
      isFavorite: (_) => false,
      onFavorite: (_) async {}, onTrashed: (_) async {},
    )));
    await tester.pumpAndSettle();
    final countRetry = find.byKey(const Key('gallerydrift-album-count-retry'));
    final favorite = find.byWidgetPredicate((widget) =>
        widget is IconButton && widget.tooltip == GalleryLocale.t('favorites'));
    final pageView = find.byKey(const Key('gallerydrift-album-pageview'));
    expect(album.countCalls, 1);
    expect(album.anchorCalls, 1);
    album.firstAnchor.complete([photos.first]);
    await tester.pumpAndSettle();
    expect(album.countCalls, 2);
    expect(countRetry, findsOneWidget);
    expect(tester.widget<IconButton>(favorite).onPressed, isNull);
    expect(tester.widget<PageView>(pageView).childrenDelegate.estimatedChildCount, 1);
    await tester.tap(countRetry);
    await tester.pumpAndSettle();
    expect(album.countCalls, 4);
    expect(album.anchorCalls, 2);
    expect(countRetry, findsNothing);
    expect(tester.widget<PageView>(pageView).childrenDelegate.estimatedChildCount, 2);
    expect(tester.widget<IconButton>(favorite).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });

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
    expect(album.countCalls, 3);
    final pager = tester.widget<PageView>(pageView);
    expect(pager.childrenDelegate.estimatedChildCount, 2);
    pager.controller!.jumpToPage(1);
    await tester.pumpAndSettle();
    expect(find.textContaining('second'), findsOneWidget);
    expect(album.countCalls, 3);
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
      final retry = find.byKey(const Key('gallerydrift-album-photo-metadata-retry'));
      expect(retry, findsOneWidget);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.textContaining('recovered'), findsOneWidget);
      expect(tester.widget<IconButton>(favorite).onPressed, isNotNull);
      await tester.tap(favorite);
      await tester.pumpAndSettle();
      expect(favored, ['recovered']);
      expect(album.calls, 2);
      expect(album.anchorCalls, 1);
    });
  }

  testWidgets('stale favorite action never toggles a different album photo',
      (tester) async {
    final photos = [_Photo('favorite-first'), _Photo('favorite-second')];
    final album = _StrictBoundAlbum(photos);
    album.count.complete(photos.length);
    final favored = <String>[];
    await tester.pumpWidget(MaterialApp(home: PhotoDetail(
      asset: photos.first, album: album,
      isFavorite: (_) => false,
      onFavorite: (asset) async { favored.add(asset.id); },
      onTrashed: (_) async {},
    )));
    await tester.pumpAndSettle();
    final favorite = find.byWidgetPredicate((widget) =>
        widget is IconButton && widget.tooltip == GalleryLocale.t('favorites'));
    final oldFavorite = tester.widget<IconButton>(favorite).onPressed!;
    final pager = tester.widget<PageView>(
      find.byKey(const Key('gallerydrift-album-pageview')));
    pager.controller!.jumpToPage(1);
    await tester.pumpAndSettle();
    expect(find.textContaining('favorite-second'), findsOneWidget);
    oldFavorite();
    await tester.pumpAndSettle();
    expect(favored, isEmpty);
    await tester.tap(favorite);
    await tester.pumpAndSettle();
    expect(favored, ['favorite-second']);

    pager.controller!.jumpToPage(0);
    await tester.pumpAndSettle();
    expect(find.textContaining('favorite-first'), findsOneWidget);
    // Returning to the original photo does not revive its stale action.
    oldFavorite();
    await tester.pumpAndSettle();
    expect(favored, ['favorite-second']);
    await tester.tap(favorite);
    await tester.pumpAndSettle();
    expect(favored, ['favorite-second', 'favorite-first']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('disposed single-photo favorite callback cannot mutate metadata',
      (tester) async {
    final favored = <String>[];
    await tester.pumpWidget(MaterialApp(home: PhotoDetail(
      asset: _Photo('single-photo'),
      isFavorite: (_) => false,
      onFavorite: (asset) async { favored.add(asset.id); },
      onTrashed: (_) async {},
    )));
    await tester.pumpAndSettle();
    final favorite = find.byWidgetPredicate((widget) =>
        widget is IconButton && widget.tooltip == GalleryLocale.t('favorites'));
    final stale = tester.widget<IconButton>(favorite).onPressed!;
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    await tester.pumpAndSettle();
    stale();
    await tester.pumpAndSettle();
    expect(favored, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('detail image retry is bound to the active album page and live scope',
      (tester) async {
    final photos = [_Photo('first-image'), _Photo('second-image')];
    final album = _StrictBoundAlbum(photos);
    album.count.complete(photos.length);
    var scopeCurrent = true;
    await tester.pumpWidget(MaterialApp(home: PhotoDetail(
      asset: photos.first, album: album,
      isFavorite: (_) => false,
      onFavorite: (_) async {},
      onTrashed: (_) async {},
      isMediaRetryCurrent: () => scopeCurrent,
    )));
    await tester.pumpAndSettle();
    final retry = find.byKey(const Key('gallerydrift-detail-image-retry'));
    final visibleRetry = retry.hitTestable();
    expect(visibleRetry, findsOneWidget);
    final oldRetry = tester.widget<TextButton>(visibleRetry).onPressed!;
    final pager = tester.widget<PageView>(
      find.byKey(const Key('gallerydrift-album-pageview')),
    );
    pager.controller!.jumpToPage(1);
    await tester.pumpAndSettle();
    final readsBefore = photos.map((photo) => photo.thumbnailReads).toList();
    oldRetry();
    expect(photos.map((photo) => photo.thumbnailReads).toList(), readsBefore);

    expect(visibleRetry, findsOneWidget);
    final currentRetry = tester.widget<TextButton>(visibleRetry).onPressed!;
    scopeCurrent = false;
    currentRetry();
    expect(photos.map((photo) => photo.thumbnailReads).toList(), readsBefore);
    scopeCurrent = true;
    currentRetry();
    currentRetry();
    await tester.pumpAndSettle();
    expect(photos.first.thumbnailReads, readsBefore[0]);
    expect(photos.last.thumbnailReads, readsBefore[1] + 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('detail image retry cannot read during confirmed trash reconciliation',
      (tester) async {
    final photos = [_Photo('trash-first'), _Photo('trash-second')];
    final album = _StrictBoundAlbum(photos);
    album.count.complete(photos.length);
    final reconciliation = Completer<void>();
    final reconciled = <String>[];
    final requests = <List<String>>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(
        onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => PhotoDetail(
            asset: photos.first, album: album,
            isFavorite: (_) => false,
            onFavorite: (_) async {},
            onTrashed: (asset) {
              reconciled.add(asset.id);
              return reconciliation.future;
            },
            moveToTrashForTest: (assets) async {
              requests.add(assets.map((asset) => asset.id).toList());
              return [assets.single.id];
            },
          ),
        )),
        child: const Text('Open deferred trash fixture'),
      ),
    ))));
    await tester.tap(find.text('Open deferred trash fixture'));
    await tester.pumpAndSettle();
    final retry = find.byKey(
      const Key('gallerydrift-detail-image-retry'),
    ).hitTestable();
    expect(retry, findsOneWidget);
    final staleRetry = tester.widget<TextButton>(retry).onPressed!;
    final trash = find.byWidgetPredicate((widget) =>
        widget is IconButton && widget.tooltip == GalleryLocale.t('trash'));
    expect(trash, findsOneWidget);
    expect(tester.widget<IconButton>(trash).onPressed, isNotNull);
    await tester.tap(trash);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, GalleryLocale.t('trash')));
    await tester.pumpAndSettle();
    expect(requests, [[photos.first.id]]);
    expect(reconciled, [photos.first.id]);
    expect(reconciliation.isCompleted, isFalse);
    expect(find.byType(PhotoDetail), findsOneWidget);
    expect(tester.widget<IconButton>(trash).onPressed, isNull);
    final readsBefore = photos.map((photo) => photo.thumbnailReads).toList();
    staleRetry();
    expect(retry, findsOneWidget);
    tester.widget<TextButton>(retry).onPressed!();
    await tester.pumpAndSettle();
    expect(photos.map((photo) => photo.thumbnailReads).toList(), readsBefore);
    reconciliation.complete();
    await tester.pumpAndSettle();
    expect(find.byType(PhotoDetail), findsNothing);
    expect(find.text('Open deferred trash fixture'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('trash button callback is bound to the rendered album activation',
      (tester) async {
    final photos = [_Photo('trash-original'), _Photo('trash-current')];
    final album = _StrictBoundAlbum(photos);
    album.count.complete(photos.length);
    final requests = <List<String>>[];
    final reconciled = <String>[];
    await tester.pumpWidget(MaterialApp(home: PhotoDetail(
      asset: photos.first, album: album,
      isFavorite: (_) => false,
      onFavorite: (_) async {},
      onTrashed: (asset) async { reconciled.add(asset.id); },
      moveToTrashForTest: (assets) async {
        requests.add(assets.map((asset) => asset.id).toList());
        // No OS-confirmed deletion in this synthetic fixture.
        return [];
      },
    )));
    await tester.pumpAndSettle();
    final trash = find.byWidgetPredicate((widget) =>
        widget is IconButton && widget.tooltip == GalleryLocale.t('trash'));
    final stale = tester.widget<IconButton>(trash).onPressed!;
    final pager = tester.widget<PageView>(
      find.byKey(const Key('gallerydrift-album-pageview')),
    );
    pager.controller!.jumpToPage(1);
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(trash).onPressed, isNotNull);
    stale();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(requests, isEmpty);

    // Returning to the original photo does not revive its old activation.
    pager.controller!.jumpToPage(0);
    await tester.pumpAndSettle();
    stale();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(requests, isEmpty);

    await tester.tap(trash);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, GalleryLocale.t('trash')));
    await tester.pumpAndSettle();
    expect(requests, [[photos.first.id]]);
    expect(reconciled, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('trash confirmation cannot target an invalidated album activation',
      (tester) async {
    final photos = [_Photo('confirm-original'), _Photo('confirm-current')];
    final album = _StrictBoundAlbum(photos);
    album.count.complete(photos.length);
    final requests = <List<String>>[];
    final reconciled = <String>[];
    await tester.pumpWidget(MaterialApp(home: PhotoDetail(
      asset: photos.first, album: album,
      isFavorite: (_) => false,
      onFavorite: (_) async {},
      onTrashed: (asset) async { reconciled.add(asset.id); },
      moveToTrashForTest: (assets) async {
        requests.add(assets.map((asset) => asset.id).toList());
        return [];
      },
    )));
    await tester.pumpAndSettle();
    final trash = find.byWidgetPredicate((widget) =>
        widget is IconButton && widget.tooltip == GalleryLocale.t('trash'));
    final pager = tester.widget<PageView>(
      find.byKey(const Key('gallerydrift-album-pageview')),
    );
    await tester.tap(trash);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    // Force delayed activation while modal is open, as can happen with
    // a programmatic page update; no real media provider is touched.
    pager.controller!.jumpToPage(1);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, GalleryLocale.t('trash')));
    await tester.pumpAndSettle();
    expect(requests, isEmpty);
    expect(reconciled, isEmpty);
    expect(tester.widget<IconButton>(trash).onPressed, isNotNull);

    await tester.tap(trash);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, GalleryLocale.t('trash')));
    await tester.pumpAndSettle();
    expect(requests, [[photos.last.id]]);
    expect(reconciled, isEmpty);
    expect(tester.takeException(), isNull);
  });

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
