import 'dart:async';
import 'dart:typed_data';

import 'package:drift_core/drift_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gallerydrift/main.dart';
import 'package:gallerydrift/localization.dart';
import 'package:gallerydrift/screens/photo_detail.dart';
import 'package:gallerydrift/search/visual_index.dart';
import 'package:gallerydrift/services/gallery_thumbnail_cache.dart';
import 'package:gallerydrift/services/local_gallery.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Photo extends AssetEntity {
  _Photo(String id) : super(id: id, title: id, width: 10, height: 10, typeInt: 1);
  final _reads = <int>[];
  int get loads => _reads.length;

  @override
  Future<Uint8List?> thumbnailDataWithSize(
    ThumbnailSize size, {
    ThumbnailFormat format = ThumbnailFormat.jpeg,
    int quality = 100,
    PMProgressHandler? progressHandler,
    PMCancelToken? cancelToken,
    int frame = 0,
  }) async {
    _reads.add(1);
    return null;
  }
}

class _Gallery extends LocalGallery {
  _Gallery(this.photos) : stored = photos.map((photo) => photo.id).toSet();
  final List<AssetEntity> photos;
  Set<String> stored;
  Set<String> selectedIds = {'synthetic-album'};
  PermissionState access = PermissionState.authorized;
  Completer<List<AssetEntity>>? pendingPhotos;
  bool pendingStarted = false;
  int photoQueries = 0;
  bool failNextQuery = false;
  Completer<void>? nextSave;
  bool saveBlocked = false;
  bool commitBeforeSaveError = false;
  bool failNextFavoriteRead = false;
  int favoriteSaves = 0;
  AssetPathEntity? anchorAlbum;

  @override
  AlbumPosition? positionFor(String assetId) {
    final album = anchorAlbum;
    return album == null ? super.positionFor(assetId) :
        AlbumPosition(album: album, index: 0);
  }

  @override
  Future<Set<String>> selected() async => {...selectedIds};
  @override
  Future<Set<String>> favorites() async {
    if (failNextFavoriteRead) {
      failNextFavoriteRead = false;
      throw StateError('uncertain recovery read failed');
    }
    return {...stored};
  }
  @override
  Future<PermissionState> permission() async => access;
  @override
  Future<List<AssetEntity>> selectedPhotos(Set<String> selectedIds) async {
    photoQueries++;
    if (failNextQuery) {
      failNextQuery = false;
      throw StateError('synthetic-private-provider-path');
    }
    final pending = pendingPhotos;
    if (pending != null) {
      pendingStarted = true;
      return pending.future;
    }
    return [...photos];
  }
  @override
  Future<void> saveFavorites(Set<String> ids) async {
    favoriteSaves++;
    final pending = nextSave;
    nextSave = null;
    if (pending != null) {
      saveBlocked = true;
      try {
        await pending.future;
      } catch (_) {
        if (commitBeforeSaveError) stored = {...ids};
        rethrow;
      }
    }
    stored = {...ids};
  }
}

class _DelayedSelectionGallery extends _Gallery {
  _DelayedSelectionGallery(super.photos);
  Completer<Set<String>>? nextSelection;
  int selectionReads = 0;

  @override
  Future<Set<String>> selected() async {
    selectionReads++;
    final pending = nextSelection;
    nextSelection = null;
    return pending == null ? {...selectedIds} : await pending.future;
  }

  @override
  Future<List<AssetPathEntity>> albums() async => [
    AssetPathEntity(id: 'synthetic-album', name: 'Synthetic saved album'),
    AssetPathEntity(id: 'new-album', name: 'New saved album'),
  ];
}

class _CatalogAnchorAlbum extends AssetPathEntity {
  _CatalogAnchorAlbum(this.photos) : super(id: 'synthetic-album', name: 'Synthetic');
  final List<AssetEntity> photos;

  @override
  Future<int> get assetCountAsync async => photos.length;

  @override
  Future<List<AssetEntity>> getAssetListRange({
    required int start, required int end, RequestType? type,
  }) async => photos.sublist(start, end);
}

