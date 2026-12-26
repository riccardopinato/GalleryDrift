/// Reusable bounded, lazy album pagination independent of photo_manager
/// so boundaries and >800 media items can be tested without device access.
typedef AlbumRangeReader<T> = Future<List<T>> Function(int start, int end);

class AlbumPager<T> {
  AlbumPager({required this.readRange, this.pageSize = 64})
      : assert(pageSize > 0);

  final AlbumRangeReader<T> readRange;
  final int pageSize;

  final Map<int, _AlbumPage<T>> _pages = {};
  final Map<int, T> _seed = {};

  void prime(int index, T item) {
    if (index >= 0) _seed[index] = item;
  }

  _AlbumPage<T> _requestPage(int page, int end, {int? unboundedIndex}) {
    final prior = _pages[page];
    // An unknown count can reuse a narrower successful warmup when that
    // request covers the desired position. A known count must match exactly;
    // a growing/shrinking last page cannot inherit a stale bounded snapshot.
    if (prior != null &&
        (prior.end == end ||
            (unboundedIndex != null && unboundedIndex < prior.end))) {
      return prior;
    }
    final start = page * pageSize;
    final request = _AlbumPage<T>(end, Future<List<T>>.sync(
      () => readRange(start, end)));
    _pages[page] = request;
    return request;
  }

  Future<T?> at(int index, {int? totalCount}) async {
    if (index < 0) return null;
    // An explicitly opened image may outlive a concurrently changed album.
    // Preserve its seed without making an out-of-range platform request.
    if (_seed.containsKey(index)) return _seed[index];
    if (totalCount != null && index >= totalCount) return null;
    final page = index ~/ pageSize;
    final fullEnd = (page + 1) * pageSize;
    final end = totalCount != null && totalCount < fullEnd
        ? totalCount : fullEnd;
    final request = _requestPage(page, end,
        unboundedIndex: totalCount == null ? index : null);
    try {
      final items = await request.future;
      final offset = index % pageSize;
      if (offset < items.length) return items[offset];
      if (identical(_pages[page], request)) _pages.remove(page);
      return null;
    } catch (_) {
      // A stale request must not evict a newer Future for this page.
      if (identical(_pages[page], request)) _pages.remove(page);
      rethrow;
    }
  }

  /// Warm one next album page when the viewer is within two items of a
  /// boundary. This reuses the same cached Future as foreground reads and
  /// never scans beyond [totalCount], requests full-size photos, or writes.
  ///
  /// The caller can ignore a transient warm-up error: [at] evicts the
  /// failed Future so the foreground page may retry normally.
  Future<void> prefetchNext(int index, {required int totalCount}) async {
    if (index < 0 || totalCount <= 0 || index >= totalCount) return;
    if (index % pageSize < pageSize - 2) return;
    final nextStart = ((index ~/ pageSize) + 1) * pageSize;
    if (nextStart >= totalCount) return;
    // Do not request MediaStore entries beyond the selected album count.
    // Share this same bounded Future with the next foreground at() call.
    final boundedEnd = nextStart + pageSize < totalCount
        ? nextStart + pageSize : totalCount;
    final page = nextStart ~/ pageSize;
    final request = _requestPage(page, boundedEnd);
    try {
      await request.future;
    } catch (_) {
      if (identical(_pages[page], request)) _pages.remove(page);
      rethrow;
    }
  }

  /// Keep only neighboring pages. Does not cancel already pending platform
  /// operations; it bounds retained page futures and media entities.
  void retainNear(int index) {
    final active = index ~/ pageSize;
    _pages.removeWhere((page, _) => (page - active).abs() > 2);
    _seed.removeWhere((position, _) =>
        ((position ~/ pageSize) - active).abs() > 2);
  }

  void clear() {
    _pages.clear();
    _seed.clear();
  }
}

class _AlbumPage<T> {
  const _AlbumPage(this.end, this.future);

  final int end;
  final Future<List<T>> future;
}
