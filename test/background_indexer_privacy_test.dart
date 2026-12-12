import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gallerydrift/localization.dart';
import 'package:gallerydrift/screens/album_settings.dart';
import 'package:gallerydrift/search/background_indexer.dart';
import 'package:gallerydrift/services/preferences_backup.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String,Object>{});
    GalleryLocale.current.value='it';
  });

  test('missing or explicitly false preference is opt-out', () async {
    expect(BackgroundIndexer.optedIn(null,null),isFalse);
    expect(BackgroundIndexer.optedIn(false,true),isFalse);
    expect(BackgroundIndexer.optedIn(true,null),isFalse);
    expect(BackgroundIndexer.optedIn(true,false),isFalse);
    expect(BackgroundIndexer.optedIn(true,true),isTrue);
    expect(await BackgroundIndexer.enabled(),isFalse);
    final prefs=await SharedPreferences.getInstance();
    expect(prefs.containsKey(BackgroundIndexer.enabledKey),isFalse);
  });

  test('an existing explicit opt-in survives restart and can be revoked',
      () async {
    final prefs=await SharedPreferences.getInstance();
    await prefs.setBool(BackgroundIndexer.enabledKey,true);
    await prefs.setBool(BackgroundIndexer.consentKey,true);
    expect(await BackgroundIndexer.enabled(),isTrue);
    await BackgroundIndexer.setEnabled(false);
    expect(await BackgroundIndexer.enabled(),isFalse);
    expect(prefs.getBool(BackgroundIndexer.enabledKey),isFalse);
    expect(prefs.getBool(BackgroundIndexer.consentKey),isFalse);
    // Flutter host test: Android WorkManager scheduling is verified by
    // separate on-device QA, never by this Linux unit test.
  });

  test('legacy true without versioned consent must re-opt-in', () async {
    final prefs=await SharedPreferences.getInstance();
    await prefs.setBool(BackgroundIndexer.enabledKey,true);
    expect(prefs.containsKey(BackgroundIndexer.consentKey),isFalse);
    expect(await BackgroundIndexer.enabled(),isFalse);
  });

  test('explicit opt-in is persisted; default is never inferred', () async {
    expect(await BackgroundIndexer.enabled(),isFalse);
    await BackgroundIndexer.setEnabled(true);
    expect(await BackgroundIndexer.enabled(),isTrue);
    final prefs=await SharedPreferences.getInstance();
    expect(prefs.getBool(BackgroundIndexer.enabledKey),isTrue);
    expect(prefs.getBool(BackgroundIndexer.consentKey),isTrue);
  });

  test('backup cannot silently enable background scan', () async {
    final prefs=await SharedPreferences.getInstance();
    await prefs.setBool(BackgroundIndexer.enabledKey,true);
    final snapshot=await PreferencesArchive.snapshot();
    expect(snapshot.containsKey(BackgroundIndexer.enabledKey),isFalse);
    expect(snapshot.containsKey(BackgroundIndexer.consentKey),isFalse);
    final backup=PreferencesArchive.encode(snapshot);
    expect(PreferencesArchive.decode(backup)
        .containsKey(BackgroundIndexer.enabledKey),isFalse);
    expect(PreferencesArchive.decode(backup)
        .containsKey(BackgroundIndexer.consentKey),isFalse);
    expect(() => PreferencesArchive.encode({
      ...snapshot,BackgroundIndexer.enabledKey:true,
    }),throwsFormatException);
    expect(() => PreferencesArchive.encode({
      ...snapshot,BackgroundIndexer.consentKey:true,
    }),throwsFormatException);
  });

  test('all six locales disclose opt-in, local storage and clear action', () {
    for(final code in GalleryLocale.codes){
      GalleryLocale.current.value=code;
      for(final key in [
        'automaticTags',
        'automaticTagsDetails',
        'automaticTagsConsentTitle',
        'automaticTagsConsentBody',
        'enableAutomaticTags',
        'confirmClearVisualIndex',
        'clearVisualIndex',
      ]){
        final copy=GalleryLocale.t(key);
        expect(copy,isNot(key),reason:'Missing $key in $code');
        expect(copy.length,greaterThan(8),reason:'Truncated $key in $code');
      }
    }
    GalleryLocale.current.value='it';
  });

  testWidgets('background analysis cannot be enabled by dialog dismissal',
      (tester) async {
    bool? consent;
    await tester.pumpWidget(MaterialApp(home:Scaffold(
      body:Builder(builder:(context)=>FilledButton(
        onPressed:() async {
          consent=await confirmAutomaticTagsConsent(context);
        },
        child:const Text('Consent test'),
      )),
    )));
    await tester.tap(find.text('Consent test'));
    await tester.pumpAndSettle();
    expect(find.text(GalleryLocale.t('automaticTagsConsentTitle')),
      findsOneWidget);
    expect(find.text(GalleryLocale.t('automaticTagsConsentBody')),
      findsOneWidget);
    expect(consent,isNull);
    await tester.tap(find.text(GalleryLocale.t('cancel')));
    await tester.pumpAndSettle();
    expect(consent,isFalse);
    expect(await BackgroundIndexer.enabled(),isFalse);
  });

  testWidgets('explicit affirmative dialog requires a deliberate tap',
      (tester) async {
    bool? consent;
    await tester.pumpWidget(MaterialApp(home:Scaffold(
      body:Builder(builder:(context)=>FilledButton(
        onPressed:() async {
          consent=await confirmAutomaticTagsConsent(context);
        },
        child:const Text('Consent test'),
      )),
    )));
    await tester.tap(find.text('Consent test'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(GalleryLocale.t('enableAutomaticTags')));
    await tester.pumpAndSettle();
    expect(consent,isTrue);
    // Confirming the dialog alone never schedules work or persists consent;
    // the settings switch explicitly invokes setEnabled only afterwards.
    expect(await BackgroundIndexer.enabled(),isFalse);
  });
}
