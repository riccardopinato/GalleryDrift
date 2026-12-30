import 'dart:async';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import '../localization.dart';
import '../services/local_gallery.dart';
import '../services/media_access_epoch.dart';

Future<bool?> showAlbumSettings(BuildContext context, LocalGallery source,
    Set<String> current) => showModalBottomSheet<bool>(
  context: context, isScrollControlled: true, useSafeArea: true,
  builder: (_) => _AlbumSettings(source: source, selected: current),
);

class _AlbumSettings extends StatefulWidget {
  const _AlbumSettings({required this.source, required this.selected});
  final LocalGallery source;
  final Set<String> selected;
  @override State<_AlbumSettings> createState() => _AlbumSettingsState();
}

class _AlbumSettingsState extends State<_AlbumSettings>
    with WidgetsBindingObserver {
  late final Set<String> _selected = {...widget.selected};
  List<AssetPathEntity> _albums = [];
  final _accessEpoch = MediaAccessEpoch();
  bool _paused = false;
  bool _busy = false;
  bool _saving = false;
  bool _languageError = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_readAccessible());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _paused = true;
      _accessEpoch.begin();
      setState(() { _albums = []; _error = null; _busy = true; });
    } else if (state == AppLifecycleState.resumed && _paused) {
      _paused = false;
      unawaited(_readAccessible());
    }
  }

  Future<void> _readAccessible() async {
    final revision = _accessEpoch.begin();
    setState(() { _albums = []; _error = null; _busy = true; });
    try {
      final state = await widget.source.permission();
      if (!mounted || !_accessEpoch.isCurrent(revision)) return;
      final albums = state.hasAccess ? await widget.source.albums() :
          <AssetPathEntity>[];
      if (!mounted || !_accessEpoch.isCurrent(revision)) return;
      setState(() { _albums = albums; _error = state.hasAccess ? null :
        GalleryLocale.t('denied'); _busy = false; });
    } catch (error) {
      if (!mounted || !_accessEpoch.isCurrent(revision)) return;
      setState(() { _error = error.toString(); _busy = false; });
    }
  }

  Future<void> _request() async {
    if (_saving) return;
    final revision = _accessEpoch.begin();
    setState(() { _albums = []; _error = null; _busy = true; });
    try {
      final state = await widget.source.askPermission();
      if (!mounted || !_accessEpoch.isCurrent(revision)) return;
      if (state.hasAccess) {
        await _readAccessible();
      } else {
        setState(() { _busy = false; _error = GalleryLocale.t('denied'); });
      }
    } catch (error) {
      if (!mounted || !_accessEpoch.isCurrent(revision)) return;
      setState(() { _busy = false; _error = error.toString(); });
    }
  }

  Future<void> _save() async {
    if (!mounted || _busy || _saving || ModalRoute.of(context)?.isCurrent != true) return;
    final selected = Set<String>.of(_selected);
    setState(() { _saving = true; _error = null; });
    try {
      await widget.source.saveSelected(selected);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, true);
      }
    } catch (_) {
      if (mounted) setState(() => _error = GalleryLocale.t('error'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveLanguage(String code) async {
    if (!mounted || _busy || _saving ||
        ModalRoute.of(context)?.isCurrent != true) return;
    setState(() { _saving = true; _languageError = false; });
    try {
      await GalleryLocale.select(code);
    } catch (_) {
      if (mounted) setState(() => _languageError = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final largeText = MediaQuery.textScalerOf(context).scale(16) >= 24;
    final theme = Theme.of(context).textTheme;
    return PopScope(canPop: !_saving, child: SafeArea(child: Padding(
      padding: largeText
          ? const EdgeInsets.fromLTRB(16,12,16,12)
          : const EdgeInsets.fromLTRB(20,16,20,20),
      child: SizedBox(height: MediaQuery.sizeOf(context).height *
          (largeText ? 0.96 : 0.72),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(GalleryLocale.t('settings'),
                    style: largeText ? theme.titleMedium : theme.titleLarge),
                  const SizedBox(height:8),
                  Text(GalleryLocale.t('albums'),
                    style: largeText ? theme.titleSmall : theme.titleMedium),
                  const SizedBox(height:8),
                ],
              )),
              // Separate disclosure sliver: readable at large text sizes and
              // reachable independently from the following permission action.
              SliverToBoxAdapter(child: Text(
                GalleryLocale.t('photoAccessRationale'),
                style: theme.bodyMedium,
              )),
              SliverToBoxAdapter(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const SizedBox(height:12),
                  OutlinedButton.icon(onPressed: _busy || _saving ? null : _request,
                    icon: const Icon(Icons.photo_library_outlined),
                    label: Text(GalleryLocale.t('grant'))),
                  if (_error != null) Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(_error!, style: const TextStyle(color: Colors.orangeAccent))),
                  if (_busy || _saving) const LinearProgressIndicator(),
                ],
              )),
              if (_albums.isEmpty)
                SliverToBoxAdapter(child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Center(child: Text(GalleryLocale.t('none')))))
              else
                SliverList(delegate: SliverChildBuilderDelegate(
                  (context,index) {
                    final album = _albums[index];
                    return CheckboxListTile(
                      value: _selected.contains(album.id),
                      title: Text(album.name, maxLines: 2),
                      onChanged: _saving ? null : (value) {
                        if (_saving) return;
                        setState(() {
                          if (value == true) { _selected.add(album.id); }
                          else { _selected.remove(album.id); }
                        });
                      });
                  }, childCount: _albums.length)),
              SliverToBoxAdapter(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const SizedBox(height:18),
                  Text(GalleryLocale.t('language')),
                  Wrap(spacing:4, children: [
                    for (final code in GalleryLocale.codes) ChoiceChip(
                      label: Text(GalleryLocale.names[code]!),
                      selected: GalleryLocale.current.value == code,
                      onSelected: _busy || _saving ? null : (_) {
                        unawaited(_saveLanguage(code));
                      }),
                  ]),
                  if (_languageError) Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(GalleryLocale.t('error'),
                      key: const Key('gallerydrift-language-save-error'),
                      style: const TextStyle(color: Colors.orangeAccent))),
                  TextButton.icon(icon: const Icon(Icons.privacy_tip_outlined),
                    onPressed: _saving ? null : () => showDialog<void>(context:context,
                      builder:(ctx)=> AlertDialog(
                        title: Text(GalleryLocale.t('privacy')),
                        content: SingleChildScrollView(
                          child: Text(GalleryLocale.t('privacyBody'))),
                        actions: [TextButton(onPressed:()=>Navigator.pop(ctx),
                          child: Text(GalleryLocale.t('close')))])),
                    label: Text(GalleryLocale.t('privacy'))),
                ],
              )),
            ],
          )),
          const SizedBox(height:12),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: _saving ? null : () {
              if (!_saving) Navigator.pop(context,false);
            },
              child: Text(GalleryLocale.t('cancel')))),
            const SizedBox(width:12),
            Expanded(child: FilledButton(onPressed: _busy || _saving ? null : _save,
              child: Text(GalleryLocale.t('apply')))),
          ]),
        ]),
      ),
    )));
  }
}
