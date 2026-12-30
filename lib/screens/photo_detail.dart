import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show kDebugMode, ValueListenable;
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import '../localization.dart';
import '../services/album_pager.dart';
import '../widgets/local_photo.dart';

/// Open a photo from the infinite canvas and swipe within ONLY its album.
/// The album is loaded by stable MediaStore indices, not from the random
/// mosaic order, and only nearby page ranges are retained in memory.
class PhotoDetail extends StatefulWidget {
  const PhotoDetail({
    super.key,
    required this.asset,
    required this.isFavorite,
    required this.onFavorite,
    required this.onTrashed,
    this.favoriteAvailability,
    this.album,
    this.initialIndex = 0,
    this.moveToTrashForTest,
    this.onAlbumScopeChanged,
    this.isAlbumScopeCurrent,
    this.isMediaRetryCurrent,
  });

  final AssetEntity asset;
  final AssetPathEntity? album;
  final int initialIndex;
  final bool Function(AssetEntity) isFavorite;
  final Future<void> Function(AssetEntity) onFavorite;
  final Future<void> Function(AssetEntity) onTrashed;
  final ValueListenable<bool>? favoriteAvailability;
  final VoidCallback? onAlbumScopeChanged;
  final bool Function()? isAlbumScopeCurrent;
  final bool Function()? isMediaRetryCurrent;
  // Synthetic OS-result seam for lifecycle regression tests; never set by the app.
  final Future<List<String>> Function(List<AssetEntity>)? moveToTrashForTest;

  @override
  State<PhotoDetail> createState() => _PhotoDetailState();
}

class _PhotoDetailState extends State<PhotoDetail> {
  late final PageController _controller;
  AlbumPager<AssetEntity>? _pager;
  late int _index;
  late int _count;
  int? _knownAlbumCount;
  AssetEntity? _current;
  bool _busy = false;
  bool _countError = false;
  bool _countLoading = false;
  bool _albumScopeChanged = false;
  int _activationRevision = 0;

  bool get _albumScopeCurrent =>
      mounted && (widget.isAlbumScopeCurrent?.call() ?? true);
  bool get _albumAdmitted => widget.album == null ||
      (_knownAlbumCount != null && !_albumScopeChanged && _albumScopeCurrent);
  final Map<int, Future<AssetEntity?>> _requests = {};

  @override
  void initState() {
    super.initState();
    _index = widget.album == null ? 0 : math.max(0, widget.initialIndex);
    _count = _index + 1;
    _current = widget.asset;
    _controller = PageController(initialPage: _index);
    if (widget.album != null) {
      _pager = AlbumPager<AssetEntity>(
        readRange: (start, end) {
          if (!_albumScopeCurrent) {
            return Future<List<AssetEntity>>.error(
                StateError('Album scope invalidated'));
          }
          return widget.album!.getAssetListRange(start: start, end: end);
        },
      )..prime(_index, widget.asset);
      _loadCount();
    }
  }

  Future<void> _loadCount() async {
    final album = widget.album;
    if (!_albumScopeCurrent || album == null || _countLoading ||
        _albumScopeChanged) return;
    setState(() => _countLoading = true);
    try {
      final count = await album.assetCountAsync;
      if (!_albumScopeCurrent) return;
      // A stale canvas snapshot may point beyond the current album or to
      // a different photo after insertion/reordering. Never extend the
      // viewer's itemCount beyond the current provider count to keep a seed.
      if (_index >= count || count <= 0) {
        _invalidateAlbumScope();
        return;
      }
      final anchor = await album.getAssetListRange(start: _index, end: _index + 1);
      if (!_albumScopeCurrent) return;
      if (anchor.isEmpty) {
        // Count and anchor are asynchronous provider reads. An empty result
        // can be transient; keep the retry affordance and do not admit pages.
        throw StateError('Album anchor unavailable');
      }
      if (anchor.length != 1 || anchor.single.id != widget.asset.id) {
        _invalidateAlbumScope();
        return;
      }
      // A valid anchor alone does not prove that the original count still
      // bounds later pages. Confirm the count after the asynchronous read;
      // disagreement is retryable, not an atomic MediaStore snapshot.
      final confirmedCount = await album.assetCountAsync;
      if (!_albumScopeCurrent) return;
      if (confirmedCount != count) throw StateError('Album count changed');
      setState(() {
        _knownAlbumCount = confirmedCount;
        _count = confirmedCount;
        _countError = false;
        _current = anchor.single;
        _pager?.prime(_index, anchor.single);
        // Pending child placeholders before anchor admission must not be
        // cached after the true exclusive MediaStore bound becomes known.
        _requests.clear();
      });
    } catch (_) {
      if (_albumScopeCurrent) setState(() => _countError = true);
    } finally {
      if (mounted) setState(() => _countLoading = false);
    }
  }

