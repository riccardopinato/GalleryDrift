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

class _PermissionRequestGallery extends FixtureGallery {
  _PermissionRequestGallery() {
    access = PermissionState.denied;
  }
  int permissionRequests = 0;

  @override
  Future<PermissionState> askPermission() async {
    permissionRequests++;
    access = PermissionState.limited;
    visible = [AssetPathEntity(id: 'selected', name: 'Selected album only')];
    return access;
  }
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

class _LanguageFailureStore extends InMemorySharedPreferencesStore {
  _LanguageFailureStore() : super.withData({'flutter.gallerydrift.locale': 'it'});
  int languageWrites = 0;
  bool fail = true;
  bool throwOnFailure = false;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key == 'flutter.gallerydrift.locale') {
      languageWrites++;
      if (fail) {
        if (throwOnFailure) throw StateError('synthetic language failure');
        return false;
      }
    }
    return super.setValue(valueType, key, value);
  }

  Future<Map<String, Object>> durable() => super.getAll();
}

void main() {
  test('photo access rationale has a distinct localized value in every language', () {
    final prior = GalleryLocale.current.value;
    try {
      final values = <String>{};
      for (final code in GalleryLocale.codes) {
        GalleryLocale.current.value = code;
        final rationale = GalleryLocale.t('photoAccessRationale');
        expect(rationale, isNot('photoAccessRationale'));
        expect(rationale, contains('Android'));
        expect(rationale, isNotEmpty);
        values.add(rationale);
      }
      expect(values.length, GalleryLocale.codes.length);
    } finally {
      GalleryLocale.current.value = prior;
    }
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('rationale precedes explicit permission request; scale=$scale',
        (tester) async {
      final prior = GalleryLocale.current.value;
      GalleryLocale.current.value = scale == 2 ? 'de' : 'it';
      tester.view.physicalSize = const Size(720, 1280);
      tester.view.devicePixelRatio = 2;
      addTearDown(() {
        GalleryLocale.current.value = prior;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final gallery = _PermissionRequestGallery();
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showAlbumSettings(context, gallery, {}),
            child: const Text('Open albums'),
          ),
        )),
      ));
      await tester.tap(find.text('Open albums'));
      await tester.pumpAndSettle();
      final rationale = find.text(GalleryLocale.t('photoAccessRationale'));
      final grant = find.text(GalleryLocale.t('grant'));
      final scrollable = find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(Scrollable),
      );
      final cancel = find.text(GalleryLocale.t('cancel')).hitTestable();
      final apply = find.text(GalleryLocale.t('apply')).hitTestable();
      expect(scrollable, findsOneWidget);
      expect(rationale, findsOneWidget);
      // A later lazy sliver need not have mounted on this first frame.
      if (grant.evaluate().isNotEmpty) {
        expect(grant, findsOneWidget);
        expect(tester.getBottomLeft(rationale).dy,
            lessThan(tester.getTopLeft(grant).dy));
      }
      expect(cancel, findsOneWidget);
      expect(apply, findsOneWidget);
      expect(gallery.permissionRequests, 0);
      expect(tester.takeException(), isNull);
      // The large-text sheet may initially clip its long header. Verify the
      // complete disclosure can be reached in the existing scrollable before
      // moving down to the grant action, without requesting permission.
      // Use this scroll position explicitly: a cached header widget can be
      // found by scrollUntilVisible even while only part of it is visible.
      final viewport = find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(Viewport),
      );
      expect(viewport, findsOneWidget);
      final position = tester.state<ScrollableState>(scrollable).position;
      await position.ensureVisible(tester.renderObject(rationale),
          alignment: 0.0,
          alignmentPolicy: ScrollPositionAlignmentPolicy.explicit);
      await tester.pumpAndSettle();
      final rationaleRect = tester.getRect(rationale);
      final viewportRect = tester.getRect(viewport);
      expect(viewportRect.height, closeTo(position.viewportDimension, 1));
      expect(rationaleRect.height, lessThanOrEqualTo(viewportRect.height),
          reason: 'Entire disclosure must fit without reducing text scale.');
      expect(rationaleRect.top, greaterThanOrEqualTo(viewportRect.top - 1));
      expect(rationaleRect.bottom, lessThanOrEqualTo(viewportRect.bottom + 1));
      expect(rationale.hitTestable(), findsOneWidget);
      final disclosureOffset = position.pixels;
      final grantMounted = grant.evaluate().isNotEmpty;
      if (grantMounted) {
        expect(grant, findsOneWidget);
        expect(tester.getBottomLeft(rationale).dy,
            lessThan(tester.getTopLeft(grant).dy));
      }
      expect(cancel, findsOneWidget);
      expect(apply, findsOneWidget);
      expect(gallery.permissionRequests, 0);
      expect(tester.takeException(), isNull);
      // If the grant sliver is still outside the lazy viewport, reach it by
      // moving down, never by assuming its RenderBox was already attached.
      await tester.scrollUntilVisible(grant, 90, scrollable: scrollable);
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThanOrEqualTo(disclosureOffset - 1));
      if (!grantMounted) {
        expect(position.pixels, greaterThan(disclosureOffset),
            reason: 'A previously unmounted grant follows the disclosure.');
      }
      expect(grant.hitTestable(), findsOneWidget);
      expect(cancel, findsOneWidget);
      expect(apply, findsOneWidget);
      expect(gallery.permissionRequests, 0);
      await tester.tap(grant.hitTestable());
      await tester.pumpAndSettle();
      expect(gallery.permissionRequests, 1);
      final album = find.text('Selected album only');
      await tester.scrollUntilVisible(album, 90, scrollable: scrollable);
      await tester.pumpAndSettle();
      expect(album.hitTestable(), findsOneWidget);
      expect(cancel, findsOneWidget);
      expect(apply, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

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


  for (final writeThrows in [false, true]) {
    testWidgets('language save failure is visible and retryable; throws=$writeThrows',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = _LanguageFailureStore()..throwOnFailure = writeThrows;
      SharedPreferencesStorePlatform.instance = store;
      final prior = GalleryLocale.current.value;
      addTearDown(() {
        GalleryLocale.current.value = prior;
        SharedPreferences.setMockInitialValues({});
      });
      await GalleryLocale.initialize();
      final gallery = FixtureGallery();
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showAlbumSettings(context, gallery, {}),
          child: const Text('Open albums')),
      ))));
      await tester.tap(find.text('Open albums'));
      await tester.pumpAndSettle();
      final english = find.widgetWithText(ChoiceChip, 'English');
      final italian = find.widgetWithText(ChoiceChip, 'Italiano');
      final scrollable = find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(english, 90, scrollable: scrollable);
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(italian).selected, isTrue);
      final stale = tester.widget<ChoiceChip>(english).onSelected!;
      stale(true);
      stale(true);
      await tester.pumpAndSettle();
      expect(store.languageWrites, 1);
      expect(GalleryLocale.current.value, 'it');
      expect(tester.widget<ChoiceChip>(italian).selected, isTrue);
      expect(tester.widget<ChoiceChip>(english).selected, isFalse);
      final error = find.byKey(const Key('gallerydrift-language-save-error'));
      expect(error, findsOneWidget);
      expect((await store.durable())['flutter.gallerydrift.locale'], 'it');
      expect(tester.takeException(), isNull);
      store.fail = false;
      await tester.ensureVisible(english);
      await tester.pumpAndSettle();
      await tester.tap(english.hitTestable());
      await tester.pumpAndSettle();
      expect(store.languageWrites, 2);
      expect(GalleryLocale.current.value, 'en');
      expect(tester.widget<ChoiceChip>(english).selected, isTrue);
      expect(error, findsNothing);
      expect((await store.durable())['flutter.gallerydrift.locale'], 'en');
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
