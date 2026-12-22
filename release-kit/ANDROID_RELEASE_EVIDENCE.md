# Gallery Drift — fascicolo Android preliminare, NO-GO

Main verificato: `a55e315a45e266caeec100d505a8005a545171c9`. Il candidato
testato dalla CI su main è 0.3.3, min 24 / target 36,
`com.riccardopinato.gallerydrift`, APK ARM64 code **2007**.
Non usare il +7 del pubspec come code installato.

| Prova verificata | Tipo e risultato |
| --- | --- |
| [APK main CI](https://github.com/riccardopinato/GalleryDrift/actions/runs/48762701358/artifacts/16511980376) | APK SHA-256 `1431096d5a32d0206eab5d18bbe4e1931269872b592cbe28fddac951aa8da660`; certificato Android Debug `006bf76aac19db412fd52772dd707dc80f44043f32ecd7c5cc94a6f65835a6b4`; non è un aggiornamento dell'APK stabile. |
| [APK stabile storico](https://github.com/riccardopinato/GalleryDrift/actions/runs/44975515087/artifacts/14735661492) | SHA-256 `368d057534cd19fd74f4e4b6950cb83f699fa3f597392cb3056f6147d2377740`; cert `f40006cf22c4498e49f35737d050f65d0a0514e3ba8e946a089027aa1044399b`; stessa identità e stesso code 2007. Non prova chiave Play o installazione in-place. |
| [Draft #12](https://github.com/riccardopinato/GalleryDrift/pull/12) | Head `9879d081a2acdc32bbd64817f4cf2c7038b71d0c`; Android e Play paperwork verdi. Cestino con consultazione/ripristino ed eliminazione permanente e indicizzazione in background opt-in **non** sono nel main. Non dichiararli nel listing main. |

## Bozza costituzione Data Safety e privacy

- Le foto sono gestite su dispositivo dal codice app: l'app legge gli album
  autorizzati, crea miniature e può produrre etichette in locale. Preferenze,
  album, preferiti, identificativi foto e indice derivato risiedono sul dispositivo.
  Il modello di labeling è bundled nell'APK QA. L'analisi non è un servizio cloud
  per le foto. Non usare questa formulazione come dichiarazione zero-dati:
  [ML Kit documenta metriche SDK](https://developers.google.com/ml-kit/android-data-disclosure).
- Il manifest finale dell'APK QA dichiara `READ_MEDIA_IMAGES`,
  `READ_MEDIA_VISUAL_USER_SELECTED` e `READ_EXTERNAL_STORAGE` limitato a 32;
  non dichiara `READ_MEDIA_VIDEO`, `ACCESS_MEDIA_LOCATION` o
  `MANAGE_EXTERNAL_STORAGE`. I componenti incorporati dichiarano rete,
  WAKE_LOCK, C2DM, trasporto dati e componenti Google. La presenza non prova
  traffico effettivo. Rilevare coordinate SDK e Data Safety per ciascuna nel
  dependency report Gradle dell'AAB candidato: identificativi, diagnostica e
  interazioni da classificare secondo versione e osservazione, non assumere
  né assenza né raccolta indiscriminata di foto.
- Il manifest compilato non esplicita `allowBackup`, `fullBackupContent` o
  `dataExtractionRules`. Distinguere backup Android e trasferimento OEM da
  sincronizzazione app; misurare su profilo QA prima di promettere retention
  o dati esclusivamente locali. App senza account sull'head esaminato.
- Giustificazione permesso immagini da validare: apertura ripetuta di album
  autorizzati, enumerazione per album e refresh paginato sono funzioni centrali;
  una selezione una tantum del Photo Picker non dimostra lo stesso flusso.
  Dimostrare anche modalità parziale e negata, non chiedere accesso generico
  ai file. [Dichiarazione Play: foto e video](https://support.google.com/googleplay/android-developer/answer/16935362).
- Bozza informativa da rifinire dopo prove: «Gallery Drift accede alle immagini
  consentite da Android per visualizzare gli album selezionati. Puoi cambiare
  l'accesso dalle impostazioni di Android e cancellare l'indice visivo
  dall'app. L'analisi delle immagini avviene sul dispositivo; i componenti
  del fornitore possono elaborare metriche tecniche, da dettagliare dopo
  verifica. Backup Android e trasferimento su nuovo dispositivo dipendono
  dalle impostazioni e dalla versione di sistema.» Titolare, contatto, URL HTTPS
  e pratiche confermate restano condizioni per la versione pubblicabile.

## Prove fisiche da raccogliere (nessuna eseguita)

1. Android API 34+ con foto sintetiche A/B in due album: negare accesso, dare
   accesso solo ad A, poi cambiare a B in Settings e tornare all'app. Su canvas,
   ricerca, preferiti e miniature verificare che file non autorizzati non
   compaiano, anche dopo resume, nuovo avvio e indice preesistente. Se rimane
   una miniatura o etichetta fuori scope, bloccare il candidato.
2. API 30–33 con album sintetici: conferma MediaStore, rifiuto (nessun effetto),
   consenso e verifica della singola foto nel cestino di sistema, non perdita di
   dati. Restore e operazioni definitive della #12 si verificano separatamente,
   soltanto su fixture sacrificabili e senza toccare il rullino reale.
3. ML Kit: etichettare dataset sintetico/noto con e senza connessione, controllare
   falsi positivi e negativi, tempo e memoria, annullamento, cancellazione indice
   e task interrotto. Nessun caricamento di media personali. Per #12 riutilizzare
   i 32 casi del runbook A6.3, non dichiararne l'accettazione qui.
4. Approvare screenshot reali canvas, album/impostazioni, ricerca e dettaglio
   usando immagini sintetiche/licenziate; nessuna schermata della #12 in listing main.

## Blocco proprietario e Play

Confermare separatamente titolare/supporto e URL privacy; codice max installato
e Console; fingerprint Play app-signing e upload key. Il ramo AAB richiede
anche il fingerprint della chiave di caricamento letto da Play Console e si
ferma prima di accedere alla keystore se non coincide con quello storico.
Solo dopo questi controlli, autorizzare il dispatch
su SHA esatto. Raccogliere effettivo AAB, ispezionare SDK, permessi, ZIP/ELF 16 KB,
DEX/R8 e provenienza, e verificare aggiornamento in-place con dati sintetici.
Nessuna firma nuova, deploy, upload Console o rimozione HOLD in questo fascicolo.

## Inventario SDK da convalidare sul candidato commerciale

| Evidenza | Bozza precompilabile / limite |
| --- | --- |
| [Job riferimento](https://github.com/riccardopinato/GalleryDrift/actions/runs/50098544370/job/154463654014) risolve `google_mlkit_image_labeling 0.15.0` e `google_mlkit_commons 0.12.0`. I rispettivi [archivi upstream](https://pub.dev/packages/google_mlkit_image_labeling/versions/0.15.0) e [commons](https://pub.dev/packages/google_mlkit_commons/versions/0.12.0) dichiarano ML Kit bundled image-labeling 17.0.9, custom image-labeling 17.0.3, linkfirebase 17.0.0, vision-common 17.3.0. | Il codice invoca il modello bundled normale con miniature locali; non attiva modelli custom/Firebase remoti. La presenza delle librerie transitive non implica uso di quei percorsi. |
| APK QA: componenti DataTransport, Installations, Firebase provider e ricevitori nel manifest. Il report della configurazione Gradle `releaseRuntimeClasspath` è salvato nello stesso artifact di evidenza P2 dalla CI Android. | Distinguere dipendenza presente da flusso effettivamente esercitato. Nel profilo QA verificare avvio, nessuna scansione, scansione manuale e ritorno online. Non sostituire la verifica del bundle commerciale con il report QA. |
| [Dichiarazione SDK di Google](https://developers.google.com/ml-kit/android-data-disclosure): metriche SDK anche per modelli bundled. | In bozza mettere in revisione **identificatori di installazione** e **diagnostica/interazioni app** per analisi/diagnostica, con dati cifrati in transito secondo Google. L'input immagine passa al modello locale; non assumere esportazione delle foto o assenza totale di raccolta. Finalizzare risposte e qualificazione raccolta/condivisione/dati obbligatori solo dopo riconciliazione SDK/versione, traffico e configurazione del candidato. |
| Main: Android MediaStore tramite plugin image-only e flusso di spostamento singola foto con conferma; nessun browser del cestino, ripristino o cancellazione definitiva in-app. | Listing main limitato a questi flussi. La Draft #12 non è integrata. Sovrapposizioni di sorgente con #12 richiedono riconciliazione separata e nuova prova esatta, senza promuovere o rimuovere HOLD. |

Il controllo del ritorno in primo piano e delle risposte tardive è verificabile
con regressioni; non sostituisce le quattro prove fisiche full/partial/denied/revoked
con foto sintetiche su Android 14+. Nessun dato personale usato.

## Evidenza incrementale post-merge #32 — 21/12/2026

Sorgente `1f5b3b9fd68d796f27d1d5a6d25ca68a1263e873`, [job Android](https://github.com/riccardopinato/GalleryDrift/actions/runs/50782564666/job/156712390061) verde. [APK ARM64 QA](https://github.com/riccardopinato/GalleryDrift/actions/runs/50782564666/artifacts/17430082820) e [inventario SDK/DEX](https://github.com/riccardopinato/GalleryDrift/actions/runs/50782564666/artifacts/17428714608): SHA-256 degli archivi verificati sui byte scaricati e CRC ZIP validi. L'APK Release-mode è **firmato Debug** (verifica nel job); non sostituisce il signer storico né costituisce un candidato per Play. APK: 31.556.751 byte, SHA-256 `bccf61c5adb2b0fae2b05bf1e33291afeb6dd78a2a686bd227efa8c0a1998b74`.

| Controllo sul binario exact-main | Esito e limite |
| --- | --- |
| Identità e versione | `com.riccardopinato.gallerydrift`, 0.3.3/code **2007**, min 24 / target 36. È una prova QA; prima della firma commerciale serve un code valido rispetto allo storico Console **e** a quello distribuito, oltre alla verifica dei certificati. |
| ABI / 16 KiB | Solo ARM64. Cinque librerie native non compresse, tutte con offset ZIP multiplo di 16 KiB; tutti i 16 segmenti ELF `PT_LOAD` con allineamento e congruenza almeno 16 KiB. Verifica statica dell'APK; né AAB commerciale né runtime a 16 KiB collaudati. |
| DEX | Uno, 2.466.648 byte non compressi. Non equivale alla dimensione di download Play. |
| Accesso foto | Manifest compilato: `READ_MEDIA_IMAGES`, `READ_MEDIA_VISUAL_USER_SELECTED` e `READ_EXTERNAL_STORAGE` con max SDK 32. Assenti `READ_MEDIA_VIDEO`, `ACCESS_MEDIA_LOCATION` e `MANAGE_EXTERNAL_STORAGE`. Restano da verificare full/partial/denied/revoked e giustificazione Play dell'accesso ricorrente. |
| Rete, SDK e backup | `INTERNET` e Google DataTransport; provider ML Kit, Firebase Init e AndroidX Startup non esportati. Classpath QA: bundled image-labeling 17.0.9, custom 17.0.3 transitivo, DataTransport runtime 2.2.6. Il manifest non dichiara policy esplicite di backup/D2D. Non dedurre flussi dai componenti né dichiarare «nessun dato raccolto» dalla sola esecuzione locale del modello. |

Il **NO-GO commerciale** resta invariato: identità/Console e policy privacy approvata, prova fisica con album sintetici e verifica del vero AAB firmato. Nessun upload Play, acquisizione credenziali, installazione o modifica app.

## Evidenza incrementale post-merge #34 — 22/12/2026

Sorgente `09da5c28f88802a997781184f58c590ffa5b1e01`, [job Android](https://github.com/riccardopinato/GalleryDrift/actions/runs/51062052353/job/157660607603) verde (Flutter analyze/test, build ARM64, verifica certificato Debug). [APK QA](https://github.com/riccardopinato/GalleryDrift/actions/runs/51062052353/artifacts/17547569610) e [inventario SDK/DEX](https://github.com/riccardopinato/GalleryDrift/actions/runs/51062052353/artifacts/17547389687) scaricati: SHA-256 degli ZIP confrontati con GitHub e CRC degli ZIP e dell'APK validi. APK interno Release-mode **firmato Debug**, 31.556.751 byte, SHA-256 `514db14bf161b0d67ef8e11bedba2ca8fedfdb18b4c2df871bade12fba984766`; certificato v2 estratto dal signing block `307aa4664fbefbfe79871aba99c589b8c5005064d334421dc77a4755c354ed7a`. La CI ha verificato il signer contro la PEM della chiave Debug. Non è compatibile con il certificato stabile documentato sopra, né dimostra una firma Play.

- APK: `com.riccardopinato.gallerydrift`, 0.3.3/code **2007**, min SDK 24, target SDK 36. **Non è un aggiornamento certificato**.
- ABI/16 KiB: cinque librerie ARM64 non compresse, cinque offset ZIP multipli di 16384, 16/16 segmenti ELF PT_LOAD con allineamento e congruenza almeno 16 KiB. Non prova runtime 16 KiB, AAB o split Play.
- DEX: 2.466.648 byte non compressi; report source SHA e SHA APK coincidenti con i byte scaricati. SDK risolti: bundled image-labeling 17.0.9, custom image-labeling 17.0.3 transitivo, transport-runtime 2.2.6, Firebase Installations 16.2.1; presenza non equivale a flusso di dati attivo.
- Manifest binario: permessi foto `READ_MEDIA_IMAGES`, `READ_MEDIA_VISUAL_USER_SELECTED`, `READ_EXTERNAL_STORAGE` massimo SDK 32. Assenti video, posizione dei media e accesso generale ai file. Presenti rete, WAKE_LOCK, C2DM e permesso app per ricevitore non esportato. Nessuna dichiarazione esplicita di backup/D2D o debuggable; l'assenza non certifica il comportamento del dispositivo.
- La #34 corregge la serializzazione della persistenza dell'indice derivato. Test automatici verdi non sostituiscono accettazione fisica di revoca permessi, cestino e cancellazione dell'indice; nessuna prova fisica effettuata.

Il **NO-GO** commerciale rimane: valgono ancora i gate su Play identity, code monotono, custodia firmata, policy approvata, prove fisiche e AAB esatto. Non modificato `release-kit/manifest.json`, nessun gate promosso e nessun dispatch firmato autorizzato.
