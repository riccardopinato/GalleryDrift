# Gallery Drift — bozza descrizioni Google Play (P2, NON APPROVATA)

**Origine sorgente:** `riccardopinato/GalleryDrift@18b8703774787121a0ce7a53d0c1a0765cd4e864` (Flutter `0.3.3+7`). Preparata sulla sola implementazione presente su `main`; i componenti in PR restano esclusi.

**Autorità:** `STORE_LISTING_DRAFT_ONLY`. Nessun claim di privacy pubblica approvata, certificazione Play, firma production, test fisico o attivazione Ads/Billing.

## Italiano

- Titolo: Gallery Drift
- Descrizione breve: Esplora le tue foto su un canvas infinito, dalle cartelle che scegli.

### Descrizione completa (bozza)

Gallery Drift ti permette di esplorare le foto del telefono in un canvas visivo infinito. Scegli dalle impostazioni le cartelle che vuoi visualizzare: il canvas si riempirà delle loro immagini, con la possibilità di spostarti e ingrandire la vista.

Apri una foto per consultarla, scorri le immagini della stessa cartella, salva i preferiti e cerca per nome di file o cartella. Puoi avviare facoltativamente un'analisi sul dispositivo per cercare oggetti e categorie comuni nelle foto selezionate. L'indice visivo può essere cancellato dalle impostazioni di ricerca.

Su Android puoi richiedere lo spostamento di una foto nel cestino del dispositivo, dopo conferma esplicita. Le autorizzazioni e le conferme dipendono dalla versione Android e dal dispositivo. Questa versione non offre un cestino interno per sfogliare, ripristinare o eliminare definitivamente le foto.

Gallery Drift è un prodotto autonomo per le fotografie personali: non è una galleria di musei e non è un servizio di sincronizzazione cloud. Attualmente il codice esaminato non include acquisti in-app né annunci.

## English

- Title: Gallery Drift
- Short description: Explore your photos on an infinite canvas, using only chosen albums.

### Full description (draft)

Gallery Drift lets you explore photos stored on your phone using an infinite visual canvas. Choose the albums you want to display in Settings, then move around the canvas and zoom into your photos.

Open a photo to see its details, browse other images in the same album, save local favorites and search by filename or album. An optional, user-started on-device visual index can help you find common objects and categories in the selected photos. You can clear the visual index.

On Android, you can request to move a photo to your device's trash after an explicit confirmation. System permissions and confirmations depend on your Android device. This version does not include an in-app trash browser, restore or permanent delete.

Gallery Drift is a separate app for your personal photo library, not a museum artwork viewer or cloud-sync service. The inspected source currently has no active in-app purchases or advertisements.

## Verifiche prima della pubblicazione

- [ ] Approvazione del titolare su nome, modello commerciale, pubblico, mercati e testo finale.
- [ ] Verifica locale, lingue e funzioni contro l'AAB esatto; nessuna promessa sulle PR non integrate.
- [ ] Inventario SDK ML Kit, manifest merged, autorizzazioni immagini, uso rete e backup prima delle dichiarazioni Data Safety; non affermare assenza assoluta di dati raccolti.
- [ ] Privacy Policy pubblica HTTPS con titolare e contatti approvati, collegata nell'app; dialogo privacy esistente non sostitutivo.
- [ ] Screenshot, feature graphic e icone dalle schermate reali e asset con diritti verificati.
- [ ] Prove fisiche della selezione cartelle, permessi Android parziali, ricerca locale e cestino MediaStore; prova di aggiornamento e firma.
- [ ] Approfondire eventuali permessi speciali richiesti nel canale Play; completamento delle dichiarazioni e approvazione owner.

**Stato Release Kit:** `store_listing=NOT_VERIFIED`, `privacy_in_app=NOT_VERIFIED`, `play_console=NOT_VERIFIED`. Questo documento non chiude nessuno di tali gate.
