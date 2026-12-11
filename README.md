# Gallery Drift — la galleria locale su un canvas infinito

Gallery Drift è un'app **Flutter per Android**, distinta da Art Drift: il suo canvas visualizza foto della galleria del dispositivo selezionate dall'utente, non opere dei musei. Il codice applicativo è presente in `lib/`, con test in `test/` e pipeline Android in `.github/workflows/android.yml`. Il precedente README che indicava "codice non importato" era superato.

## Funzioni presenti nel sorgente 0.3.3+7

- Le foto del canvas provengono dalle **cartelle selezionate** nelle impostazioni, dopo autorizzazione Android. Senza cartelle selezionate il canvas resta vuoto.
- Canvas infinito con pan e zoom tramite `drift_core`; apertura delle singole foto, scorrimento all'interno della cartella, metadati e preferiti locali.
- Ricerca per nome file e cartella. **Analisi visiva facoltativa e avviata dall'utente**: il modello ML Kit etichetta categorie generiche per ricercare oggetti; l'indice viene salvato nell'area locale dell'app e può essere cancellato. Non è un riconoscimento universale di persone o luoghi.
- Su Android, spostamento della foto nel cestino con conferma esplicita e gestione tramite `photo_manager`. Il risultato dipende dai permessi e dal comportamento del dispositivo.
- Interfaccia con sei lingue selezionabili: italiano, inglese, francese, spagnolo, tedesco e portoghese. Il pannello Impostazioni mostra un **riepilogo tecnico della privacy**, non una Privacy Policy pubblica approvata.

Il codice usa `photo_manager`, `shared_preferences`, `path_provider` e `google_mlkit_image_labeling`. Il percorso di indicizzazione delle immagini è locale, ma **non** si deduce l'assenza di telemetria di SDK terzi: permessi finali, SDK, rete e backup richiedono verifica sull'artefatto destinato al Play Store.

## Build Android e identità

- Pacchetto Android generato dal workflow: `com.riccardopinato.gallerydrift`.
- Dipendenza condivisa `drift_core` con SHA fissato in `pubspec.yaml`: `564396436d7b6d185b1bcf219ff7d00735b2b91d`; i dati della galleria restano specifici di questa app.
- `.github/workflows/android.yml` genera lo scaffold Android e un APK interno ARM64, **non** un AAB pubblicato o certificato Play. La firma stabile è trattata separatamente in `docs/ANDROID_STABLE_SIGNING.md`.
- Le PR di ricerca G2, AI Lab e cestino evoluto ancora aperte non sono funzioni della release corrente solo perché proposte.

## P2 — preparazione Google Play

- [Bozza scheda Store italiana e inglese](release-kit/PLAY_LISTING_DRAFT.md): **non approvata**, verificabile da CI solo per struttura e limiti di testo.
- [Preparazione compliance, permessi, dati e prove mancanti](release-kit/PLAY_PREPARATION.md).
- [Manifest dei 14 gate](release-kit/manifest.json): tutti i gate applicabili restano `NOT_VERIFIED`, nessun `PASS` dichiarato.
- [Privacy e dati sorgente](lib/screens/album_settings.dart): esiste un dialogo informativo, ma **mancano policy HTTPS approvata, link in-app alla versione pubblica e verifica Data Safety**.

Prima della release servono test dell'APK/AAB esatto su dispositivo reale, diritti e licenze, consenso/disclosure dei permessi, privacy approvata, inventario SDK e traffico, eventuale supporto/contatto owner, screenshot effettivi, firma stabile, upload test e conferme in Play Console. **SOURCE_IMPLEMENTED non significa PHYSICAL_ACCEPTED o PLAY_READY.**

## Architettura e note condivise

- [AGENTS.md](AGENTS.md) — confini Art Drift / Gallery Drift.
- [Note di prodotto](docs/SHARED_PRODUCT_NOTES_2026-11-21.md).
- Core canonico: https://github.com/riccardopinato/ArtDrift-Infinite-Art-Gallery/tree/main/packages/drift_core
- Repo gemello: https://github.com/riccardopinato/ArtDrift-Infinite-Art-Gallery

## Sviluppo proposto nella PR #12 (solo ramo, non main)

- [GD-01–10: dossier e verifiche](docs/GD_01_10_REMEDIATION.md). Sul ramo sono presenti nuovi componenti per immagini/video, paging completo, backup preferenze, cestino Android MediaStore e indicizzazione locale ML Kit con WorkManager.
- Rientro A6.2: integrazione delle modifiche rispetto al main attuale senza modificare il Core condiviso; CI del ramo e QA Android fisico rimangono gate distinti. I componenti proposti non sono da dichiarare come funzioni distribuite finché la PR è Draft.
- Il backup contiene solo ID cartelle/favoriti, lingua e camera: nessun file multimediale. Il cestino usa il consenso di sistema e richiede prove di ripristino/eliminazione definitiva; ML Kit non è un riconoscimento semantico universale.
