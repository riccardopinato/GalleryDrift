import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AlbumPosition {
  const AlbumPosition({required this.album, required this.index});

  final AssetPathEntity album;
  final int index;
}

class LocalGallery {
  static const selectedKey = 'gallerydrift.selectedAlbumIds.v1';
  static const favoritesKey = 'gallerydrift.favoriteAssetIds.v1';
  static const permissionOption = PermissionRequestOption(
    androidPermission: AndroidPermission(type: RequestType.image, mediaLocation: false),
  );

  /// Album position of each canvas image, captured while loading its selected
  /// folder. Duplicate assets belong to the first selected album encountered.
  final Map<String, AlbumPosition> _positions = {};
  int _positionEpoch = 0;

  void invalidatePositions() {
    _positionEpoch++;
    _positions.clear();
  }

  AlbumPosition? positionFor(String assetId) => _positions[assetId];

  String albumNameFor(String assetId) =>
      _positions[assetId]?.album.name ?? '';

  /// Keep currently displayed asset positions coherent after a confirmed
  /// device-trash operation. Indexes later in that same album shift down one.
  void applyTrashed(String assetId) {
    final removed = _positions.remove(assetId);
    if (removed == null) return;
    for (final entry in _positions.entries.toList()) {
      final previous = entry.value;
      if (previous.album.id == removed.album.id &&
          previous.index > removed.index) {
        _positions[entry.key] = AlbumPosition(
          album: previous.album, index: previous.index - 1);
      }
    }
  }

  Future<void>? _selectionWrite;
  bool _selectionReadable = true;

  Future<Set<String>> selected() async {
    final prefs = await SharedPreferences.getInstance();
    // Never use optimistic cache while the in-flight write is pending.
    while (_selectionWrite != null) {
      try {
        await _selectionWrite!;
      } catch (_) {
        // Failed writes are surfaced to the writer; reads need acknowledgement.
      }
    }
    if (!_selectionReadable) {
      throw StateError('Album selection unavailable; retry in settings');
    }
    return (prefs.getStringList(selectedKey) ?? const []).toSet();
  }

  Future<void> saveSelected(Set<String> ids) {
    if (_selectionWrite != null) {
      return Future<void>.error(StateError('Album selection already being saved'));
    }
    final values = ids.toList()..sort();
    late final Future<void> write;
    write = _persistSelected(values).whenComplete(() {
      if (identical(_selectionWrite, write)) _selectionWrite = null;
    });
    _selectionWrite = write;
    return write;
  }

  Future<void> _persistSelected(List<String> values) async {
    // SharedPreferences updates its cache optimistically before platform result.
    // On any uncertain write, refuse cached reads until explicit successful Apply.
    _selectionReadable = false;
    // A favorite recovery reloads the shared preference cache. Do not start
    // an optimistic selection write until that reload has completed.
    final reload = _favoritesReload;
    if (reload != null) await reload;
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setStringList(selectedKey, values)) {
      throw StateError('Album selection was not saved');
    }
    _selectionReadable = true;
  }

  Future<void>? _favoritesWrite;
  Future<void>? _favoritesReload;
  bool _favoritesNeedsReload = false;

  Future<Set<String>> favorites() async {
    final prefs = await SharedPreferences.getInstance();
    while (true) {
      if (_favoritesWrite != null) {
        try {
          await _favoritesWrite!;
        } catch (_) {
          // The writer reports failure. Read actual persistence, not its cache.
        }
      } else if (_favoritesNeedsReload) {
        // reload() refreshes the whole legacy SharedPreferences cache, so
        // never run it during a pending optimistic album selection write.
        final selectionWrite = _selectionWrite;
        if (selectionWrite != null) {
          try {
            await selectionWrite;
          } catch (_) {
            // selected() separately remains fail-closed after this failure.
          }
        } else {
          await _reloadFavorites(prefs);
        }
      } else {
        return (prefs.getStringList(favoritesKey) ?? const []).toSet();
      }
    }
  }

  Future<void> _reloadFavorites(SharedPreferences prefs) {
    final active = _favoritesReload;
    if (active != null) return active;
    late final Future<void> reload;
    reload = prefs.reload().then<void>((_) {
      _favoritesNeedsReload = false;
    }).whenComplete(() {
      if (identical(_favoritesReload, reload)) _favoritesReload = null;
    });
    _favoritesReload = reload;
    return reload;
  }

  Future<void> saveFavorites(Set<String> ids) {
    if (_favoritesWrite != null) {
      return Future<void>.error(StateError('Favorites already being saved'));
    }
    final values = ids.toList()..sort();
    late final Future<void> write;
    write = _persistFavorites(values).whenComplete(() {
      if (identical(_favoritesWrite, write)) _favoritesWrite = null;
    });
    _favoritesWrite = write;
    return write;
  }

  Future<void> _persistFavorites(List<String> values) async {
    final reload = _favoritesReload;
    if (reload != null) await reload;
    // SharedPreferences can change its cache before the native result arrives.
    // After an unacknowledged write, reload durable data on the next read.
    _favoritesNeedsReload = true;
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setStringList(favoritesKey, values)) {
      throw StateError('Favorites were not saved');
    }
    _favoritesNeedsReload = false;
  }

  Future<PermissionState> permission() =>
      PhotoManager.getPermissionState(requestOption: permissionOption);

  Future<PermissionState> askPermission() =>
      PhotoManager.requestPermissionExtend(requestOption: permissionOption);

  Future<List<AssetPathEntity>> albums() =>
      PhotoManager.getAssetPathList(hasAll: false, type: RequestType.image);

  /// Canvas bootstrap: bounded at 800 images per album to avoid freezing
  /// on very large galleries. The album detail viewer independently pages
  /// through the FULL folder using MediaStore range queries.
  Future<List<AssetEntity>> selectedPhotos(Set<String> selectedIds) async {
    invalidatePositions();
    final revision = _positionEpoch;
    final positions = <String, AlbumPosition>{};
    if (selectedIds.isEmpty) return [];
    final paths = await albums();
    // Do not issue page reads for an invalidated permission/selection scope.
    if (revision != _positionEpoch) return [];
    final result = <AssetEntity>[];
    final seen = <String>{};
    for (final path in paths) {
      if (!selectedIds.contains(path.id)) continue;
      for (var page = 0; page < 8; page++) {
        final chunk = await path.getAssetListPaged(page: page, size: 100);
        // A refresh or permission change can invalidate this in-flight page.
        // Stop before reading another page or rebuilding private positions.
        if (revision != _positionEpoch) return [];
        for (var i = 0; i < chunk.length; i++) {
          final item = chunk[i];
          if (seen.add(item.id)) {
            result.add(item);
            positions[item.id] = AlbumPosition(
              album: path, index: page * 100 + i);
          }
        }
        if (chunk.length < 100) break;
      }
    }
    if (revision != _positionEpoch) return [];
    _positions.addAll(positions);
    return result;
  }
}
