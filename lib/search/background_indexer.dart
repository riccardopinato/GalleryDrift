import 'dart:io';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../services/local_gallery.dart';
import 'visual_index.dart';

/// Android WorkManager launches limited-size jobs even after the app exits.
/// The OS controls their timing. No uploading or remote AI provider.
abstract final class BackgroundIndexer {
  static const task='gallerydrift-label-selected-images';
  static const enabledKey='gallerydrift.autotag.enabled';
  // Legacy true was stored before the explanatory consent dialog existed.
  // Require a new versioned acknowledgement, never import it from backups.
  static const consentKey='gallerydrift.autotag.consent.v1';
  static const jobTag='gallerydrift-autotag';
  static const _periodic='gallerydrift-autotag-periodic';
  static bool _initialized=false;

  /// Missing preference means NO background analysis, including after upgrade.
  /// Only the settings confirmation may persist an explicit true value.
  static bool optedIn(bool? saved, bool? consent) =>
    saved == true && consent == true;

  static Future<void> initialize() async {
    if(!Platform.isAndroid || _initialized)return;
    await Workmanager().initialize(galleryIndexDispatcher);
    final prefs=await SharedPreferences.getInstance();
    await prefs.reload(); // Do not trust a stale preference cache after upgrade.
    if(optedIn(prefs.getBool(enabledKey),prefs.getBool(consentKey))){
      await Workmanager().registerPeriodicTask(_periodic,task,
        frequency:const Duration(hours:6),
        constraints:Constraints(
          requiresBatteryNotLow:true,requiresStorageNotLow:true),
        tag:jobTag);
    }else{
      // Cancel stale jobs created by the former implicit-on default.
      // A running task also checks the saved preference before each batch.
      await Workmanager().cancelByTag(jobTag);
    }
    _initialized=true;
  }

  static Future<bool> enabled() async {
    final p=await SharedPreferences.getInstance();
    // WorkManager runs in a separate isolate; always re-read opt-out from disk.
    await p.reload();
    return optedIn(p.getBool(enabledKey),p.getBool(consentKey));
  }

  static Future<void> setEnabled(bool value) async {
    final p=await SharedPreferences.getInstance();
    if(!value){
      // Persist deny first: even if cancellation fails, queued workers check it.
      await p.setBool(enabledKey,false);
      await p.setBool(consentKey,false);
      if(Platform.isAndroid)await Workmanager().cancelByTag(jobTag);
      return;
    }
    // Called only after the user confirmed the localized opt-in dialog.
    await p.setBool(enabledKey,true);
    await p.setBool(consentKey,true);
    if(!Platform.isAndroid)return;
    try{
      await Workmanager().registerPeriodicTask(_periodic,task,
        frequency:const Duration(hours:6),
        constraints:Constraints(requiresBatteryNotLow:true,
          requiresStorageNotLow:true),tag:jobTag);
      await schedule();
    }catch(_){
      // Never show an enabled preference when scheduling fails.
      await p.setBool(enabledKey,false);
      await p.setBool(consentKey,false);
      await Workmanager().cancelByTag(jobTag);
      rethrow;
    }
  }

  static Future<void> schedule({Duration delay=Duration.zero}) async {
    if(!Platform.isAndroid || !await enabled())return;
    final minute=DateTime.now().millisecondsSinceEpoch~/60000;
    await Workmanager().registerOneOffTask(
      'gallerydrift-autotag-once-$minute',task,
      initialDelay:delay,
      constraints:Constraints(requiresBatteryNotLow:true,
        requiresStorageNotLow:true),
      existingWorkPolicy:ExistingWorkPolicy.keep,
      tag:jobTag,
    );
  }
}

@pragma('vm:entry-point')
void galleryIndexDispatcher() {
  Workmanager().executeTask((task,input) async {
    if(task!=BackgroundIndexer.task)return true;
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();
    if(!Platform.isAndroid || !await BackgroundIndexer.enabled())return true;
    final source=LocalGallery();
    final selected=await source.selected();
    if(selected.isEmpty)return true;
    final permission=await source.permission();
    if(!permission.hasAccess)return true;
    final photos=await source.selectedPhotos(selected);
    final index=VisualIndex();
    try{
      final pending=await index.index(photos,maxItems:VisualIndex.batchSize);
      // Do not continuously retry failures. Only missing/changed items create
      // follow-up jobs, each with a bounded amount of local ML processing.
      if(pending && await BackgroundIndexer.enabled()){
        await Workmanager().registerOneOffTask(
          'gallerydrift-autotag-continue-'
          '${DateTime.now().microsecondsSinceEpoch}',
          BackgroundIndexer.task,
          initialDelay:const Duration(seconds:45),
          constraints:Constraints(requiresBatteryNotLow:true,
            requiresStorageNotLow:true),
          tag:BackgroundIndexer.jobTag,
        );
      }
      return true;
    }catch(_){
      // Let WorkManager retry through its normal backoff policy.
      return false;
    }finally{
      index.dispose();
    }
  });
}
