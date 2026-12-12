import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import '../localization.dart';
import '../services/local_gallery.dart';
import 'preferences_backup_sheet.dart';
import 'system_trash_screen.dart';
import '../search/background_indexer.dart';

/// A fresh installation remains opt-out. The only persisted opt-in entry
/// point is a user-confirmed settings action; dismissal/denial returns false.
Future<bool> confirmAutomaticTagsConsent(BuildContext context) async {
  final answer=await showDialog<bool>(
    context:context,
    builder:(dialogContext)=>AlertDialog(
      title:Text(GalleryLocale.t('automaticTagsConsentTitle')),
      content:SingleChildScrollView(
        child:Text(GalleryLocale.t('automaticTagsConsentBody'))),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(dialogContext,false),
          child:Text(GalleryLocale.t('cancel'))),
        FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),
          child:Text(GalleryLocale.t('enableAutomaticTags'))),
      ],
    ),
  );
  return answer==true;
}

Future<bool?> showAlbumSettings(BuildContext context, LocalGallery source,
    Set<String> current) => showModalBottomSheet<bool>(
  context: context, isScrollControlled: true, useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _AlbumSettings(source: source, selected: current),
);

class _AlbumSettings extends StatefulWidget {
  const _AlbumSettings({required this.source, required this.selected});
  final LocalGallery source;
  final Set<String> selected;
  @override State<_AlbumSettings> createState() => _AlbumSettingsState();
}

class _AlbumSettingsState extends State<_AlbumSettings> {
  late final Set<String> _selected = {...widget.selected};
  List<AssetPathEntity> _albums = [];
  bool _busy = false;
  bool _limited = false;
  bool _autoTags=false;
  bool _changingTags=false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _readAccessible();
  }

  Future<void> _readAccessible() async {
    setState(() => _busy = true);
    try {
      final auto=await BackgroundIndexer.enabled();
      final state = await widget.source.permission();
      final albums = state.hasAccess ? await widget.source.albums() :
          <AssetPathEntity>[];
      if (!mounted) return;
      setState(() { _albums = albums; _autoTags=auto; _limited = state.isLimited; _error = state.hasAccess ? null :
        GalleryLocale.t('denied'); _busy = false; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _error = error.toString(); _busy = false; });
    }
  }

  Future<void> _request() async {
    setState(() => _busy = true);
    try {
      final state = await widget.source.askPermission();
      if (!mounted) return;
      if (state.hasAccess) {
        await _readAccessible();
      } else {
        setState(() { _busy = false; _error = GalleryLocale.t('denied'); });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() { _busy = false; _error = error.toString(); });
    }
  }

  Future<void> _save() async {
    await widget.source.saveSelected(_selected);
    if (mounted) Navigator.pop(context,true);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(child: Padding(
      padding: const EdgeInsets.fromLTRB(20,16,20,20),
      child: SizedBox(height: MediaQuery.sizeOf(context).height * 0.88,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(GalleryLocale.t('settings'),
            style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height:12),
          Text(GalleryLocale.t('albums'),
            style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height:12),
          OutlinedButton.icon(onPressed: _busy ? null : _request,
            icon: const Icon(Icons.photo_library_outlined),
            label: Text(GalleryLocale.t('grant'))),
          if (_limited) TextButton.icon(
            onPressed: _busy ? null : () async {
              await PhotoManager.presentLimited(type: RequestType.common);
              if (mounted) await _readAccessible();
            },
            icon: const Icon(Icons.collections_outlined),
            label: Text(GalleryLocale.t('limitedAccess'))),
          if (_error != null) TextButton.icon(
            onPressed: () async => PhotoManager.openSetting(),
            icon: const Icon(Icons.settings_outlined),
            label: Text(GalleryLocale.t('openSystemSettings'))),
          if (_error != null) Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(_error!, style: const TextStyle(color: Colors.orangeAccent))),
          if (_busy) const LinearProgressIndicator(),
          if (!_busy && _albums.isNotEmpty) Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Text('${_albums.length} · ${_selected.length}',
              style: const TextStyle(fontSize: 12, color: Colors.white70))),
          Expanded(child: _albums.isEmpty ?
            Center(child: Text(GalleryLocale.t('none'))) :
            ListView.builder(
              itemCount: _albums.length,
              itemBuilder: (context,index) {
                final album = _albums[index];
                return CheckboxListTile(
                  value: _selected.contains(album.id),
                  title: Text(album.name, maxLines: 2),
                  onChanged: (value) => setState(() {
                    if (value == true) { _selected.add(album.id); }
                    else { _selected.remove(album.id); }
                  }),
                );
              })),
          const SizedBox(height:12),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context,false),
              child: Text(GalleryLocale.t('cancel')))),
            const SizedBox(width:12),
            Expanded(child: FilledButton(onPressed: _busy ? null : _save,
              child: Text(GalleryLocale.t('apply')))),
          ]),
          SizedBox(
            height:MediaQuery.sizeOf(context).height * 0.30,
            child:ListView(
              padding:EdgeInsets.zero,
              children:[
                const SizedBox(height:8),
          Text(GalleryLocale.t('language')),
          Wrap(spacing:4, children: [
            for (final code in GalleryLocale.codes) ChoiceChip(
              label: Text(GalleryLocale.names[code]!),
              selected: GalleryLocale.current.value == code,
              onSelected: (_) async {
                await GalleryLocale.select(code);
                if (mounted) setState((){});
              }),
          ]),
          SwitchListTile(
            dense:true,
            contentPadding:EdgeInsets.zero,
            title:Text(GalleryLocale.t('automaticTags')),
            subtitle:Text(GalleryLocale.t('automaticTagsDetails'),
              style:const TextStyle(fontSize:11)),
            value:_autoTags,
            onChanged:_changingTags ? null : (enabled) async {
              if(enabled){
                if(!await confirmAutomaticTagsConsent(context) || !mounted)return;
              }
              if(!mounted)return;
              setState(()=>_changingTags=true);
              try{
                await BackgroundIndexer.setEnabled(enabled);
                if(mounted)setState(()=>_autoTags=enabled);
              }catch(_){
                if(mounted)ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content:Text(GalleryLocale.t('error'))));
              }finally{
                if(mounted)setState(()=>_changingTags=false);
              }
            }),
          TextButton.icon(
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: () async {
              await Navigator.of(context).push<void>(MaterialPageRoute(
                builder:(_) => const SystemTrashScreen()));
              if(mounted) await _readAccessible();
            },
            label: Text(GalleryLocale.t('trashReview'))),
          TextButton.icon(icon: const Icon(Icons.archive_outlined),
            onPressed: () async {
              final restored=await showPreferencesBackupSheet(context);
              if (mounted && restored==true) Navigator.pop(context,true);
            },
            label: Text(GalleryLocale.t('backupPreferences'))),
          TextButton.icon(icon: const Icon(Icons.privacy_tip_outlined),
            onPressed: () => showDialog<void>(context:context,
              builder:(ctx)=> AlertDialog(
                title: Text(GalleryLocale.t('privacy')),
                content: SingleChildScrollView(
                  child: Text(GalleryLocale.t('privacyBody'))),
                actions: [TextButton(onPressed:()=>Navigator.pop(ctx),
                  child: Text(GalleryLocale.t('close')))])),
            label: Text(GalleryLocale.t('privacy'))),
              ],
            ),
          ),
        ]),
      ),
    ));
  }
}
