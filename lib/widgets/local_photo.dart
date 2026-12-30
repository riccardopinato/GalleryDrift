import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import '../services/gallery_thumbnail_cache.dart';
import '../localization.dart';

/// Image bytes loaded on demand only for mounted tiles, not an eager full scan.
class LocalPhoto extends StatefulWidget {
  const LocalPhoto({
    super.key,
    required this.asset,
    this.contain = false,
    this.canRetry,
  });
  final AssetEntity asset;
  final bool contain;
  final bool Function()? canRetry;

  // Decode caps bound pixel memory, independently of the compressed-byte cache.
  // Tile source thumbnails are requested at 420px; album details use a
  // larger but still bounded image for high-density mobile displays.
  static const int tileDecodeWidth = 420;
  static const int detailDecodeWidth = 1200;

  @visibleForTesting
  static Widget decodedImage(Uint8List bytes, {
    required bool contain,
    ImageErrorWidgetBuilder? errorBuilder,
  }) =>
      Image.memory(
        bytes,
        fit: contain ? BoxFit.contain : BoxFit.cover,
        cacheWidth: contain ? detailDecodeWidth : tileDecodeWidth,
        gaplessPlayback: false,
        filterQuality: FilterQuality.low,
        errorBuilder: errorBuilder,
      );

  @override
  State<LocalPhoto> createState() => _LocalPhotoState();
}

class _LocalPhotoState extends State<LocalPhoto> {
  late Future<Uint8List?> _thumbnail;
  int _loadSerial = 0;
  int? _lastDetailRevision;
  ModalRoute<dynamic>? _route;

  @override
  void initState() {
    super.initState();
    _lastDetailRevision = _knownDetailRevision();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void didUpdateWidget(covariant LocalPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    final scopeChanged = oldWidget.asset.id != widget.asset.id ||
        oldWidget.contain != widget.contain;
    final revision = _knownDetailRevision();
    if (scopeChanged) {
      // A revision is comparable only within one detail asset identity.
      _lastDetailRevision = revision;
      _load();
    } else if (revision != null) {
      // A briefly absent/zero provider timestamp is not an edit and must
      // not erase the last comparable revision. The first known timestamp
      // establishes a baseline; only a later changed one reloads detail.
      final previous = _lastDetailRevision;
      _lastDetailRevision = revision;
      if (previous != null && previous != revision) _load();
    }
  }

  int? _knownDetailRevision() {
    final revision = widget.asset.modifiedDateSecond;
    return widget.contain && revision != null && revision > 0
        ? revision : null;
  }

  void _load() {
    ++_loadSerial;
    _thumbnail = widget.contain
        ? Future<Uint8List?>.sync(() => widget.asset.thumbnailDataWithSize(
            const ThumbnailSize(1500, 1800), quality: 85))
        : GalleryThumbnailCache.instance.thumbnail(widget.asset);
  }

  bool _canRetry(int serial) => mounted && widget.contain &&
      serial == _loadSerial &&
      _route?.isCurrent == true &&
      (widget.canRetry?.call() ?? true);

  void _retry(int serial) {
    // The failed frame may still have a callback after a new image or route
    // has replaced it. Revalidate the live scope and reserve the next load.
    if (!_canRetry(serial)) return;
    setState(_load);
  }

  Widget _placeholder() => const ColoredBox(color: Color(0xFF24232A),
    child: Center(child: Icon(Icons.image_outlined, color: Colors.white24)));

  Widget _failed(int serial) => widget.contain
      ? ColoredBox(
          color: const Color(0xFF24232A),
          child: Center(child: TextButton.icon(
            key: const Key('gallerydrift-detail-image-retry'),
            // Access rechecks can hide this subtree without rebuilding it.
            // Revalidate at dispatch so a newly-current scope can retry.
            onPressed: () => _retry(serial),
            icon: const Icon(Icons.refresh),
            label: Text(GalleryLocale.t('retry')),
          )),
        )
      : _placeholder();

  @override
  Widget build(BuildContext context) {
    final warm = widget.contain ? null :
        GalleryThumbnailCache.instance.peek(widget.asset.id);
    if (warm != null) {
      return LocalPhoto.decodedImage(warm, contain: false,
        errorBuilder: (_, error, stackTrace) => _placeholder(),
      );
    }
    final serial = _loadSerial;
    return FutureBuilder<Uint8List?>(
      future: _thumbnail,
      builder: (context, snapshot) {
        // FutureBuilder retains old data while a recycled row loads another
        // asset. A pending thumbnail must never borrow the previous image.
        if (snapshot.connectionState != ConnectionState.done) {
          return _placeholder();
        }
        final bytes = snapshot.data;
        if (snapshot.hasError || bytes == null || bytes.isEmpty) {
          return _failed(serial);
        }
        return LocalPhoto.decodedImage(
          bytes,
          contain: widget.contain,
          errorBuilder: (_, error, stackTrace) => _failed(serial),
        );
      },
    );
  }
}
