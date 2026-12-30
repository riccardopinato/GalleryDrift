import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/painting.dart';
import 'package:drift_core/drift_core.dart';
import 'package:photo_manager/photo_manager.dart';
import 'localization.dart';
import 'services/local_gallery.dart';
import 'services/media_access_epoch.dart';
import 'search/combined_search.dart';
import 'search/visual_index.dart';
import 'screens/album_settings.dart';
import 'screens/photo_detail.dart';
import 'widgets/local_photo.dart';
import 'services/gallery_thumbnail_cache.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await GalleryLocale.initialize();
  PaintingBinding.instance.imageCache.maximumSize = 110;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 48 * 1024 * 1024;
  runApp(const GalleryDriftApp());
}

class GalleryDriftApp extends StatelessWidget {
  const GalleryDriftApp({super.key});
  @override Widget build(BuildContext context) =>
    ValueListenableBuilder<String>(valueListenable:GalleryLocale.current,
      builder:(context,language,_)=>MaterialApp(
        title:'Gallery Drift',debugShowCheckedModeBanner:false,
        theme:ThemeData(brightness:Brightness.dark,
          scaffoldBackgroundColor:const Color(0xFF101117),
          colorScheme:ColorScheme.fromSeed(seedColor:const Color(0xFFE5C8A5),
            brightness:Brightness.dark)),
        home:const GalleryHome()));
}

class GalleryHome extends StatefulWidget {
  const GalleryHome({super.key, this.source, this.visualIndex});
  final LocalGallery? source;
  final VisualIndex? visualIndex;
  @override State<GalleryHome> createState()=>_GalleryHomeState();
}

