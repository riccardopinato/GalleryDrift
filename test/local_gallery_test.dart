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
  test('six locales available; language stored independently', () async {
    expect(GalleryLocale.codes.length,6);
    await GalleryLocale.select('en');
    expect(GalleryLocale.t('settings'),'Settings');
    final prefs=await SharedPreferences.getInstance();
    expect(prefs.getString('gallerydrift.locale'),'en');
  });
}
