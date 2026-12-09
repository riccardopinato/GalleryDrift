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