class _GalleryHomeState extends State<GalleryHome>
    with WidgetsBindingObserver {
  late final LocalGallery _source;
  late final VisualIndex _visual;
  final _accessEpoch = MediaAccessEpoch();
  final _openViewEpoch = ValueNotifier<int>(0);
  // Search captures a catalog snapshot, not an individual media identity.
  // Even full-to-full access does not prove that snapshot is still current.
  final _searchViewEpoch = ValueNotifier<int>(0);
  final _checkingAccess = ValueNotifier<bool>(true);
  // Unreadable favorites are a metadata failure, not a MediaStore failure.
  final _favoritesAvailable = ValueNotifier<bool>(true);
  bool _paused = false;
  int _openAlbumViews = 0;
  Set<String> _selected = {};
  Set<String> _favorites = {};
  List<AssetEntity> _assets=[];
  // Confirmed trash operations exclude IDs from a refresh already in flight.
  // A subsequent, fresh MediaStore query may see an externally restored item.
  final _trashedSinceRefresh = <String>{};
  final _trashPersistencePending = <String>{};
  Future<void> _favoritesTail = Future<void>.value();
  int _favoritesRevision = 0;
  bool _busy=true, _favoritesOnly=false;
  String? _error;

  @override void initState() {
    super.initState();
    _source = widget.source ?? LocalGallery();
    _visual = widget.visualIndex ?? VisualIndex();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_visual.preload());
    unawaited(_refresh());
  }

  @override void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _openViewEpoch.dispose();
    _searchViewEpoch.dispose();
    _checkingAccess.dispose();
    _favoritesAvailable.dispose();
    _visual.dispose();
    super.dispose();
  }

  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _paused = true;
      _checkingAccess.value = true;
      _accessEpoch.begin();
      // A full-access permission enum does not certify that an album's
      // position-based pages survived a trip outside the app. Invalidate
      // album viewers (including delayed anchor reads); standalone media
      // views retain the existing permission revalidation policy.
      if (_openAlbumViews > 0) _openViewEpoch.value++;
      _searchViewEpoch.value++;
      _visual.cancel();
      _source.invalidatePositions();
      GalleryThumbnailCache.instance.clear();
    } else if (state == AppLifecycleState.resumed && _paused) {
      _paused = false;
      unawaited(_refresh());
    }
  }

  Future<void> _refresh({bool selectionChanged = false}) async {
    if (_paused) return;
    final revision = _accessEpoch.begin();
    _searchViewEpoch.value++;
    _visual.cancel();
    _trashedSinceRefresh
      ..clear()
      ..addAll(_trashPersistencePending);
    _checkingAccess.value = true;
    setState(() {_busy=true;_error=null;_assets=[];});
    GalleryThumbnailCache.instance.clear();
    _source.invalidatePositions();
    if (selectionChanged) {
      _openViewEpoch.value++;
    }
    try {
      final selected=await _source.selected();
      if (!mounted || !_accessEpoch.isCurrent(revision)) return;
      if (!selectionChanged &&
          (selected.length != _selected.length || !selected.containsAll(_selected))) {
        _openViewEpoch.value++;
      }
      // Selection metadata is already authoritative, even if a later
      // permission, favorite or MediaStore query fails. Store only this
      // confirmed snapshot; media admission remains guarded below.
      _selected = Set<String>.of(selected);
      await _favoritesTail;
      final favoritesRevision = _favoritesRevision;
      Set<String>? readFavorites;
      try {
        readFavorites = await _source.favorites();
      } catch (_) {
        // Do not overwrite or interpret an unreadable persisted favorite set
        // as empty. Photo admission is independent of this metadata.
      }
      if (!mounted || !_accessEpoch.isCurrent(revision)) return;
      final favorites = readFavorites;
      final access = selected.isNotEmpty ? await _source.permission() : null;
      if (!mounted || !_accessEpoch.isCurrent(revision)) return;
      if (!_accessEpoch.canKeepOpenViews(
          fullAccess: access == PermissionState.authorized)) {
        _openViewEpoch.value++;
      }
      final photos=selected.isNotEmpty && (access?.hasAccess ?? false)
          ? await _source.selectedPhotos(selected) : <AssetEntity>[];
      if (!mounted || !_accessEpoch.isCurrent(revision)) return;
      // A slow store query may have rebuilt positions from its old snapshot.
      for (final id in _trashedSinceRefresh) {
        _source.applyTrashed(id);
      }
      setState((){
        if (favorites == null) {
          _favoritesAvailable.value = false;
          _favoritesOnly = false;
        } else if (favoritesRevision == _favoritesRevision) {
          _favorites = favorites;
          _favoritesAvailable.value = true;
        }
        _favorites = _favorites.difference(_trashedSinceRefresh);
        _assets=photos.where((photo) => !_trashedSinceRefresh.contains(photo.id)).toList();
        _busy=false;_error=selected.isNotEmpty &&
          !(access?.hasAccess ?? false) ? 'denied' : null;});
    } catch (_) {
      if (!mounted || !_accessEpoch.isCurrent(revision)) return;
      _accessEpoch.canKeepOpenViews(fullAccess: false);
      _openViewEpoch.value++;
      setState((){_busy=false;_assets=[];_error='galleryLoadError';});
    } finally {
      if (mounted && _accessEpoch.isCurrent(revision)) {
        _checkingAccess.value = false;
      }
    }
  }

  void _retryRefresh() {
    if (!mounted || _paused || _busy ||
        (_error != 'galleryLoadError' &&
          !(_error == null && !_favoritesAvailable.value))) return;
    unawaited(_refresh());
  }

  Widget _guardMediaView(int epoch, Widget child,
      {bool detail = false, ValueNotifier<int>? scope}) =>
      ValueListenableBuilder<int>(
        valueListenable: scope ?? _openViewEpoch,
        builder: (context, current, _) {
          if (current != epoch) {
            final message = Center(
              child: Text(GalleryLocale.t('mediaAccessChanged')),
            );
            return detail ? Scaffold(appBar: AppBar(), body: message) : message;
          }
          return ValueListenableBuilder<bool>(
            valueListenable: _checkingAccess,
            child: child,
            builder: (_, checking, guarded) => Stack(
              fit: StackFit.expand,
              children: [
                Offstage(
                  offstage: checking,
                  child: ExcludeFocus(excluding: checking, child: guarded!),
                ),
                if (checking) const Center(child: CircularProgressIndicator()),
              ],
            ),
          );
        },
      );

  Future<void> _openSettings() async {
    // Settings edits the complete album-selection snapshot supplied here.
    // Never open it while a durable selection/access refresh is in flight.
    if (!mounted || _paused || _checkingAccess.value ||
        ModalRoute.of(context)?.isCurrent != true) return;
    final changed=await showAlbumSettings(context,_source,_selected);
    // Android permission changes persist even if the album sheet is cancelled.
    if (mounted) await _refresh(selectionChanged: changed == true);
  }

  Future<void> _queueFavoriteMutation(Future<void> Function() mutation) {
    final write = _favoritesTail.then((_) => mutation());
    // Failed writes are reported to their caller without poisoning the queue.
    _favoritesTail = write.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return write;
  }

  Future<void> _toggleFavorite(AssetEntity photo, int viewEpoch) =>
      _queueFavoriteMutation(() async {
        bool canMutate() => mounted && !_paused && !_checkingAccess.value &&
            viewEpoch == _openViewEpoch.value &&
            !_trashedSinceRefresh.contains(photo.id);
        if (!canMutate()) return;
        if (!_favoritesAvailable.value) {
          throw StateError('Favorites unavailable; retry in gallery');
        }
        final desired = !_favorites.contains(photo.id);
        final next = await _source.favorites();
        if (!canMutate()) return;
        if (!_favoritesAvailable.value) {
          throw StateError('Favorites unavailable; retry in gallery');
        }
        if (desired) {
          next.add(photo.id);
        } else {
          next.remove(photo.id);
        }
        try {
          await _source.saveFavorites(next);
        } catch (_) {
          try {
            final actual = await _source.favorites();
            if (mounted) setState(() {
              _favoritesRevision++;
              _favorites = actual.difference(_trashedSinceRefresh);
            });
          } catch (_) {
            // Last known UI retained; the next mutation requires a durable
            // read and applies the visible intent, not a blind disk toggle.
          }
          rethrow;
        }
        if (mounted) setState(() {
          _favoritesRevision++;
          _favorites = next.difference(_trashedSinceRefresh);
        });
      });

  Future<void> _onTrashed(AssetEntity photo) async {
    if (!_trashPersistencePending.add(photo.id)) return;
    _trashedSinceRefresh.add(photo.id);
    if (mounted) _searchViewEpoch.value++;
    _source.applyTrashed(photo.id);
    // Remove the asset synchronously before evicting and awaiting storage.
    // The canvas can still have a scheduled warmup from its old item list.
    void removeLocal() {
      _favoritesRevision++;
      _favorites = _favorites.difference(_trashedSinceRefresh);
      _assets = _assets.where((a) => a.id != photo.id).toList();
    }
    if (mounted) {
      setState(removeLocal);
    } else {
      removeLocal();
    }
    GalleryThumbnailCache.instance.evict(photo.id);
    try {
      await Future.wait<void>([
        // Serialize with an already-started favorite toggle, and compute the
        // latest set at execution time. Even a formerly non-favorite ID may
        // have a pending toggle which needs to be removed from preferences.
        _queueFavoriteMutation(() async {
          final current = await _source.favorites();
          final next = current.difference(_trashedSinceRefresh);
          await _source.saveFavorites(next);
          if (mounted) setState(() {
            _favoritesRevision++;
            _favorites = next.difference(_trashedSinceRefresh);
          });
        }),
        _visual.forget(photo.id),
      ]);
    } finally {
      _trashPersistencePending.remove(photo.id);
    }
  }

  Future<void> _openPhoto(AssetEntity photo) async {
    if (_checkingAccess.value || !_assets.any((x) => x.id == photo.id)) return;
    final origin = _source.positionFor(photo.id);
    final epoch = _openViewEpoch.value;
    final albumScoped = origin != null;
    if (albumScoped) _openAlbumViews++;
    try {
      await Navigator.push<void>(context,MaterialPageRoute(
        builder: (context) => _guardMediaView(
          epoch,
          PhotoDetail(
            asset: photo,
            album: origin?.album,
            initialIndex: origin?.index ?? 0,
            isFavorite: (asset) => _favoritesAvailable.value &&
                _favorites.contains(asset.id),
            favoriteAvailability: _favoritesAvailable,
            onFavorite: (asset) => _toggleFavorite(asset, epoch),
            onTrashed: _onTrashed,
            onAlbumScopeChanged: () {
              if (mounted && epoch == _openViewEpoch.value) unawaited(_refresh());
            },
            isAlbumScopeCurrent: albumScoped ? () =>
                mounted && !_paused && !_checkingAccess.value &&
                epoch == _openViewEpoch.value : null,
            isMediaRetryCurrent: () =>
                mounted && !_paused && !_checkingAccess.value &&
                epoch == _openViewEpoch.value &&
                (albumScoped || _assets.any((x) => x.id == photo.id)),
          ),
          detail: true,
        ),
      ));
    } finally {
      if (albumScoped) _openAlbumViews--;
    }
  }

  Future<void> _search() async {
    if (_paused || _checkingAccess.value) return;
    final epoch = _searchViewEpoch.value;
    var active = true;
    bool isCurrent() => active && mounted && !_paused && !_checkingAccess.value &&
        epoch == _searchViewEpoch.value;
    try {
      final selected=await showSearch<AssetEntity?>(
        context:context,delegate:_LocalSearch(
          _assets, _source.albumNameFor, _visual,
          (child) => _guardMediaView(epoch, child, scope: _searchViewEpoch),
          isCurrent));
      if(selected!=null && isCurrent()) {
        unawaited(_openPhoto(selected));
      }
    } finally {
      active = false;
    }
  }

  @override Widget build(BuildContext context) {
    final displayed=_favoritesOnly ?
      _assets.where((x)=>_favorites.contains(x.id)).toList() : _assets;
    final emptyFavorites = _favoritesOnly && _assets.isNotEmpty;
    return Scaffold(body:Stack(fit:StackFit.expand,children:[
      if(_busy)const Center(child:CircularProgressIndicator())
      else if(_error!=null) Center(child:Padding(
        padding:const EdgeInsets.all(30),child:Column(
          mainAxisSize:MainAxisSize.min,children:[
            Text(GalleryLocale.t(_error!),textAlign:TextAlign.center),
            const SizedBox(height:14),
            FilledButton(onPressed:_error == 'denied' ? _openSettings : _retryRefresh,
              child:Text(GalleryLocale.t(_error == 'denied' ? 'settings' : 'retry'))),
          ])))
      else if(displayed.isEmpty) Center(child:Padding(
        padding:const EdgeInsets.all(36),child:Column(
          mainAxisSize:MainAxisSize.min,children:[
            const Icon(Icons.photo_library_outlined,size:52,color:Colors.white38),
            const SizedBox(height:18),
            Text(emptyFavorites ? GalleryLocale.t('noFavorites') :
              _selected.isEmpty ? GalleryLocale.t('empty') : GalleryLocale.t('noPhotos'),
              textAlign:TextAlign.center),
            const SizedBox(height:22),
            FilledButton(onPressed:emptyFavorites ? () => setState(() => _favoritesOnly=false) : _openSettings,
              child:Text(GalleryLocale.t(emptyFavorites ? 'showAllPhotos' : 'choose'))),
          ])))
      else DriftCanvas<AssetEntity>(
        key:ValueKey(_favoritesOnly),
        items:displayed,
        cameraKey:_favoritesOnly ? 'gallerydrift.camera.favorites' :
          'gallerydrift.camera.all',
        compactBrand:'G∞',fullBrand:'gallerydrift  ∞',
        hintText:'Gallery Drift  ·  ∞',
        recenterTooltip:'Center',
        onOpen:_openPhoto,
        prefetchItem:(context,asset,zoom) async {
          // A timer scheduled by the canvas can outlive its prior list.
          // Block new requests immediately on pause/revalidation or removal.
          if (!mounted || _paused || _checkingAccess.value ||
              !_assets.any((current) => current.id == asset.id)) return;
          await GalleryThumbnailCache.instance.prefetch(asset);
        },
        tileBuilder:(context,asset,zoom)=>LocalPhoto(
          key:ValueKey(asset.id),asset:asset)),
      Positioned(top:0,left:0,right:0,child:SafeArea(bottom:false,
        child:LayoutBuilder(builder:(context,constraints){
          final w=constraints.maxWidth;
          return SizedBox(height:53,child:Stack(children:[
            Positioned(left:w/3,width:w/3,top:5,
              child:OutlinedButton.icon(onPressed:_search,
                icon:const Icon(Icons.search,size:18),
                label:Text(GalleryLocale.t('search')),
                style:OutlinedButton.styleFrom(
                  backgroundColor:const Color(0xD31B1B22),
                  foregroundColor:Colors.white))),
            Positioned(right:62,top:5,child:IconButton.filledTonal(
              tooltip:GalleryLocale.t(_favoritesAvailable.value
                  ? 'favorites' : 'favoritesUnavailable'),
              onPressed:_favoritesAvailable.value ? () {
                // A stale callback from before a failed refresh cannot
                // re-enable a filter backed by unavailable metadata.
                if (_favoritesAvailable.value) {
                  setState(()=>_favoritesOnly=!_favoritesOnly);
                }
              } : null,
              icon:Icon(!_favoritesAvailable.value ? Icons.warning_amber_rounded :
                _favoritesOnly ? Icons.favorite : Icons.favorite_border))),
            Positioned(right:10,top:5,child:ValueListenableBuilder<bool>(
              valueListenable:_checkingAccess,
              builder:(_,checking,__)=>IconButton.filledTonal(
                tooltip:GalleryLocale.t('settings'),
                onPressed:checking ? null : _openSettings,
                icon:const Icon(Icons.settings)))),
          ]));
        }))),
      if (!_busy && _error == null && !_favoritesAvailable.value)
        Positioned(left: 12, right: 12, bottom: 0,
          child: SafeArea(top: false, child: Material(
            color: const Color(0xFF24232A),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(children: [
                Expanded(child: Text(GalleryLocale.t('favoritesUnavailable'))),
                TextButton(
                  key: const Key('gallerydrift-favorites-read-retry'),
                  onPressed: _retryRefresh,
                  child: Text(GalleryLocale.t('retry')),
                ),
              ]),
            ),
          ))),
    ]));
  }
}

