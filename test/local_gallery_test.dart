import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:gallerydrift/services/local_gallery.dart';
import 'package:gallerydrift/localization.dart';

class _FavoritesStore extends InMemorySharedPreferencesStore {
  _FavoritesStore() : super.withData({
    'flutter.${LocalGallery.favoritesKey}': ['old'],
    'flutter.${LocalGallery.selectedKey}': ['old-album'],
  });

  final started = Completer<void>();
  final reply = Completer<bool>();
  final selectionStarted = Completer<void>();
  Completer<bool>? selectionReply;
  bool first = true;
  bool commitOnError = false;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    final pendingSelection = selectionReply;
    if (key == 'flutter.${LocalGallery.selectedKey}' && pendingSelection != null) {
      selectionStarted.complete();
      if (!await pendingSelection.future) return false;
    }
    if (key == 'flutter.${LocalGallery.favoritesKey}' && first) {
      first = false;
      started.complete();
      try {
        if (!await reply.future) return false;
      } catch (_) {
        if (commitOnError) await super.setValue(valueType, key, value);
        rethrow;
      }
    }
    return super.setValue(valueType, key, value);
  }

  Future<Map<String, Object>> durable() => super.getAll();
}

class _UnavailableLocaleStore extends InMemorySharedPreferencesStore {
  _UnavailableLocaleStore() : super.withData({});
  int reads = 0;

  @override
  Future<Map<String, Object>> getAll() async {
    reads++;
    throw StateError('synthetic unavailable preferences');
  }
}

class _LocaleStore extends InMemorySharedPreferencesStore {
  final writes = <String>[];
  final replies = <Completer<bool>>[];
  final bool commitBeforeError;

  _LocaleStore.withUncertainCommit(this.commitBeforeError) : super.withData({
    'flutter.gallerydrift.locale': 'it',
    'flutter.${LocalGallery.selectedKey}': ['album'],
    'flutter.${LocalGallery.favoritesKey}': ['favorite'],
  });

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key != 'flutter.gallerydrift.locale') {
      return super.setValue(valueType, key, value);
    }
    writes.add(value as String);
    final reply = Completer<bool>();
    replies.add(reply);
    try {
      if (!await reply.future) return false;
    } catch (_) {
      if (commitBeforeError) await super.setValue(valueType, key, value);
      rethrow;
    }
    return super.setValue(valueType, key, value);
  }

  Future<Map<String, Object>> durable() => super.getAll();
}