class _DelayedAnchorAlbum extends AssetPathEntity {
  _DelayedAnchorAlbum() : super(id: 'synthetic-album', name: 'Delayed anchor');
  final anchor = Completer<List<AssetEntity>>();
  final ranges = <String>[];
  final _countCalls = <int>[];
  int get countCalls => _countCalls.length;

  @override
  Future<int> get assetCountAsync async {
    _countCalls.add(countCalls + 1);
    return 1;
  }

  @override
  Future<List<AssetEntity>> getAssetListRange({
    required int start, required int end, RequestType? type,
  }) {
    ranges.add('$start:$end');
    return anchor.future;
  }
}

class _BlockedIndex extends VisualIndex {
  final requests = <String, Completer<void>>{};
  final indexRequests = <List<String>>[];

  @override
  Future<void> index(List<AssetEntity> selectedPhotos) async {
    indexRequests.add(selectedPhotos.map((p) => p.id).toList());
  }

  @override
  Future<void> load() async {}

  @override
  Future<void> forget(String id) {
    final pending = Completer<void>();
    requests[id] = pending;
    return pending.future;
  }

  void finish(String id) => requests[id]!.complete();
  void fail(String id) => requests[id]!.completeError(StateError('synthetic index removal failure'));
}

class _UnavailableStartupIndex extends _BlockedIndex {
  int preloadCalls = 0;
  bool _unavailable = false;

  @override
  bool get loadUnavailable => _unavailable;

  @override
  Future<void> preload() async {
    preloadCalls++;
    _unavailable = preloadCalls == 1;
    notifyListeners();
  }
}

Finder get _canvas => find.byType(DriftCanvas<AssetEntity>);

Future<void> _openHome(WidgetTester tester, _Gallery source, _BlockedIndex index) async {
  await tester.pumpWidget(MaterialApp(
    home: GalleryHome(source: source, visualIndex: index),
  ));
  await tester.pumpAndSettle();
  expect(_canvas, findsOneWidget);
}

