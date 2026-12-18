import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gallerydrift/localization.dart';
import 'package:gallerydrift/screens/album_settings.dart';
import 'package:gallerydrift/services/local_gallery.dart';
import 'package:photo_manager/photo_manager.dart';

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

void main() {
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
