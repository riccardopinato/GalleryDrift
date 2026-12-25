import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gallerydrift/localization.dart';
import 'package:gallerydrift/screens/album_settings.dart';
import 'package:gallerydrift/services/local_gallery.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class FixtureGallery extends LocalGallery {
  PermissionState access = PermissionState.authorized;
  List<AssetPathEntity> visible = [
    AssetPathEntity(id: 'old', name: 'Previously authorized album'),
  ];

  @override
  Future<PermissionState> permission() async => access;

  @override
  Future<List<AssetPathEntity>> albums() async => visible;
}

class _SelectionStore extends InMemorySharedPreferencesStore {
  _SelectionStore() : super.withData({
    'flutter.${LocalGallery.selectedKey}': ['old'],
    'flutter.${LocalGallery.favoritesKey}': ['photo1'],
  });
  final writes = <List<String>>[];
  final replies = <Completer<bool>>[];

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key != 'flutter.${LocalGallery.selectedKey}') {
      return super.setValue(valueType, key, value);
    }
    writes.add(List<String>.of(value as List<String>));
    final reply = Completer<bool>();
    replies.add(reply);
    try {
      if (!await reply.future) return false;
    } catch (_) {
      // Uncertain failure may leave attempted value in the platform store.
      await super.setValue(valueType, key, value);
      rethrow;
    }
    return super.setValue(valueType, key, value);
  }

  Future<Map<String, Object>> durable() => super.getAll();
}

void main() {
  for (final writeThrows in [false, true]) {
    testWidgets('selection write failure stays open, single retry; throws=$writeThrows', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = _SelectionStore();
      SharedPreferencesStorePlatform.instance = store;
      addTearDown(() => SharedPreferences.setMockInitialValues({}));
      final gallery = FixtureGallery();
      final original = await gallery.selected();
      expect(original, {'old'});
      final results = <bool?>[];
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
        builder: (context) => TextButton(onPressed: () async {
          results.add(await showAlbumSettings(context, gallery, original));
        }, child: const Text('Open albums')),
      ))));
      await tester.tap(find.text('Open albums'));
      await tester.pumpAndSettle();
      final checkbox = find.byType(CheckboxListTile);
      final apply = find.widgetWithText(FilledButton, GalleryLocale.t('apply'));
      await tester.tap(checkbox);
      await tester.pump();
      final stale = tester.widget<FilledButton>(apply).onPressed!;
      stale(); stale();
      await tester.pump();
      expect(store.writes, [<String>[]]);
      expect(tester.widget<FilledButton>(apply).onPressed, isNull);
      expect(tester.widget<CheckboxListTile>(checkbox).onChanged, isNull);
      expect(results, isEmpty);
      await expectLater(gallery.saveSelected({'overlap'}), throwsStateError);
      expect(store.writes, [<String>[]]);
      bool readFinished = false;
      final read = gallery.selected().whenComplete(() { readFinished = true; });
      final readAssertion = expectLater(read, throwsStateError);
      await tester.pump();
      expect(readFinished, isFalse);
      if (writeThrows) {
        store.replies.single.completeError(StateError('temporary preference write failure'));
      } else {
        store.replies.single.complete(false);
      }
      await tester.pumpAndSettle();
      await readAssertion;
      expect(results, isEmpty);
      expect(find.text(GalleryLocale.t('error')), findsOneWidget);
      await expectLater(gallery.selected(), throwsStateError);
      // The fixture's backend may retain the attempted write on exception.
      // No app rollback or disk durability is asserted for an uncertain write.
      expect((await store.durable())['flutter.${LocalGallery.selectedKey}'], writeThrows ? <String>[] : ['old']);
      expect((await store.durable())['flutter.${LocalGallery.favoritesKey}'], ['photo1']);
      await tester.tap(apply);
      await tester.pump();
      expect(store.writes, [<String>[], <String>[]]);
      store.replies.last.complete(true);
      await tester.pumpAndSettle();
      expect(results, [true]);
      expect(await gallery.selected(), isEmpty);
      expect((await store.durable())['flutter.${LocalGallery.favoritesKey}'], ['photo1']);
      expect(tester.takeException(), isNull);
    });
  }


  testWidgets('open album sheet removes previous names on downgrade and revoke',
      (tester) async {
    final gallery = FixtureGallery();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAlbumSettings(context, gallery, {}),
              child: const Text('Open albums'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open albums'));
    await tester.pumpAndSettle();
    expect(find.text('Previously authorized album'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    gallery.access = PermissionState.limited;
    gallery.visible = [AssetPathEntity(id: 'new', name: 'Selected album only')];
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Previously authorized album'), findsNothing);
    expect(find.text('Selected album only'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    gallery.access = PermissionState.denied;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Selected album only'), findsNothing);
    expect(find.text(GalleryLocale.t('denied')), findsOneWidget);
  });
}
