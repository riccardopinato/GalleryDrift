# GalleryDrift — percorso Google Play preliminare (NON STORE READY)

Checklist PDF App Factory 09/12/2026, sez. 1–12. Snapshot 469cdb3463734dcecc8f72d16947a2240a7a4667, stato **SOURCE_NOT_IMPORTED**: README dichiara che codice Flutter/APK non è ancora importato; pubspec presente ma nessun android/ né candidate stabile

## Obblighi specifici
- [ ] Foto private, cartelle selezionate, EXIF e preferiti: Photo Picker/SAF o READ_MEDIA_* applicabili e Data Safety in base alla release vera.
- [ ] Eliminazione file/galleria solo con flusso Android autorizzato dall'utente, conferma e prova fisica; non imitare cancellazione diretta o analisi delle foto via cloud.
- [ ] Distinguere media privati locali da dataset museali di Art Drift, niente upload o diritti fittizi.

## Gate comuni non effettuati
- [ ] Portare il progetto a un applicationId Android stabile, Gradle/SDK aggiornati, build AAB riproducibile con firma e SHA.
- [ ] Verificare permessi app, dati locali e rete, SDK terzi, backup/retention, eventuale Firebase/Ads/Billing e transitive deps.
- [ ] Privacy Policy HTTPS specifica per questa app + link in-app, Data Safety nel portale e cancellazione account se esiste.
- [ ] Definire trader/merchant/fisco/prezzo/paesi/target age con titolare e professionista.
- [ ] Diritti asset, contenuti, font/audio, scheda Store localizzata, screenshot veri, test device e track Play.
- [ ] Adottare Release Kit formale solo dopo che manifest reale e package sono verificati; nessun PASS senza evidenza indipendente.

STAGING.json è **solo un blocco di preparazione**; non prova che si possa installare o monetizzare l'app su Google Play.
