# Notes Ecosistema — Google Play Release Kit v1

PDF checklist App Factory, 09/12/2026. Sorgente `51bda13fe30996c80a3c3aa82566896d82509c55`. `flutter_app` è la release Flutter attiva; la CI in `.github/workflows/flutter-port-ci.yml` genera Android e sostituisce esplicitamente il package con **`it.notes.ecosystem.lymlyc`**, distinto dalle suffix QA. Non rigenerare un package diverso per Play; verificare signer e aggiornamento della linea Kotlin.

## Obblighi specifici
- [ ] Workspace privato: note/voice/photo/allegati, backup manuale, GitHub Private Repo Live Sync, token/account GitHub, conflitti, cifratura e cancellazione dei dati remoti.
- [ ] Needle 3 20L modellino opzionale local AI: licenza SDK/pesi, input privati, download/telemetria e store listing senza promessa di cloud AI.
- [ ] Notes Plus è attualmente UI entitlement ma la release rimane Free finché Billing non è davvero collegato (README): non dichiarare IAP abilitati né pubblicare test bypass.
- [ ] Test mirati su mobile dei permessi media/camera/microfono, file SAF, backup/recovery, cancellazione e Cloud GitHub OAuth su account tester.
- [ ] Manifest di release **generato**: verificare permessi e FGS effettivi con bundletool/aapt2 prima di Data Safety.

## Checklist standard
- [ ] Publisher, merchant/trader/fiscalità, contatti; categoria/paesi/prezzo con titolare.
- [ ] Privacy HTML HTTPS pubblica e in-app, Data Safety nel portale con SDK transitivi, retention/account deletion web e GDPR.
- [ ] Conservare package, cert fingerprint, SHA AAB, targetSdk 36 quando dovuto, autorizzazioni e 16KB se librerie native.
- [ ] Asset originali, licenze, screenshot del vero candidato, QA fisica e Google Play Internal Testing; eventuale closed test.

**Nessun gate PASS e nessuna autorizzazione Play.** Flags preliminari: {"accounts":true,"ads":false,"in_app_purchases":false,"cloud_sync":true,"foreground_service":false,"sensitive_permissions":true}.
