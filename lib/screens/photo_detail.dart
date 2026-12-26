import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show kDebugMode;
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
    this.album,
    this.initialIndex = 0,
    this.moveToTrashForTest,
  });

  final AssetEntity asset;
  final AssetPathEntity? album;
  final int initialIndex;
  final bool Function(AssetEntity) isFavorite;
  final Future<void> Function(AssetEntity) onFavorite;
  final Future<void> Function(AssetEntity) onTrashed;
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
  int _activationRevision = 0;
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
        readRange: (start, end) =>
            widget.album!.getAssetListRange(start: start, end: end),
      )..prime(_index, widget.asset);
      _loadCount();
    }
  }

  Future<void> _loadCount() async {
    final album = widget.album;
    if (!mounted || album == null || _countLoading) return;
    setState(() => _countLoading = true);
    try {
      final count = await album.assetCountAsync;
      if (!mounted) return;
      // Never drop the opened image while an album is changing externally.
      setState(() {
        _knownAlbumCount = math.max(0, count);
        _count = math.max(_index + 1, _knownAlbumCount!);
        _countError = false;
        // Pending child placeholders before count admission must not be
        // cached after the true exclusive MediaStore bound becomes known.
        _requests.clear();
      });
    } catch (_) {
      if (mounted) setState(() => _countError = true);
    } finally {
      if (mounted) setState(() => _countLoading = false);
    }
  }

  Future<AssetEntity?> _assetAt(int index) {
    final pager = _pager;
    if (pager == null) return Future<AssetEntity?>.value(widget.asset);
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
    if (widget.album != null && _knownAlbumCount == null) return;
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
      if (!mounted || revision != _activationRevision) return;
      setState(() => _current = asset);
    } catch (_) {
      if (mounted && revision == _activationRevision) {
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

  Future<void> _favorite() async {
    final target = _current;
    if (target == null || _busy) return;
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

  bool get _trashAvailable => Platform.isAndroid ||
      (kDebugMode && widget.moveToTrashForTest != null);

  Future<void> _trash() async {
    if (!mounted || !_trashAvailable || _busy || _current == null) return;
    final target = _current!;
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
      if (yes != true || !mounted) return;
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
    final active = _current;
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
            Text('${_index + 1} / $_count · $title',
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white60, fontSize: 11)),
          ]),
        actions: [
          IconButton(
            tooltip: GalleryLocale.t('favorites'),
            onPressed: _busy || active == null ? null : _favorite,
            icon: Icon(active != null && widget.isFavorite(active)
              ? Icons.favorite : Icons.favorite_border)),
          if (_trashAvailable) IconButton(
            tooltip: GalleryLocale.t('trash'),
            onPressed: _busy || active == null ? null : _trash,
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
                  onPressed: () => _retry(index),
                  child: Text(GalleryLocale.t('retry'))));
              }
              return Center(child: LocalPhoto(
                key: ValueKey(photo.id), asset: photo, contain: true));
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