Future<PhotoDetail> _openDetail(WidgetTester tester, DriftCanvas<AssetEntity> canvas, AssetEntity photo) async {
  canvas.onOpen(photo);
  await tester.pumpAndSettle();
  return tester.widget<PhotoDetail>(find.byType(PhotoDetail));
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    GalleryThumbnailCache.instance.clear();
  });
  tearDown(GalleryThumbnailCache.instance.clear);

  testWidgets('settings waits for durable album selection on startup and resume',
      (tester) async {
    final initial = Completer<Set<String>>();
    final source = _DelayedSelectionGallery([_Photo('synthetic-photo')])
      ..nextSelection = initial;
    await tester.pumpWidget(MaterialApp(
      home: GalleryHome(source: source, visualIndex: _BlockedIndex()),
    ));
    await tester.pump();
    expect(source.selectionReads, 1);
    final settings = find.byWidgetPredicate((w) => w is IconButton &&
        w.tooltip == GalleryLocale.t('settings'));
    expect(tester.widget<IconButton>(settings).onPressed, isNull);
    await tester.tap(settings);
    await tester.pump();
    expect(find.byType(CheckboxListTile), findsNothing);

    initial.complete({'synthetic-album'});
    await tester.pumpAndSettle();
    final stale = tester.widget<IconButton>(settings).onPressed!;
    await tester.tap(settings);
    await tester.pumpAndSettle();
    final oldAlbum = find.widgetWithText(CheckboxListTile, 'Synthetic saved album');
    expect(tester.widget<CheckboxListTile>(oldAlbum).value, isTrue);
    await tester.tap(find.widgetWithText(OutlinedButton, GalleryLocale.t('cancel')));
    await tester.pumpAndSettle();

    final resumed = Completer<Set<String>>();
    source
      ..selectedIds = {'new-album'}
      ..nextSelection = resumed;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(tester.widget<IconButton>(settings).onPressed, isNull);
    // A callback retained from before pause must also be rejected.
    stale();
    await tester.pump();
    expect(find.byType(CheckboxListTile), findsNothing);

    resumed.complete({'new-album'});
    await tester.pumpAndSettle();
    await tester.tap(settings);
    await tester.pumpAndSettle();
    final newAlbum = find.widgetWithText(CheckboxListTile, 'New saved album');
    expect(tester.widget<CheckboxListTile>(oldAlbum).value, isFalse);
    expect(tester.widget<CheckboxListTile>(newAlbum).value, isTrue);
    await tester.tap(find.widgetWithText(OutlinedButton, GalleryLocale.t('cancel')));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('confirmed selection survives a downstream gallery read error',
      (tester) async {
    final source = _DelayedSelectionGallery([_Photo('synthetic-photo')])
      ..failNextQuery = true;
    await tester.pumpWidget(MaterialApp(
      home: GalleryHome(source: source, visualIndex: _BlockedIndex()),
    ));
    await tester.pumpAndSettle();
    expect(find.text(GalleryLocale.t('galleryLoadError')), findsOneWidget);
    final settings = find.byWidgetPredicate((w) => w is IconButton &&
        w.tooltip == GalleryLocale.t('settings'));
    expect(tester.widget<IconButton>(settings).onPressed, isNotNull);
    await tester.tap(settings);
    await tester.pumpAndSettle();
    final existing = find.widgetWithText(CheckboxListTile, 'Synthetic saved album');
    expect(tester.widget<CheckboxListTile>(existing).value, isTrue);
    await tester.tap(find.widgetWithText(OutlinedButton, GalleryLocale.t('cancel')));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('completed selection read error retains explicit settings recovery',
      (tester) async {
    final pending = Completer<Set<String>>();
    final source = _DelayedSelectionGallery([_Photo('synthetic-photo')])
      ..nextSelection = pending;
    await tester.pumpWidget(MaterialApp(
      home: GalleryHome(source: source, visualIndex: _BlockedIndex()),
    ));
    await tester.pump();
    pending.completeError(StateError('synthetic selection read failure'));
    await tester.pumpAndSettle();
    expect(find.text(GalleryLocale.t('galleryLoadError')), findsOneWidget);
    final settings = find.byWidgetPredicate((w) => w is IconButton &&
        w.tooltip == GalleryLocale.t('settings'));
    expect(tester.widget<IconButton>(settings).onPressed, isNotNull);
    await tester.tap(settings);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(CheckboxListTile, 'Synthetic saved album'),
        findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, GalleryLocale.t('cancel')));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('transient gallery failure offers a single localized retry', (tester) async {
    final photo = _Photo('retry-photo');
    final source = _Gallery([photo])..failNextQuery = true;
    await tester.pumpWidget(MaterialApp(
      home: GalleryHome(source: source, visualIndex: _BlockedIndex()),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('synthetic-private-provider-path'), findsNothing);
    expect(find.text(GalleryLocale.t('galleryLoadError')), findsOneWidget);
    expect(_canvas, findsNothing);
    expect(source.photoQueries, 1);
    final retry = find.widgetWithText(FilledButton, GalleryLocale.t('retry'));
    final stale = tester.widget<FilledButton>(retry).onPressed!;
    stale();
    stale();
    await tester.pumpAndSettle();
    expect(source.photoQueries, 2);
    expect(tester.widget<DriftCanvas<AssetEntity>>(_canvas).items.map((p) => p.id), [photo.id]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('unreadable favorites do not block photos or permit blind writes',
      (tester) async {
    final favorite = _Photo('stored-favorite');
    final other = _Photo('other-photo');
    final source = _Gallery([favorite, other])
      ..stored = {favorite.id}
      ..failNextFavoriteRead = true;
    final index = _BlockedIndex();
    await _openHome(tester, source, index);

    expect(source.photoQueries, 1);
    expect(find.text(GalleryLocale.t('galleryLoadError')), findsNothing);
    expect(find.text(GalleryLocale.t('favoritesUnavailable')), findsOneWidget);
    expect(tester.widget<DriftCanvas<AssetEntity>>(_canvas)
      .items.map((p) => p.id), [favorite.id, other.id]);
    expect(tester.widget<IconButton>(
      find.byWidgetPredicate((w) => w is IconButton &&
        w.tooltip == GalleryLocale.t('favoritesUnavailable'))).onPressed, isNull);

    final detail = await _openDetail(
      tester, tester.widget<DriftCanvas<AssetEntity>>(_canvas), favorite);
    expect(detail.favoriteAvailability!.value, isFalse);
    expect(detail.isFavorite(favorite), isFalse);
    expect(tester.widget<IconButton>(
      find.byWidgetPredicate((w) => w is IconButton &&
        w.tooltip == GalleryLocale.t('favoritesUnavailable'))).onPressed, isNull);
    await expectLater(detail.onFavorite(favorite), throwsStateError);
    expect(source.favoriteSaves, 0);
    expect(source.stored, {favorite.id});
    Navigator.of(tester.element(find.byType(PhotoDetail))).pop();
    await tester.pumpAndSettle();

    // A repeat failure and stale retry callbacks must not erase the data
    // or issue multiple refreshes. Recover on one subsequent durable read.
    source.failNextFavoriteRead = true;
    final retry = find.byKey(const Key('gallerydrift-favorites-read-retry'));
    final stale = tester.widget<TextButton>(retry).onPressed!;
    stale();
    stale();
    await tester.pumpAndSettle();
    expect(source.photoQueries, 2);
    expect(retry, findsOneWidget);
    expect(_canvas, findsOneWidget);
    expect(source.favoriteSaves, 0);
    expect(source.stored, {favorite.id});

    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(source.photoQueries, 3);
    expect(retry, findsNothing);
    await tester.tap(find.byTooltip(GalleryLocale.t('favorites')));
    await tester.pumpAndSettle();
    expect(tester.widget<DriftCanvas<AssetEntity>>(_canvas)
      .items.map((p) => p.id), [favorite.id]);
    expect(source.favoriteSaves, 0);
    expect(source.stored, {favorite.id});
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('favorite metadata failure does not bypass denied media access',
      (tester) async {
    final source = _Gallery([_Photo('denied-photo')])
      ..failNextFavoriteRead = true
      ..access = PermissionState.denied;
    await tester.pumpWidget(MaterialApp(
      home: GalleryHome(source: source, visualIndex: _BlockedIndex()),
    ));
    await tester.pumpAndSettle();
    expect(find.text(GalleryLocale.t('denied')), findsOneWidget);
    expect(find.byKey(const Key('gallerydrift-favorites-read-retry')), findsNothing);
    expect(_canvas, findsNothing);
    expect(source.photoQueries, 0);
    expect(source.favoriteSaves, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a failed full-access refresh invalidates a stale detail favorite action',
      (tester) async {
    final photo = _Photo('stored-favorite');
    final source = _Gallery([photo])..stored = {photo.id};
    final index = _BlockedIndex();
    await _openHome(tester, source, index);
    final detail = await _openDetail(
      tester, tester.widget<DriftCanvas<AssetEntity>>(_canvas), photo);
    final favoriteAction = find.byWidgetPredicate((w) =>
      w is IconButton && w.tooltip == GalleryLocale.t('favorites'));
    final stale = tester.widget<IconButton>(favoriteAction).onPressed!;
    expect(detail.isFavorite(photo), isTrue);
    source.failNextFavoriteRead = true;

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    // Standalone detail may survive a full-access recheck, but favorites
    // are no longer authoritative and a captured callback cannot write.
    expect(find.byType(PhotoDetail), findsOneWidget);
    expect(detail.favoriteAvailability!.value, isFalse);
    expect(detail.isFavorite(photo), isFalse);
    expect(tester.widget<IconButton>(
      find.byWidgetPredicate((w) => w is IconButton &&
        w.tooltip == GalleryLocale.t('favoritesUnavailable'))).onPressed, isNull);
    stale();
    await tester.pumpAndSettle();
    expect(source.favoriteSaves, 0);
    expect(source.stored, {photo.id});
    Navigator.of(tester.element(find.byType(PhotoDetail))).pop();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('gallerydrift-favorites-read-retry')), findsOneWidget);
    expect(_canvas, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('denied access offers settings and does not query photos', (tester) async {
    final source = _Gallery([_Photo('denied-photo')])..access = PermissionState.denied;
    await tester.pumpWidget(MaterialApp(
      home: GalleryHome(source: source, visualIndex: _BlockedIndex()),
    ));
    await tester.pumpAndSettle();
    expect(find.text(GalleryLocale.t('denied')), findsOneWidget);
    expect(find.widgetWithText(FilledButton, GalleryLocale.t('settings')), findsOneWidget);
    expect(find.widgetWithText(FilledButton, GalleryLocale.t('retry')), findsNothing);
    expect(source.photoQueries, 0);
    expect(_canvas, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('empty favorites offers all photos without requery', (tester) async {
    final photo = _Photo('not-favorite');
    final source = _Gallery([photo])..stored = {};
    await _openHome(tester, source, _BlockedIndex());
    await tester.tap(find.byTooltip(GalleryLocale.t('favorites')));
    await tester.pumpAndSettle();
    expect(find.text(GalleryLocale.t('noFavorites')), findsOneWidget);
    expect(find.text(GalleryLocale.t('noPhotos')), findsNothing);
    expect(_canvas, findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, GalleryLocale.t('showAllPhotos')));
    await tester.pumpAndSettle();
    expect(tester.widget<DriftCanvas<AssetEntity>>(_canvas).items.map((p) => p.id), [photo.id]);
    expect(source.photoQueries, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('unavailable visual index offers load retry without media analysis',
      (tester) async {
    final source = _Gallery([_Photo('local-photo')]);
    final index = _UnavailableStartupIndex();
    await _openHome(tester, source, index);
    expect(index.preloadCalls, 1);

    await tester.tap(find.ancestor(
      of: find.text(GalleryLocale.t('search')),
      matching: find.byWidgetPredicate((w) => w is OutlinedButton)));
    await tester.pumpAndSettle();
    expect(find.text(GalleryLocale.t('visualLoadError')), findsOneWidget);
    expect(find.text(GalleryLocale.t('analyzePhotos')), findsNothing);
    final clear = find.byWidgetPredicate((widget) =>
        widget is IconButton && widget.tooltip == GalleryLocale.t('clearVisualIndex'));
    expect(tester.widget<IconButton>(clear).onPressed, isNull);

    await tester.tap(find.widgetWithText(TextButton, GalleryLocale.t('retry')));
    await tester.pumpAndSettle();
    expect(index.preloadCalls, 2);
    expect(index.indexRequests, isEmpty);
    expect(find.text(GalleryLocale.t('visualLoadError')), findsNothing);
    expect(find.text(GalleryLocale.t('analyzePhotos')), findsOneWidget);
    expect(tester.widget<IconButton>(clear).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('full-access resume invalidates old search results and stale index callbacks',
      (tester) async {
    final oldPhoto = _Photo('obsolete-photo');
    final newPhoto = _Photo('replacement-photo');
    final source = _Gallery([oldPhoto]);
    final index = _BlockedIndex();
    await _openHome(tester, source, index);

    Future<void> openSearch(String query) async {
      await tester.tap(find.ancestor(
        of: find.text(GalleryLocale.t('search')),
        matching: find.byWidgetPredicate((w) => w is OutlinedButton)));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), query);
      await tester.pumpAndSettle();
    }

    await openSearch('obsolete');
    expect(find.text(oldPhoto.id), findsOneWidget);
    final analyze = find.ancestor(
      of: find.text(GalleryLocale.t('analyzePhotos')),
      matching: find.byWidgetPredicate((w) => w is TextButton));
    final staleAnalyze = tester.widget<TextButton>(analyze).onPressed!;
    staleAnalyze();
    expect(index.indexRequests, [[oldPhoto.id]]);

    // Same selected album and still authorized: its actual contents changed
    // while Android was outside the gallery. Old route snapshots are invalid.
    source.photos..clear()..add(newPhoto);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    staleAnalyze(); // a queued callback before the next rendered frame
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    staleAnalyze(); // old callback after the full-access check succeeded
    expect(index.indexRequests, [[oldPhoto.id]]);
    expect(find.text(oldPhoto.id), findsNothing);
    expect(analyze, findsNothing);
    final changed = find.text(GalleryLocale.t('mediaAccessChanged'));
    expect(changed, findsOneWidget);

    Navigator.of(tester.element(changed)).pop();
    await tester.pumpAndSettle();
    expect(tester.widget<DriftCanvas<AssetEntity>>(_canvas).items.map((p) => p.id), [newPhoto.id]);
    await openSearch('replacement');
    expect(find.text(newPhoto.id), findsOneWidget);
    await tester.tap(analyze);
    expect(index.indexRequests, [[oldPhoto.id], [newPhoto.id]]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('changed persisted album selection invalidates old viewer during full access refresh', (tester) async {
    final oldPhoto = _Photo('old-album-photo');
    final newPhoto = _Photo('new-album-photo');
    final source = _Gallery([oldPhoto]);
    await _openHome(tester, source, _BlockedIndex());
    final canvas = tester.widget<DriftCanvas<AssetEntity>>(_canvas);
    await _openDetail(tester, canvas, oldPhoto);
    source.selectedIds = {'new-album'};
    source.photos..clear()..add(newPhoto);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.byType(PhotoDetail), findsNothing);
    final changed = find.text(GalleryLocale.t('mediaAccessChanged'));
    expect(changed, findsOneWidget);
    Navigator.of(tester.element(changed)).pop();
    await tester.pumpAndSettle();
    expect(tester.widget<DriftCanvas<AssetEntity>>(_canvas).items.map((p) => p.id), [newPhoto.id]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('stale album anchor refreshes the parent catalog before reopening', (tester) async {
    final oldPhoto = _Photo('old-anchor');
    final newPhoto = _Photo('new-anchor');
    final source = _Gallery([oldPhoto]);
    await _openHome(tester, source, _BlockedIndex());
    final canvas = tester.widget<DriftCanvas<AssetEntity>>(_canvas);

    // MediaStore changes after the canvas snapshot, without a lifecycle event.
    // The old viewer index now belongs to a different photo.
    source.anchorAlbum = _CatalogAnchorAlbum([newPhoto]);
    source.photos..clear()..add(newPhoto);
    await _openDetail(tester, canvas, oldPhoto);
    expect(source.photoQueries, 2);
    final changed = find.text(GalleryLocale.t('albumChanged'));
    expect(changed, findsOneWidget);
    expect(find.byKey(const Key('gallerydrift-album-pageview')), findsNothing);
    Navigator.of(tester.element(changed)).pop();
    await tester.pumpAndSettle();
    expect(tester.widget<DriftCanvas<AssetEntity>>(_canvas).items.map((p) => p.id), [newPhoto.id]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('late pre-pause album anchor cannot admit pages after full-access recheck', (tester) async {
    final oldPhoto = _Photo('old-delayed-anchor');
    final newPhoto = _Photo('new-after-pause');
    final album = _DelayedAnchorAlbum();
    final source = _Gallery([oldPhoto])..anchorAlbum = album;
    await _openHome(tester, source, _BlockedIndex());
    final canvas = tester.widget<DriftCanvas<AssetEntity>>(_canvas);
    await _openDetail(tester, canvas, oldPhoto);
    expect(album.countCalls, 1);
    expect(album.ranges, ['0:1']);

    source.photos..clear()..add(newPhoto);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    // Let the pre-pause anchor finish before the next rendered frame. Its
    // old scope lease must prevent a second count or any neighbor page.
    album.anchor.complete([oldPhoto]);
    await tester.pumpAndSettle();
    expect(album.countCalls, 1);
    expect(album.ranges, ['0:1']);
    expect(find.byType(PhotoDetail), findsNothing);
    expect(find.text(GalleryLocale.t('mediaAccessChanged')), findsOneWidget);
    final changed = find.text(GalleryLocale.t('mediaAccessChanged'));
    Navigator.of(tester.element(changed)).pop();
    await tester.pumpAndSettle();
    expect(tester.widget<DriftCanvas<AssetEntity>>(_canvas).items.map((p) => p.id), [newPhoto.id]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a stale canvas callback cannot read a photo after confirmed trash',
      (tester) async {
    final a = _Photo('a');
    final b = _Photo('b');
    final c = _Photo('c');
    final source = _Gallery([a, b, c]);
    final index = _BlockedIndex();
    await _openHome(tester, source, index);
    final canvas = tester.widget<DriftCanvas<AssetEntity>>(_canvas);
    final context = tester.element(_canvas);
    final detail = await _openDetail(tester, canvas, a);

    // Drive the real callback receiving a successful OS trash result, with
    // derived-index writes blocked. No platform permission or data is touched.
    final first = detail.onTrashed(a);
    final second = detail.onTrashed(b);
    try {
      final readsA = a.loads;
      final readsB = b.loads;
      await canvas.prefetchItem!(context, a, 1.0);
      await canvas.prefetchItem!(context, b, 1.0);
      expect(a.loads, readsA, reason: 'late warmup after trash');
      expect(b.loads, readsB, reason: 'second late warmup after trash');
    } finally {
      // Out-of-order completion cannot resurrect a removed favorite.
      index.finish('b');
      await second;
      index.finish('a');
      await first;
    }
    expect(source.stored, {'c'});
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('confirmed trash propagates index storage failure while removing local photo and favorite',
      (tester) async {
    final a = _Photo('trash');
    final b = _Photo('keep');
    final source = _Gallery([a, b]);
    final index = _BlockedIndex();
    await _openHome(tester, source, index);
    final canvas = tester.widget<DriftCanvas<AssetEntity>>(_canvas);
    final detail = await _openDetail(tester, canvas, a);

    final failure = expectLater(detail.onTrashed(a), throwsStateError);
    index.fail(a.id);
    // The parent callback must report the failed metadata cleanup even
    // though the OS trash has already succeeded. PhotoDetail owns the
    // existing localized warning; do not re-attempt native trash.
    await failure;
    expect(source.stored, {b.id});
    Navigator.of(tester.element(find.byType(PhotoDetail))).pop();
    await tester.pumpAndSettle();
    expect(tester.widget<DriftCanvas<AssetEntity>>(_canvas).items.map((p) => p.id), [b.id]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('paused and revoked scope rejects pending canvas warmup',
      (tester) async {
    final photo = _Photo('previously-authorized');
    final source = _Gallery([photo]);
    final index = _BlockedIndex();
    await _openHome(tester, source, index);
    final canvas = tester.widget<DriftCanvas<AssetEntity>>(_canvas);
    final context = tester.element(_canvas);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    try {
      final reads = photo.loads;
      await canvas.prefetchItem!(context, photo, 1.0);
      expect(photo.loads, reads, reason: 'no warmup before permission recheck');
    } finally {
      source.access = PermissionState.denied;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    }
    expect(_canvas, findsNothing);
    final reads = photo.loads;
    await canvas.prefetchItem!(context, photo, 1.0);
    expect(photo.loads, reads, reason: 'no warmup from revoked old list');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('in-flight refresh cannot revive a just-trashed asset',
      (tester) async {
    final a = _Photo('trash');
    final b = _Photo('keep');
    final source = _Gallery([a, b]);
    final index = _BlockedIndex();
    await _openHome(tester, source, index);
    final canvas = tester.widget<DriftCanvas<AssetEntity>>(_canvas);
    final detail = await _openDetail(tester, canvas, a);
    source.pendingPhotos = Completer<List<AssetEntity>>();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(source.pendingStarted, isTrue);

    // Old refresh snapshot predates the confirmed trash. The callback may
    // arrive while the media route is temporarily offstage.
    final removal = detail.onTrashed(a);
    index.finish(a.id);
    await removal;
    source.pendingPhotos!.complete([a, b]);
    await tester.pumpAndSettle();
    // Back from the retained full-access viewer.
    final route = tester.element(find.byType(PhotoDetail));
    Navigator.of(route).pop();
    await tester.pumpAndSettle();
    final updated = tester.widget<DriftCanvas<AssetEntity>>(_canvas);
    expect(updated.items.map((photo) => photo.id), [b.id]);
    expect(source.stored, {b.id});
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a late favorite save cannot revive trash across a new refresh',
      (tester) async {
    final a = _Photo('late-favorite');
    final b = _Photo('keep');
    final source = _Gallery([a, b])..stored = {b.id};
    final index = _BlockedIndex();
    await _openHome(tester, source, index);
    final canvas = tester.widget<DriftCanvas<AssetEntity>>(_canvas);
    final detail = await _openDetail(tester, canvas, a);
    final holdSave = Completer<void>();
    source.nextSave = holdSave;
    final toggle = detail.onFavorite(a);
    await tester.pump();
    expect(source.saveBlocked, isTrue);

    final removal = detail.onTrashed(a);
    source.pendingPhotos = Completer<List<AssetEntity>>();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    holdSave.complete();
    await toggle;
    index.finish(a.id);
    await removal;
    await tester.pump();
    expect(source.pendingStarted, isTrue);
    source.pendingPhotos!.complete([a, b]);
    await tester.pumpAndSettle();
    final route = tester.element(find.byType(PhotoDetail));
    Navigator.of(route).pop();
    await tester.pumpAndSettle();
    expect(tester.widget<DriftCanvas<AssetEntity>>(_canvas).items.map((p) => p.id), [b.id]);
    expect(source.stored, {b.id});
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a later favorite toggle preserves an earlier uncertain committed write',
      (tester) async {
    final a = _Photo('uncertain-favorite');
    final b = _Photo('next-favorite');
    final c = _Photo('keep');
    final source = _Gallery([a, b, c])..stored = {c.id};
    final index = _BlockedIndex();
    await _openHome(tester, source, index);
    final canvas = tester.widget<DriftCanvas<AssetEntity>>(_canvas);
    final detail = await _openDetail(tester, canvas, a);
    final holdSave = Completer<void>();
    source.nextSave = holdSave;
    source.commitBeforeSaveError = true;
    final failed = expectLater(detail.onFavorite(a), throwsStateError);
    await tester.pump();
    expect(source.saveBlocked, isTrue);
    holdSave.completeError(StateError('uncertain write committed'));
    await failed;
    expect(source.stored, {a.id, c.id});
    await detail.onFavorite(b);
    expect(source.stored, {a.id, b.id, c.id});
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final recoveryReadable in [true, false]) {
    testWidgets('same-photo retry follows visible favorite intent; recoveryReadable=$recoveryReadable',
        (tester) async {
      final a = _Photo('uncertain-same');
      final b = _Photo('keep-same');
      final source = _Gallery([a, b])..stored = {b.id};
      final index = _BlockedIndex();
      await _openHome(tester, source, index);
      final canvas = tester.widget<DriftCanvas<AssetEntity>>(_canvas);
      final detail = await _openDetail(tester, canvas, a);
      final holdSave = Completer<void>();
      source.nextSave = holdSave;
      source.commitBeforeSaveError = true;
      final failed = expectLater(detail.onFavorite(a), throwsStateError);
      await tester.pump();
      expect(source.saveBlocked, isTrue);
      source.failNextFavoriteRead = !recoveryReadable;
      holdSave.completeError(StateError('uncertain write committed'));
      await failed;
      await tester.pump();
      expect(source.stored, {a.id, b.id});
      expect(detail.isFavorite(a), recoveryReadable);
      await detail.onFavorite(a);
      expect(source.stored, recoveryReadable ? {b.id} : {a.id, b.id});
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('failed favorite write does not poison subsequent mutation',
      (tester) async {
    final a = _Photo('retry-favorite');
    final b = _Photo('keep');
    final source = _Gallery([a, b])..stored = {b.id};
    final index = _BlockedIndex();
    await _openHome(tester, source, index);
    final canvas = tester.widget<DriftCanvas<AssetEntity>>(_canvas);
    final detail = await _openDetail(tester, canvas, a);
    final holdSave = Completer<void>();
    source.nextSave = holdSave;
    final failed = expectLater(detail.onFavorite(a), throwsStateError);
    await tester.pump();
    expect(source.saveBlocked, isTrue);
    holdSave.completeError(StateError('synthetic write failure'));
    await failed;
    expect(source.stored, {b.id});
    await detail.onFavorite(a);
    expect(source.stored, {a.id, b.id});
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
