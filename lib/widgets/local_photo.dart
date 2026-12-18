import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import '../services/gallery_thumbnail_cache.dart';

/// Image bytes loaded on demand only for mounted tiles, not an eager full scan.
class LocalPhoto extends StatefulWidget {
  const LocalPhoto({super.key, required this.asset, this.contain = false});
  final AssetEntity asset;
  final bool contain;

  // Decode caps bound pixel memory, independently of the compressed-byte cache.
  // Tile source thumbnails are requested at 420px; album details use a
  // larger but still bounded image for high-density mobile displays.
  static const int tileDecodeWidth = 420;
  static const int detailDecodeWidth = 1200;

  @visibleForTesting
  static Widget decodedImage(Uint8List bytes, {required bool contain}) =>
      Image.memory(
        bytes,
        fit: contain ? BoxFit.contain : BoxFit.cover,
        cacheWidth: contain ? detailDecodeWidth : tileDecodeWidth,
        gaplessPlayback: false,
        filterQuality: FilterQuality.low,
      );

  @override
  State<LocalPhoto> createState() => _LocalPhotoState();
}

class _LocalPhotoState extends State<LocalPhoto> {
  late Future<Uint8List?> _thumbnail;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant LocalPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset.id != widget.asset.id ||
        oldWidget.contain != widget.contain) _load();
  }

  void _load() {
    _thumbnail = widget.contain
        ? widget.asset.thumbnailDataWithSize(
            const ThumbnailSize(1500, 1800), quality: 85)
        : GalleryThumbnailCache.instance.thumbnail(widget.asset);
  }

  @override
  Widget build(BuildContext context) {
    final warm = widget.contain ? null :
        GalleryThumbnailCache.instance.peek(widget.asset.id);
    if (warm != null) {
      return LocalPhoto.decodedImage(warm, contain: false);
    }
    return FutureBuilder<Uint8List?>(
    future: _thumbnail,
    builder: (context, snapshot) {
      // FutureBuilder retains old data while a recycled row loads another
      // asset. A pending thumbnail must never borrow the previous image.
      if (snapshot.connectionState != ConnectionState.done ||
          !snapshot.hasData) {
        return const ColoredBox(color: Color(0xFF24232A),
          child: Center(child: Icon(Icons.image_outlined,
            color: Colors.white24)));
      }
      return LocalPhoto.decodedImage(snapshot.data!, contain: widget.contain);
    },
    );
  }
}