class _LocalSearch extends SearchDelegate<AssetEntity?> {
  _LocalSearch(this.assets, this.albumName, this.indexer, this.guard,
      this.isCurrent);

  final List<AssetEntity> assets;
  final String Function(String) albumName;
  final VisualIndex indexer;
  final Widget Function(Widget) guard;
  final bool Function() isCurrent;

  @override List<Widget> buildActions(BuildContext context) => [
    IconButton(onPressed: () => query='', icon: const Icon(Icons.close)),
  ];

  @override Widget buildLeading(BuildContext context) => IconButton(
    onPressed: () => close(context,null),
    icon: const Icon(Icons.arrow_back));

  @override Widget buildResults(BuildContext context) => buildSuggestions(context);

  @override Widget buildSuggestions(BuildContext context) =>
    guard(AnimatedBuilder(animation: indexer, builder: (context, child) {
      final documents = [
        for (final photo in assets)
          PhotoSearchDocument(id: photo.id,
            filename: photo.title ?? '',
            album: albumName(photo.id),
            labels: indexer.labelsFor(photo)),
      ];
      final hits = PhotoSearch.find(query, documents);
      final lookup = {for (final photo in assets) photo.id: photo};
      return Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Row(children: [
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(GalleryLocale.t('visualSearch'),
                  style: Theme.of(context).textTheme.titleSmall),
                Text(indexer.isRunning
                  ? '${GalleryLocale.t('indexing')}: ${indexer.progress} / ${indexer.total}'
                  : '${GalleryLocale.t('indexed')}: ${assets.where((photo) => indexer.isIndexed(photo)).length} / ${assets.length}',
                  style: const TextStyle(fontSize: 11, color: Colors.white60)),
                if (indexer.loadUnavailable)
                  Text(GalleryLocale.t('visualLoadError'),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.error))
                else if (!indexer.isRunning && indexer.errors > 0)
                  Text(GalleryLocale.t('error'),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.error)),
              ])),
            if (indexer.loadUnavailable) TextButton.icon(
              onPressed: () {
                if (isCurrent()) unawaited(indexer.preload());
              }, icon: const Icon(Icons.refresh),
              label: Text(GalleryLocale.t('retry')))
            else if (indexer.isRunning) TextButton.icon(
              onPressed: () { if (isCurrent()) indexer.cancel(); }, icon: const Icon(Icons.stop),
              label: Text(GalleryLocale.t('stop')))
            else TextButton.icon(
              onPressed: () {
                if (isCurrent()) unawaited(indexer.index(assets));
              },
              icon: const Icon(Icons.auto_awesome_outlined),
              label: Text(GalleryLocale.t('analyzePhotos'))),
            IconButton(tooltip: GalleryLocale.t('clearVisualIndex'),
              onPressed: indexer.isRunning || indexer.loadUnavailable ? null : () {
                if (isCurrent()) unawaited(indexer.clear());
              },
              icon: const Icon(Icons.delete_sweep_outlined)),
          ])),
        if (indexer.isRunning && indexer.total > 0) LinearProgressIndicator(
          value: indexer.progress / indexer.total),
        Padding(padding: const EdgeInsets.fromLTRB(14, 2, 14, 10),
          child: Text(GalleryLocale.t('visualLimit'),
            style: const TextStyle(fontSize: 11, color: Colors.white54))),
        Expanded(child: query.trim().isEmpty ?
          Center(child: Text(GalleryLocale.t('searchHint'),
            textAlign: TextAlign.center)) :
          hits.isEmpty ? Center(child: Text(
            !assets.any(indexer.isIndexed) ? GalleryLocale.t('indexPrompt') :
              GalleryLocale.t('noResult'), textAlign: TextAlign.center)) :
          ListView.builder(itemCount: hits.length,itemBuilder: (context,index) {
            final hit = hits[index];
            final photo = lookup[hit.document.id]!;
            return ListTile(
              leading: SizedBox(width: 52,height: 52,
                child: LocalPhoto(asset: photo)),
              title: Text(photo.title ?? photo.id),
              subtitle: Text([
                if (hit.document.album.isNotEmpty) hit.document.album,
                if (hit.reasons.contains('visual'))
                  GalleryLocale.t('visualMatch'),
              ].join(' · '), maxLines: 2,
                overflow: TextOverflow.ellipsis),
              onTap: () { if (isCurrent()) close(context,photo); },
            );
          })),
      ]);
    }));
}
