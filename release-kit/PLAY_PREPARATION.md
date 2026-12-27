# Gallery Drift — burocrazia Google Play per galleria privata

PDF checklist App Factory 09/12/2026, sez. 1–12. Snapshot main prima della PR `469cdb3463734dcecc8f72d16947a2240a7a4667`.

## Identità Android verificata da sorgente
- `.github/workflows/android.yml` usa `flutter create --project-name gallerydrift --org com.riccardopinato --platforms=android`, quindi genera `com.riccardopinato.gallerydrift`.
- `docs/ANDROID_STABLE_SIGNING.md` documenta lo stesso package e un workflow firmato distinto da Art Drift. Mantenere continuità con il certificate upload, ma non considerare una vecchia firma debug equivalente.
- Il vecchio README iniziale che diceva codice non importato è **storico/stale**: ora sorgente Flutter, gestione foto e workflow Android sono presenti. Il Kit certifica solo la presenza dei sorgenti.

## Obblighi specifici
- [ ] `photo_manager`, immagini private, album selezionati, EXIF: verificare accessi Photo Picker/READ_MEDIA* e scope dei soli album selezionati, senza scansione generale non dichiarata.
- [ ] Per cancellare contenuti utilizzare confirmation dialog e flusso sistema MediaStore/Trash, test restore e nessuna eliminazione silenziosa dei media privati.
- [ ] Niente upload cloud/AI dedotto dal canvas; condivisione locale, thumbnail/cache, cestino e backup OS da audit su device.
- [ ] Non usare artwork/musei di Art Drift come promessa: questa app visualizza foto dell'utente.

## Standard Store
- [ ] Publisher/trader/merchant, fiscalità, contatti e modello commerciale con proprietario.
- [ ] Privacy HTML HTTPS e in-app, Data Safety sul vero AAB, merged permissions/SDK e retention.
- [ ] Target SDK API36 per Play smartphone 2026, signed AAB e SHA, install/update device, screenshot reali, test Play e pubblicazione solo con GO esplicito.

Nessun gate PASS e nessun provider Play certificato; flags source-only {"accounts":false,"ads":false,"in_app_purchases":false,"cloud_sync":false,"foreground_service":false,"sensitive_permissions":true}.

## P2 — drafting source-only (10/12/2026)

La documentazione presente su `main` include già il dialogo di privacy in `lib/screens/album_settings.dart`. Nel manifest P2 il percorso è dichiarato per rendere verificabile la **sola esistenza del codice**: nessun collegamento a Privacy Policy pubblica o controllo su telefono è stato certificato. La bozza bilingue `release-kit/PLAY_LISTING_DRAFT.md` è riferita alle sole funzioni di `main`, soggetta ad approvazione del titolare e QA fisica. I gate `privacy_in_app` e `store_listing` restano NOT_VERIFIED.

## Evidenza candidato e Data Safety

Vedi [fascicolo Android preliminare](ANDROID_RELEASE_EVIDENCE.md), con package,
versionCode reale, certificato storico, manifest compilato e QA non eseguito.
La dichiarazione finale resta NO-GO finché non è costruito e verificato l'AAB
autorizzato e non sono disponibili le evidenze fisiche.

## Delta source-only — ambito autorizzazione foto (27/12/2026)

Riferimento esatto `main@c508fa032aee44cfef28bc81d127d79d1e8237b5`, non AAB commerciale.
- `scripts/patch_android.py` (`e1a8910066161a785e5763a50383969970e5c7d7`) aggiunge READ_MEDIA_IMAGES, READ_MEDIA_VISUAL_USER_SELECTED e READ_EXTERNAL_STORAGE limitato a API 32. Non aggiunge permessi video, accesso generale file o localizzazione EXIF; verificare il merged manifest e SDK.
- `lib/services/local_gallery.dart` (`8d6a6dbd430061d93e0bdf4f427105349671e8b9`) usa PhotoManager.requestPermissionExtend con RequestType.image e mediaLocation=false; può enumerare gli album disponibili al permesso prima della selezione in-app. La selezione delle cartelle limita le successive letture di foto nell'app, non equivale al solo Android Photo Picker né restringe il permesso di sistema.
- `lib/screens/album_settings.dart` (`0153a5b8e348c74fc22bfabe1e275f2fc1c43268`), `lib/services/media_access_epoch.dart` (`a04478e0a7a518fcffcc45a07b670b7baeccb639`) e `lib/main.dart` (`ed173eee15172f43192a944c734dabba5776160a`) gestiscono cambi di accesso/permesso e invalidazione delle letture. Non dimostrano l'esito su tutti i device: provare accesso pieno, parziale, negato, revocato e modifica della selezione anche senza cambio dell'enum.
- `lib/search/visual_index.dart` (`0fa17573932f6ad2fac15cac5ccd0ccf01e6bfdd`): labeling ML Kit esplicito, in primo piano e annullabile; crea dati temporanei e persiste etichette/revisioni nell'archivio privato. Verificare cancellazione dell'indice e backup/ripristino. Le evidenze storiche di rete/SDK in ANDROID_RELEASE_EVIDENCE.md non sono una prova corrente di assenza di raccolta.

La giustificazione Play dell'accesso ricorrente alle immagini, rispetto all'accesso limitato/Photo Picker, resta da verificare sul candidato; nessuna promozione dei gate e nessuna modifica al testo privacy pubblico.
