import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// English fallback, six manually selectable interface languages.
abstract final class GalleryLocale {
  static const codes = ['it','en','fr','es','de','pt'];
  static const names = {'it':'Italiano','en':'English','fr':'Français',
    'es':'Español','de':'Deutsch','pt':'Português'};
  static final current = ValueNotifier<String>('it');

  static bool _selecting = false;

  static Future<void> initialize() async {
    // Locale is optional presentation metadata, not a startup prerequisite.
    // Preserve malformed or unavailable storage; only an explicit selection
    // may replace the stored locale. Gallery admission remains independent.
    var code = 'it';
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.get('gallerydrift.locale');
      if (stored is String && codes.contains(stored)) code = stored;
    } catch (_) {
      // The app can render in its default language even when preferences fail.
    }
    current.value = code;
  }

  static Future<void> select(String code) async {
    if (!codes.contains(code)) return;
    if (_selecting) throw StateError('Language selection already being saved');
    _selecting = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      // A failed native write may still change the optimistic preference
      // cache. Keep the current UI language until persistence is acknowledged.
      // Do not reload or roll back the entire shared preference store.
      if (!await prefs.setString('gallerydrift.locale', code)) {
        throw StateError('Language selection was not saved');
      }
      current.value = code;
    } finally {
      _selecting = false;
    }
  }

  static String t(String key) => (_texts[current.value] ?? _texts['en']!)[key] ??
    _texts['en']![key] ?? key;

  static const _texts = <String, Map<String,String>>{
    'it': {'galleryLoadError':'Impossibile caricare la galleria. Riprova.',
      'favoritesUnavailable':'Preferiti temporaneamente non disponibili. Le foto restano accessibili.',
      'noFavorites':'Nessun preferito nelle foto disponibili.','showAllPhotos':'Mostra tutte le foto',
      'mediaAccessChanged':'L’accesso alle foto è cambiato. Torna alla galleria.',
      'albumChanged':'La cartella è cambiata. Torna alla galleria e riapri la foto.',
      'search':'Cerca','favorites':'Preferiti','settings':'Impostazioni',
      'photoAccessRationale':'Mostra sul dispositivo le foto delle cartelle scelte. Se Android lo consente, autorizza solo alcune foto.',
      'albums':'Cartelle visibili','grant':'Autorizza accesso alle foto',
      'none':'Nessuna cartella selezionata','choose':'Scegli le cartelle',
      'language':'Lingua','privacy':'Privacy e Google Play',
      'privacyBody':'L’app mostra solo le foto consentite da Android nelle cartelle scelte. Backup e trasferimenti dipendono anche dalle impostazioni di Android. Preferiti, lingua e posizione del canvas sono salvati localmente. Le immagini e le etichette sono elaborate sul dispositivo, senza upload delle foto. Per l’analisi visiva, l’app può creare una copia temporanea a bassa risoluzione nella cache e tenta di rimuoverla dopo ogni elaborazione. Interruzioni o errori di archiviazione possono lasciarla nella cache. L’SDK ML Kit può raccogliere dati tecnici e diagnostici secondo le sue condizioni. Nessun account, annuncio o pagamento è attivo. Le dichiarazioni Google Play saranno verificate prima della pubblicazione.',
      'apply':'Applica','cancel':'Annulla','close':'Chiudi',
      'empty':'Seleziona almeno una cartella dalle impostazioni per esplorare la tua galleria.',
      'denied':'Accesso alle foto negato. Puoi abilitarlo dalle impostazioni di sistema.',
      'retry':'Riprova','noPhotos':'Nessuna foto disponibile nelle cartelle selezionate.',
      'info':'Informazioni','date':'Data','size':'Dimensioni',
      'trash':'Sposta nel cestino','confirmTrash':'Spostare questa foto nel cestino del dispositivo? Il sistema potrebbe richiedere conferma.',
      'trashMetadataError':'Foto spostata nel cestino. Alcuni dati locali non sono stati aggiornati.','error':'Operazione non riuscita','noResult':'Nessun risultato',
      'visualSearch':'Ricerca nel contenuto delle foto',
      'visualLoadError':'Indice visivo non disponibile. Riprova il caricamento.',
      'indexing':'Analizzate',
      'indexed':'Foto analizzate',
      'stop':'Ferma',
      'analyzePhotos':'Analizza foto',
      'clearVisualIndex':'Cancella indice visivo',
      'visualLimit':'Analisi locale solo delle foto delle cartelle scelte. Riconosce categorie comuni, non persone specifiche o qualsiasi luogo; le cartelle e i nomi file sono sempre ricercabili.',
      'searchHint':'Cerca nomi file, cartelle o oggetti: gatto, cane, luna, casa...',
      'indexPrompt':'Per cercare oggetti nelle immagini, tocca Analizza foto.',
      'visualMatch':'Oggetto riconosciuto',
      'albumSwipeHint':'Scorri a sinistra o a destra per esplorare questa cartella',
      'albumReadError':'Impossibile leggere tutte le foto della cartella. Puoi comunque visualizzare quella aperta.'},
    'en': {'galleryLoadError':'Could not load the gallery. Try again.',
      'favoritesUnavailable':'Favorites temporarily unavailable. Your photos are still accessible.',
      'noFavorites':'No favorites among the available photos.','showAllPhotos':'Show all photos',
      'mediaAccessChanged':'Photo access changed. Go back to your gallery.',
      'albumChanged':'The album changed. Return to the gallery and reopen the photo.',
      'search':'Search','favorites':'Favorites','settings':'Settings',
      'photoAccessRationale':'Shows photos from chosen folders on your device. If Android allows it, grant access to selected photos only.',
      'albums':'Visible folders','grant':'Allow photo access',
      'none':'No folders selected','choose':'Choose folders',
      'language':'Language','privacy':'Privacy and Google Play',
      'privacyBody':'Only images allowed by Android in your chosen folders are shown. Android settings can affect backup and device transfer. Favorites, language and canvas position are stored locally. Photos are analyzed locally without uploading your image content. For visual analysis, the app may create a temporary low-resolution image copy in its cache and attempts to remove it after each operation. Interruptions or storage errors may leave it in the cache. The ML Kit SDK may collect technical diagnostics and usage metrics. No app accounts, ads or purchases are active. Google Play declarations will be reviewed before release.',
      'apply':'Apply','cancel':'Cancel','close':'Close','empty':'Choose folders in settings to explore your gallery.',
      'denied':'Photo access denied. You can enable it in system settings.',
      'retry':'Retry','noPhotos':'No photos in the selected folders.',
      'info':'Information','date':'Date','size':'Dimensions','trash':'Move to trash',
      'confirmTrash':'Move this photo to device trash? System confirmation may be required.',
      'trashMetadataError':'Photo moved to device trash. Some local metadata could not be updated.','error':'Action failed','noResult':'No results',
      'visualSearch':'Search photo content',
      'visualLoadError':'Visual index unavailable. Retry loading.',
      'indexing':'Analyzed',
      'indexed':'Photos analyzed',
      'stop':'Stop',
      'analyzePhotos':'Analyze photos',
      'clearVisualIndex':'Clear visual index',
      'visualLimit':'On-device scan of chosen folders only. Recognizes common categories, not specific people or every location. Filenames and folder names always remain searchable.',
      'searchHint':'Search filenames, folders or objects: cat, dog, moon, house...',
      'indexPrompt':'Tap Analyze photos to search by visible objects.',
      'visualMatch':'Recognized object',
      'albumSwipeHint':'Swipe left or right to browse this album',
      'albumReadError':'Could not load the album count. The opened photo is still available.'},
    'fr': {'galleryLoadError':'Impossible de charger la galerie. Réessayez.',
      'favoritesUnavailable':'Favoris temporairement indisponibles. Vos photos restent accessibles.',
      'noFavorites':'Aucun favori parmi les photos disponibles.','showAllPhotos':'Afficher toutes les photos',
      'mediaAccessChanged':'L’accès aux photos a changé. Revenez à la galerie.',
      'albumChanged':'Le dossier a changé. Revenez à la galerie et rouvrez la photo.',
      'search':'Rechercher','favorites':'Favoris','settings':'Paramètres',
      'photoAccessRationale':'Affiche sur l’appareil les photos des dossiers choisis. Si Android le permet, autorisez seulement certaines photos.',
      'albums':'Dossiers visibles','grant':'Autoriser les photos','none':'Aucun dossier choisi',
      'choose':'Choisir les dossiers','language':'Langue','privacy':'Confidentialité et Google Play',
      'privacyBody':'Seules les images autorisées par Android dans les dossiers choisis sont affichées. Les réglages Android peuvent affecter la sauvegarde et le transfert. Favoris et préférences sont enregistrés localement. Les photos sont analysées sur l’appareil sans transfert de contenu. Pour l’analyse visuelle, l’application peut créer une copie temporaire de l’image en basse résolution dans son cache et tente de la supprimer après chaque traitement. Une interruption ou une erreur de stockage peut laisser ce fichier dans le cache. ML Kit peut collecter des diagnostics techniques et des métriques d’utilisation. Aucun compte, publicité ou achat n’est actif. Déclarations Play à vérifier avant publication.',
      'apply':'Appliquer','cancel':'Annuler','close':'Fermer',
      'empty':'Choisissez des dossiers dans les paramètres.',
      'denied':'Accès aux photos refusé. Modifiez les autorisations du système.',
      'retry':'Réessayer','noPhotos':'Aucune photo dans les dossiers choisis.',
      'info':'Informations','date':'Date','size':'Dimensions','trash':'Déplacer vers la corbeille',
      'confirmTrash':'Déplacer cette photo vers la corbeille ?','trashMetadataError':'Photo déplacée dans la corbeille. Certaines données locales n’ont pas pu être mises à jour.','error':'Échec','noResult':'Aucun résultat',
      'visualSearch':'Rechercher dans les photos',
      'visualLoadError':'Index visuel indisponible. Réessayez le chargement.',
      'indexing':'Analysées',
      'indexed':'Photos analysées',
      'stop':'Arrêter',
      'analyzePhotos':'Analyser',
      'clearVisualIndex':'Effacer l’index visuel',
      'visualLimit':'Analyse locale des dossiers choisis. Reconnaît des catégories, pas des personnes précises ni tous les lieux.',
      'searchHint':'Rechercher des fichiers, dossiers ou objets...',
      'indexPrompt':'Touchez Analyser pour rechercher des objets.',
      'visualMatch':'Objet reconnu',
      'albumSwipeHint':'Balayez pour parcourir cet album',
      'albumReadError':'Impossible de lire toutes les photos du dossier. La photo ouverte reste disponible.'},
    'es': {'galleryLoadError':'No se pudo cargar la galería. Inténtalo de nuevo.',
      'favoritesUnavailable':'Favoritos temporalmente no disponibles. Tus fotos siguen accesibles.',
      'noFavorites':'No hay favoritos entre las fotos disponibles.','showAllPhotos':'Mostrar todas las fotos',
      'mediaAccessChanged':'El acceso a las fotos cambió. Vuelve a la galería.',
      'albumChanged':'El álbum cambió. Vuelve a la galería y abre la foto de nuevo.',
      'search':'Buscar','favorites':'Favoritos','settings':'Ajustes',
      'photoAccessRationale':'Muestra en tu dispositivo las fotos de las carpetas elegidas. Si Android lo permite, autoriza solo algunas fotos.',
      'albums':'Carpetas visibles','grant':'Permitir acceso a fotos','none':'Ninguna carpeta seleccionada',
      'choose':'Elegir carpetas','language':'Idioma','privacy':'Privacidad y Google Play',
      'privacyBody':'Solo se muestran las imágenes permitidas por Android en las carpetas elegidas. Los ajustes de Android pueden afectar a la copia de seguridad y la transferencia. Favoritos y preferencias se guardan localmente. Las fotos se analizan en el dispositivo sin enviarlas. Para el análisis visual, la aplicación puede crear una copia temporal de baja resolución de la imagen en la caché e intenta eliminarla después de cada procesamiento. Las interrupciones o los errores de almacenamiento pueden dejarla en la caché. ML Kit puede recoger métricas técnicas y de uso. No hay cuentas, anuncios ni compras activos. Revisar declaraciones de Play antes de publicar.',
      'apply':'Aplicar','cancel':'Cancelar','close':'Cerrar',
      'empty':'Elige carpetas en los ajustes para explorar tu galería.',
      'denied':'Acceso denegado. Actívalo en los ajustes del sistema.',
      'retry':'Reintentar','noPhotos':'No hay fotos en las carpetas seleccionadas.',
      'info':'Información','date':'Fecha','size':'Dimensiones','trash':'Mover a papelera',
      'confirmTrash':'¿Mover esta foto a la papelera?','trashMetadataError':'Foto movida a la papelera. No se pudieron actualizar algunos datos locales.','error':'Error','noResult':'Sin resultados',
      'visualSearch':'Buscar dentro de las fotos',
      'visualLoadError':'Índice visual no disponible. Reintenta la carga.',
      'indexing':'Analizadas',
      'indexed':'Fotos analizadas',
      'stop':'Detener',
      'analyzePhotos':'Analizar fotos',
      'clearVisualIndex':'Borrar índice visual',
      'visualLimit':'Análisis local solo de carpetas elegidas. Reconoce categorías, no personas concretas ni cualquier lugar.',
      'searchHint':'Busca archivos, carpetas u objetos...',
      'indexPrompt':'Pulsa Analizar fotos para buscar objetos.',
      'visualMatch':'Objeto reconocido',
      'albumSwipeHint':'Desliza para explorar esta carpeta',
      'albumReadError':'No se pudo leer el álbum completo. La foto abierta sigue disponible.'},
    'de': {'galleryLoadError':'Die Galerie konnte nicht geladen werden. Versuche es erneut.',
      'favoritesUnavailable':'Favoriten vorübergehend nicht verfügbar. Deine Fotos bleiben zugänglich.',
      'noFavorites':'Keine Favoriten unter den verfügbaren Fotos.','showAllPhotos':'Alle Fotos anzeigen',
      'mediaAccessChanged':'Der Fotozugriff hat sich geändert. Kehre zur Galerie zurück.',
      'albumChanged':'Das Album hat sich geändert. Kehre zur Galerie zurück und öffne das Foto erneut.',
      'search':'Suchen','favorites':'Favoriten','settings':'Einstellungen',
      'photoAccessRationale':'Zeigt Fotos gewählter Ordner auf dem Gerät. Wenn Android es erlaubt, gib nur einzelne Fotos frei.',
      'albums':'Sichtbare Ordner','grant':'Fotozugriff erlauben','none':'Keine Ordner ausgewählt',
      'choose':'Ordner auswählen','language':'Sprache','privacy':'Datenschutz und Google Play',
      'privacyBody':'Nur von Android erlaubte Bilder in ausgewählten Ordnern werden angezeigt. Android-Einstellungen können Sicherung und Geräteübertragung beeinflussen. Favoriten und Einstellungen werden lokal gespeichert. Fotos werden lokal analysiert, ohne Bild-Uploads. Für die visuelle Analyse kann die App eine temporäre Kopie des Bildes in niedriger Auflösung im Cache anlegen und versucht, sie nach jeder Verarbeitung zu entfernen. Unterbrechungen oder Speicherfehler können die Datei im Cache zurücklassen. ML Kit kann technische Diagnose- und Nutzungsdaten erfassen. Keine Konten, Werbung oder Käufe sind aktiv. Play-Angaben vor Veröffentlichung prüfen.',
      'apply':'Übernehmen','cancel':'Abbrechen','close':'Schließen',
      'empty':'Wähle Ordner in den Einstellungen aus.',
      'denied':'Fotozugriff verweigert. Aktiviere ihn in den Systemeinstellungen.',
      'retry':'Erneut','noPhotos':'Keine Fotos in ausgewählten Ordnern.',
      'info':'Informationen','date':'Datum','size':'Abmessungen','trash':'In Papierkorb verschieben',
      'confirmTrash':'Dieses Foto in den Papierkorb verschieben?','trashMetadataError':'Foto in den Papierkorb verschoben. Einige lokale Daten konnten nicht aktualisiert werden.','error':'Fehler','noResult':'Keine Treffer',
      'visualSearch':'Fotoinhalte durchsuchen',
      'visualLoadError':'Bildindex nicht verfügbar. Lade ihn erneut.',
      'indexing':'Analysiert',
      'indexed':'Fotos analysiert',
      'stop':'Stopp',
      'analyzePhotos':'Fotos analysieren',
      'clearVisualIndex':'Bildindex löschen',
      'visualLimit':'Lokale Analyse ausgewählter Ordner. Erkennt Kategorien, nicht bestimmte Personen oder alle Orte.',
      'searchHint':'Dateinamen, Ordner oder Objekte suchen...',
      'indexPrompt':'Fotos analysieren wählen, um Objekte zu suchen.',
      'visualMatch':'Erkanntes Objekt',
      'albumSwipeHint':'Wische nach links oder rechts, um das Album zu durchsuchen',
      'albumReadError':'Das Album konnte nicht vollständig gelesen werden. Das geöffnete Foto ist verfügbar.'},
    'pt': {'galleryLoadError':'Não foi possível carregar a galeria. Tente novamente.',
      'favoritesUnavailable':'Favoritos temporariamente indisponíveis. As fotos continuam acessíveis.',
      'noFavorites':'Sem favoritos nas fotos disponíveis.','showAllPhotos':'Mostrar todas as fotos',
      'mediaAccessChanged':'O acesso às fotos mudou. Volte à galeria.',
      'albumChanged':'O álbum mudou. Volte à galeria e abra a foto novamente.',
      'search':'Pesquisar','favorites':'Favoritos','settings':'Definições',
      'photoAccessRationale':'Mostra no dispositivo as fotos das pastas escolhidas. Se o Android permitir, autoriza só algumas fotos.',
      'albums':'Pastas visíveis','grant':'Permitir acesso às fotos','none':'Nenhuma pasta selecionada',
      'choose':'Selecionar pastas','language':'Idioma','privacy':'Privacidade e Google Play',
      'privacyBody':'Só são apresentadas imagens permitidas pelo Android nas pastas escolhidas. As definições do Android podem afetar a cópia de segurança e a transferência. Favoritos e preferências são guardados localmente. As fotos são analisadas no dispositivo, sem enviar imagens. Para a análise visual, a aplicação pode criar uma cópia temporária de baixa resolução da imagem na cache e tenta removê-la após cada processamento. Interrupções ou erros de armazenamento podem deixar o ficheiro na cache. ML Kit pode recolher métricas técnicas e de utilização. Sem contas, anúncios ou compras ativas. Rever declarações Play antes de publicar.',
      'apply':'Aplicar','cancel':'Cancelar','close':'Fechar',
      'empty':'Escolhe as pastas nas definições para explorar a galeria.',
      'denied':'Acesso negado. Ativa-o nas definições do sistema.',
      'retry':'Tentar novamente','noPhotos':'Sem fotos nas pastas escolhidas.',
      'info':'Informações','date':'Data','size':'Dimensões','trash':'Mover para o lixo',
      'confirmTrash':'Mover esta foto para o lixo?','trashMetadataError':'Fotografia movida para o lixo. Não foi possível atualizar alguns dados locais.','error':'Falha','noResult':'Sem resultados',
      'visualSearch':'Pesquisar conteúdo das fotos',
      'visualLoadError':'Índice visual indisponível. Tente carregar novamente.',
      'indexing':'Analisadas',
      'indexed':'Fotos analisadas',
      'stop':'Parar',
      'analyzePhotos':'Analisar fotos',
      'clearVisualIndex':'Apagar índice visual',
      'visualLimit':'Análise local apenas de pastas escolhidas. Reconhece categorias, não pessoas específicas ou todos os locais.',
      'searchHint':'Pesquise ficheiros, pastas ou objetos...',
      'indexPrompt':'Toque em Analisar fotos para procurar objetos.',
      'visualMatch':'Objeto reconhecido',
      'albumSwipeHint':'Deslize para explorar esta pasta',
      'albumReadError':'Não foi possível ler todo o álbum. A foto aberta continua disponível.'},
  };
}
