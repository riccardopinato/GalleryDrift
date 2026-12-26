import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gallerydrift/services/local_gallery.dart';
import 'package:photo_manager/photo_manager.dart';

AssetEntity _photo(String id) =>
    AssetEntity(id: id, title: id, width: 10, height: 10, typeInt: 1);

class _Album extends AssetPathEntity {
  _Album(String id, this.read)
    : super(id: id, name: id, type: RequestType.image);

  final Future<List<AssetEntity>> Function(int page, int size) read;
  final pages = <int>[];

  @override
  Future<List<AssetEntity>> getAssetListPaged({
    required int page,
    required int size,
    RequestType? type,
  }) {
    pages.add(page);
    return read(page, size);
  }
}

class _Gallery extends LocalGallery {
  _Gallery(this.readAlbums);
  Future<List<AssetPathEntity>> Function() readAlbums;

  @override
  Future<List<AssetPathEntity>> albums() => readAlbums();
}

void main() {
  test('invalidated album discovery starts no stale page reads', () async {
    final discovery = Completer<List<AssetPathEntity>>();
    final album = _Album('old', (_, __) async => [_photo('stale')]);
    final source = _Gallery(() => discovery.future);
    final stale = source.selectedPhotos({'old'});
    source.invalidatePositions();
    discovery.complete([album]);
    expect(await stale, isEmpty);
    expect(album.pages, isEmpty);
    expect(source.positionFor('stale'), isNull);
  });

  test(
    'stale full page stops before follow-up and preserves fresh positions',
    () async {
      final started = Completer<void>();
      final firstPage = Completer<List<AssetEntity>>();
      final oldAlbum = _Album('old', (page, _) {
        if (page == 0) {
          started.complete();
          return firstPage.future;
        }
        return Future.value(<AssetEntity>[]);
      });
      final freshPhoto = _photo('fresh');
      final newAlbum = _Album('new', (_, __) async => [freshPhoto]);
      final source = _Gallery(() async => [oldAlbum]);

      final stale = source.selectedPhotos({'old'});
      await started.future;
      source.readAlbums = () async => [newAlbum];
      expect(await source.selectedPhotos({'new'}), [freshPhoto]);
      firstPage.complete(List.generate(100, (i) => _photo('stale-$i')));

      expect(await stale, isEmpty);
      expect(oldAlbum.pages, [0]);
      expect(newAlbum.pages, [0]);
      expect(source.positionFor('fresh')?.album.id, 'new');
      expect(source.positionFor('fresh')?.index, 0);
      expect(source.positionFor('stale-0'), isNull);
    },
  );

  test(
    'current full page still loads the next page with exact album indexes',
    () async {
      final album = _Album('current', (page, size) async {
        expect(size, 100);
        return page == 0
            ? List.generate(100, (i) => _photo('item-$i'))
            : [_photo('final')];
      });
      final source = _Gallery(() async => [album]);

      final result = await source.selectedPhotos({'current'});

      expect(result.length, 101);
      expect(album.pages, [0, 1]);
      expect(source.positionFor('item-99')?.index, 99);
      expect(source.positionFor('final')?.index, 100);
    },
  );
}