void main() {
  setUp(()=>SharedPreferences.setMockInitialValues({}));
  test('no albums and favorites enabled by default', () async {
    final source=LocalGallery();
    expect(await source.selected(),isEmpty);
    expect(await source.favorites(),isEmpty);
    await source.saveSelected({'albumB','albumA'});
    await source.saveFavorites({'photoB','photoA'});
    expect(await source.selected(),{'albumA','albumB'});
    expect(await source.favorites(),{'photoA','photoB'});
  });
  test('malformed favorite storage fails closed without changing selected albums',
      () async {
    SharedPreferences.setMockInitialValues({
      LocalGallery.selectedKey: ['album'],
      LocalGallery.favoritesKey: 'legacy-not-a-list',
    });
    final source = LocalGallery();
    expect(await source.selected(), {'album'});
    await expectLater(source.favorites(), throwsA(isA<TypeError>()));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.get(LocalGallery.favoritesKey), 'legacy-not-a-list');
    expect(await source.selected(), {'album'});
  });

  for (final commitOnError in [false, true]) {
    test('unacknowledged favorites write uses durable state; commitOnError=$commitOnError',
        () async {
      final store = _FavoritesStore()..commitOnError = commitOnError;
      SharedPreferencesStorePlatform.instance = store;
      addTearDown(() => SharedPreferences.setMockInitialValues({}));
      final source = LocalGallery();
      expect(await source.favorites(), {'old'});

      final write = source.saveFavorites({'attempt'});
      final failed = expectLater(write, throwsStateError);
      await store.started.future;
      bool readFinished = false;
      final read = source.favorites().whenComplete(() { readFinished = true; });
      await Future<void>.delayed(Duration.zero);
      expect(readFinished, isFalse);
      if (commitOnError) {
        store.reply.completeError(StateError('uncertain platform write'));
      } else {
        store.reply.complete(false);
      }
      await failed;

      final actual = commitOnError ? {'attempt'} : {'old'};
      expect(await read, actual);
      expect((await store.durable())['flutter.${LocalGallery.favoritesKey}'],
          actual.toList());
      await source.saveFavorites({...actual, 'retry'});
      expect(await source.favorites(), {...actual, 'retry'});
      expect((await store.durable())['flutter.${LocalGallery.favoritesKey}'],
          unorderedEquals([...actual, 'retry']));
    });
  }
  test('favorite recovery cannot overwrite a pending album selection cache', () async {
    final store = _FavoritesStore();
    SharedPreferencesStorePlatform.instance = store;
    addTearDown(() => SharedPreferences.setMockInitialValues({}));
    final source = LocalGallery();
    expect(await source.selected(), {'old-album'});

    final write = source.saveFavorites({'attempt'});
    final failed = expectLater(write, throwsStateError);
    await store.started.future;
    store.reply.complete(false);
    await failed;

    store.selectionReply = Completer<bool>();
    final selection = source.saveSelected({'new-album'});
    await store.selectionStarted.future;
    bool readFinished = false;
    final read = source.favorites().whenComplete(() { readFinished = true; });
    await Future<void>.delayed(Duration.zero);
    expect(readFinished, isFalse);
    store.selectionReply!.complete(true);
    await selection;
    expect(await read, {'old'});
    expect(await source.selected(), {'new-album'});
    expect((await store.durable())['flutter.${LocalGallery.selectedKey}'],
        ['new-album']);
  });
  test('malformed startup locale falls back without rewriting any data', () async {
    final prior = GalleryLocale.current.value;
    addTearDown(() => GalleryLocale.current.value = prior);
    GalleryLocale.current.value = 'en';
    SharedPreferences.setMockInitialValues({
      'gallerydrift.locale': 17,
      LocalGallery.selectedKey: ['album'],
      LocalGallery.favoritesKey: ['favorite'],
    });
    await GalleryLocale.initialize();
    expect(GalleryLocale.current.value, 'it');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.get('gallerydrift.locale'), 17);
    expect(await LocalGallery().selected(), {'album'});
    expect(await LocalGallery().favorites(), {'favorite'});
    // Only the explicit choice may replace the malformed value.
    await GalleryLocale.select('fr');
    expect(GalleryLocale.current.value, 'fr');
    expect(prefs.getString('gallerydrift.locale'), 'fr');
  });

  test('unavailable preferences do not strand locale startup', () async {
    final prior = GalleryLocale.current.value;
    addTearDown(() {
      GalleryLocale.current.value = prior;
      SharedPreferences.setMockInitialValues({});
    });
    GalleryLocale.current.value = 'en';
    final store = _UnavailableLocaleStore();
    SharedPreferencesStorePlatform.instance = store;
    await GalleryLocale.initialize();
    expect(store.reads, 1);
    expect(GalleryLocale.current.value, 'it');
  });

  test('valid persisted locale is restored', () async {
    final prior = GalleryLocale.current.value;
    addTearDown(() => GalleryLocale.current.value = prior);
    SharedPreferences.setMockInitialValues({'gallerydrift.locale': 'de'});
    await GalleryLocale.initialize();
    expect(GalleryLocale.current.value, 'de');
    expect((await SharedPreferences.getInstance()).getString('gallerydrift.locale'), 'de');
  });

  for (final uncertainWrite in [false, true]) {
    test('locale write needs acknowledgement; uncertain=$uncertainWrite', () async {
      final prior = GalleryLocale.current.value;
      addTearDown(() {
        GalleryLocale.current.value = prior;
        SharedPreferences.setMockInitialValues({});
      });
      final store = _LocaleStore.withUncertainCommit(uncertainWrite);
      SharedPreferencesStorePlatform.instance = store;
      await GalleryLocale.initialize();
      expect(GalleryLocale.current.value, 'it');
      final write = GalleryLocale.select('en');
      final failed = expectLater(write, throwsStateError);
      await Future<void>.delayed(Duration.zero);
      expect(store.writes, ['en']);
      expect(GalleryLocale.current.value, 'it');
      await expectLater(GalleryLocale.select('de'), throwsStateError);
      expect(store.writes, ['en']);
      if (uncertainWrite) {
        store.replies.single.completeError(StateError('uncertain locale write'));
      } else {
        store.replies.single.complete(false);
      }
      await failed;
      expect(GalleryLocale.current.value, 'it');
      final beforeRetry = await store.durable();
      expect(beforeRetry['flutter.gallerydrift.locale'],
          uncertainWrite ? 'en' : 'it');
      expect(beforeRetry['flutter.${LocalGallery.selectedKey}'], ['album']);
      expect(beforeRetry['flutter.${LocalGallery.favoritesKey}'], ['favorite']);

      final retry = GalleryLocale.select('fr');
      await Future<void>.delayed(Duration.zero);
      expect(store.writes, ['en', 'fr']);
      expect(GalleryLocale.current.value, 'it');
      store.replies.last.complete(true);
      await retry;
      expect(GalleryLocale.current.value, 'fr');
      expect((await store.durable())['flutter.gallerydrift.locale'], 'fr');
    });
  }

  test('six locales available; language stored independently', () async {
    expect(GalleryLocale.codes.length,6);
    await GalleryLocale.select('en');
    expect(GalleryLocale.t('settings'),'Settings');
    final prefs=await SharedPreferences.getInstance();
    expect(prefs.getString('gallerydrift.locale'),'en');
  });
}