  void _invalidateAlbumScope() {
    setState(() {
      ++_activationRevision;
      _albumScopeChanged = true;
      _countError = false;
      _knownAlbumCount = null;
      _current = null;
      _requests.clear();
      _pager?.clear();
    });
    // The parent owns MediaStore selection/position refresh. Merely returning
    // to the old canvas would reopen the same stale index.
    widget.onAlbumScopeChanged?.call();
  }

  Future<AssetEntity?> _assetAt(int index) {
    final pager = _pager;
    if (pager == null) return Future<AssetEntity?>.value(widget.asset);
    if (!_albumScopeCurrent) return Future<AssetEntity?>.value(null);
    final totalCount = _knownAlbumCount;
    if (totalCount == null) {
      // PageView may eagerly construct neighboring children before count
      // resolves. Keep the tapped photo, not speculative provider reads.
      return _requests.putIfAbsent(index, () => Future<AssetEntity?>.value(
          index == math.max(0, widget.initialIndex) ? widget.asset : null));
    }
    return _requests.putIfAbsent(
        index, () => pager.at(index, totalCount: totalCount));
  }

  Future<void> _activate(int index, {bool retry = false}) async {
    if (!_albumAdmitted) return;
    if (index == _index && !retry) return;
    final revision = ++_activationRevision;
    setState(() {
      if (retry) _requests.remove(index);
      _index = index;
      _current = null;
    });
    _pager?.retainNear(index);
    // Gallery-only metadata warmup; PageView remains responsive if MediaStore
    // is slow or fails. AlbumPager evicts failures for foreground retry.
    final pager = _pager;
    final totalCount = _knownAlbumCount;
    if (pager != null && totalCount != null) {
      unawaited(pager.prefetchNext(index, totalCount: totalCount)
          .catchError((Object _) {}));
    }
    _requests.removeWhere((key, _) => (key - index).abs() > 3);
    try {
      final asset = await _assetAt(index);
      if (!_albumScopeCurrent || revision != _activationRevision) return;
      setState(() => _current = asset);
    } catch (_) {
      if (_albumScopeCurrent && revision == _activationRevision) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(GalleryLocale.t('error'))));
      }
    }
  }

  void _retry(int index) {
    if (index == _index) {
      unawaited(_activate(index, retry: true));
    } else {
      setState(() => _requests.remove(index));
    }
  }

  bool get _favoriteAvailable => widget.favoriteAvailability?.value ?? true;

  Future<void> _favorite(AssetEntity target, int revision) async {
    // Bind this deferred action to the photo and activation that rendered it.
    // A retained callback must never toggle whichever page is current now.
    if (!mounted || _busy || !_albumAdmitted || !_favoriteAvailable ||
        revision != _activationRevision || _current?.id != target.id) return;
    setState(() => _busy = true);
    try {
      await widget.onFavorite(target);
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(GalleryLocale.t('error'))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _favoriteAction(AssetEntity? active) {
    final revision = _activationRevision;
    Widget action(bool available) => IconButton(
      tooltip: GalleryLocale.t(available ? 'favorites' : 'favoritesUnavailable'),
      onPressed: !available || _busy || active == null || !_albumAdmitted
          ? null : () => _favorite(active, revision),
      icon: Icon(!available ? Icons.warning_amber_rounded :
        active != null && widget.isFavorite(active)
            ? Icons.favorite : Icons.favorite_border));
    final availability = widget.favoriteAvailability;
    return availability == null ? action(true) : ValueListenableBuilder<bool>(
      valueListenable: availability,
      builder: (_, available, __) => action(available),
    );
  }

  bool get _trashAvailable => Platform.isAndroid ||
      (kDebugMode && widget.moveToTrashForTest != null);

  Future<void> _trash(AssetEntity target, int revision) async {
    // Bind confirmation to the photo and activation that rendered the action.
    if (!mounted || !_trashAvailable || _busy || !_albumAdmitted ||
        revision != _activationRevision || _current?.id != target.id) return;
    // Reserve the action before showing the dialog. A stale button callback
    // must not open another dialog or start a second native request.
    setState(() => _busy = true);
    try {
      final yes = await showDialog<bool>(context: context,
        builder: (ctx) => AlertDialog(
          title: Text(GalleryLocale.t('trash')),
          content: Text(GalleryLocale.t('confirmTrash')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false),
              child: Text(GalleryLocale.t('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true),
              child: Text(GalleryLocale.t('trash'))),
          ],
        ));
      // While the dialog was open, the underlying album may have changed.
      // Do not invoke the native request for a no-longer-current activation.
      if (yes != true || !mounted || !_albumAdmitted ||
          revision != _activationRevision || _current?.id != target.id) return;
      final moveToTrash = kDebugMode ? widget.moveToTrashForTest : null;
      final onTrashed = widget.onTrashed;
      final messenger = ScaffoldMessenger.maybeOf(context);
      final moved = await (moveToTrash != null
          ? moveToTrash([target])
          : PhotoManager.editor.android.moveToTrash([target]));
      if (moved.contains(target.id)) {
        // Permission revalidation may dispose this page while Android is
        // awaiting consent. Reconcile only the explicitly confirmed ID even
        // after disposal; the parent owns cache/favorite/index invalidation.
        try {
          await onTrashed(target);
        } catch (_) {
          if (messenger?.mounted ?? false) {
            messenger!.showSnackBar(SnackBar(
              content: Text(GalleryLocale.t('trashMetadataError'))));
          }
        } finally {
          if (mounted) Navigator.pop(context);
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(GalleryLocale.t('error'))));
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(GalleryLocale.t('error'))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _pager?.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_albumScopeChanged) {
      // The old index is not authoritative. Do not mount PageView, show a
      // false position/count or offer mutations against stale membership.
      return Scaffold(
        appBar: AppBar(title: Text(widget.album?.name ?? GalleryLocale.t('info'))),
        body: Center(child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(GalleryLocale.t('albumChanged'), textAlign: TextAlign.center),
        )),
      );
    }
    final active = _current;
    final activationRevision = _activationRevision;
    final title = active?.title ?? widget.album?.name ??
      GalleryLocale.t('info');
    final albumName = widget.album?.name ?? GalleryLocale.t('info');
    return Scaffold(
      backgroundColor: const Color(0xFF101117),
      appBar: AppBar(
        backgroundColor: const Color(0xFF101117),
        titleSpacing: 0,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min, children: [
            Text(albumName, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            Text(_albumAdmitted ? '${_index + 1} / $_count · $title' : title,
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white60, fontSize: 11)),
          ]),
        actions: [
          _favoriteAction(active),
          if (_trashAvailable) IconButton(
            tooltip: GalleryLocale.t('trash'),
            onPressed: _busy || active == null || !_albumAdmitted
                ? null : () => _trash(active, activationRevision),
            icon: const Icon(Icons.delete_outline)),
        ],
      ),
      body: Column(children: [
        if (_countError) Padding(
          padding: const EdgeInsets.all(8),
          child: Column(children: [
            Text(GalleryLocale.t('albumReadError'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.orangeAccent)),
            TextButton(
              key: const Key('gallerydrift-album-count-retry'),
              onPressed: _countLoading ? null : () {
                if (_countError) unawaited(_loadCount());
              },
              child: Text(GalleryLocale.t('retry')),
            ),
          ])),
        Expanded(child: PageView.builder(
          key: const Key('gallerydrift-album-pageview'),
          controller: _controller,
          physics: widget.album != null && _knownAlbumCount == null
              ? const NeverScrollableScrollPhysics() : null,
          itemCount: _count,
          onPageChanged: _activate,
          itemBuilder: (context, index) => FutureBuilder<AssetEntity?>(
            future: _assetAt(index),
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              final photo = snapshot.data;
              if (snapshot.hasError || photo == null) {
                return Center(child: TextButton(
                  key: const Key('gallerydrift-album-photo-metadata-retry'),
                  onPressed: () => _retry(index),
                  child: Text(GalleryLocale.t('retry'))));
              }
              return Center(child: LocalPhoto(
                key: ValueKey(photo.id), asset: photo, contain: true,
                canRetry: () => !_busy && _index == index &&
                    _current?.id == photo.id &&
                    !_albumScopeChanged && _albumScopeCurrent &&
                    (widget.isMediaRetryCurrent?.call() ?? true),
              ));
            },
          ),
        )),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 20),
          child: Column(children: [
            if (active != null) Text(
              '${GalleryLocale.t('date')}: ${active.createDateTime.toLocal()}'
              '   ·   ${GalleryLocale.t('size')}: ${active.width}×${active.height}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white60, fontSize: 11)),
            if (_count > 1) Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(GalleryLocale.t('albumSwipeHint'),
                style: const TextStyle(color: Colors.white38, fontSize: 10))),
          ]),
        ),
      ]),
    );
  }
}
