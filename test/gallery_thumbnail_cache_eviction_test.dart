import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gallerydrift/services/gallery_thumbnail_cache.dart';
import 'package:photo_manager/photo_manager.dart';

class _Photo extends AssetEntity {
  _Photo(String id) : super(id: id, width: 10, height: 10, typeInt: 1);

  final loads = <Completer<Uint8List?>>[];

  @override
  Future<Uint8List?> thumbnailDataWithSize(
    ThumbnailSize size, {
    ThumbnailFormat format = ThumbnailFormat.jpeg,
    int quality = 100,
    PMProgressHandler? progressHandler,
    PMCancelToken? cancelToken,
    int frame = 0,
  }) {
    final load = Completer<Uint8List?>();
    loads.add(load);
    return load.future;
  }
}

Future<void> _drain() => Future<void>.delayed(Duration.zero);

void main() {
  final cache = GalleryThumbnailCache.instance;
  final fixtures = <_Photo>[];
  _Photo makePhoto(String id) {
    final photo = _Photo(id);
    fixtures.add(photo);
    return photo;
  }
  setUp(cache.clear);
  tearDown(() async {
    cache.clear();
    for (final photo in fixtures) {
      for (final load in photo.loads) {
        if (!load.isCompleted) load.complete(null);
      }
    }
    await _drain();
    fixtures.clear();
  });

  test('eviction rejects active bytes without evicting their replacement',
      () async {
    final photo = makePhoto('trashed-or-restored');
    final unaffected = makePhoto('unaffected');
    final stale = cache.thumbnail(photo);
    final other = cache.thumbnail(unaffected);
    expect(photo.loads, hasLength(1));

    cache.evict(photo.id);
    final fresh = cache.thumbnail(photo);
    expect(photo.loads, hasLength(2));
    expect(await stale, isNull);

    photo.loads[0].complete(Uint8List.fromList([1, 2]));
    await _drain();
    expect(cache.peek(photo.id), isNull);
    expect(identical(cache.thumbnail(photo), fresh), isTrue);
    expect(photo.loads, hasLength(2));

    unaffected.loads.single.complete(Uint8List.fromList([7]));
    expect(await other, [7]);
    photo.loads[1].complete(Uint8List.fromList([3, 4, 5]));
    expect(await fresh, [3, 4, 5]);
    expect(cache.peek(photo.id), [3, 4, 5]);
    expect(cache.peek(unaffected.id), [7]);
    expect(cache.residentBytes, 4);
    expect(cache.residentCount, 2);
    cache.clear();
  });

  test('evicting a queued prefetch prevents the provider read entirely',
      () async {
    final active = List.generate(
        GalleryThumbnailCache.concurrentLoads, (i) => makePhoto('active-$i'));
    final pending = [for (final p in active) cache.thumbnail(p)];
    final queued = makePhoto('queued-trash');
    final forgotten = cache.thumbnail(queued, prefetch: true);
    expect(queued.loads, isEmpty);
    var forgottenCompleted = false;
    unawaited(forgotten.then((_) { forgottenCompleted = true; }));
    cache.evict(queued.id);
    await _drain();
    expect(forgottenCompleted, isTrue);
    expect(await forgotten, isNull);

    for (final p in active) {
      p.loads.single.complete(Uint8List.fromList([1]));
    }
    await Future.wait(pending);
    await _drain();
    expect(queued.loads, isEmpty);
    expect(cache.peek(queued.id), isNull);
    cache.clear();
  });

  test('clear with permission change invalidates active and waiting requests',
      () async {
    final active = List.generate(
        GalleryThumbnailCache.concurrentLoads, (i) => makePhoto('active-$i'));
    final pending = [for (final p in active) cache.thumbnail(p)];
    final queued = makePhoto('queued-revoked');
    final waiting = cache.thumbnail(queued);
    final outcomes = Future.wait(pending);
    var activeCompleted = false;
    unawaited(outcomes.then((_) { activeCompleted = true; }));
    cache.clear();
    expect(await waiting, isNull);
    await _drain();
    expect(activeCompleted, isTrue);
    expect(await outcomes,
        List<Uint8List?>.filled(active.length, null));
    final fresh = cache.thumbnail(active.first);
    // All four physical provider reads are still active despite their
    // already-completed stale client Futures, so this retry must wait.
    expect(active.first.loads, hasLength(1));

    for (final p in active) {
      p.loads.single.complete(Uint8List.fromList([8]));
    }
    await _drain();
    expect(cache.residentCount, 0);
    expect(cache.residentBytes, 0);
    expect(queued.loads, isEmpty);
    expect(active.first.loads, hasLength(2));
    active.first.loads.last.complete(Uint8List.fromList([9]));
    expect(await fresh, [9]);
    expect(cache.peek(active.first.id), [9]);
    cache.clear();
  });
}
