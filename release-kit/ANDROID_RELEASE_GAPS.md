# Notes Ecosistema — Android/P5 source-only release blockers

Fonte `ed5cada6bc0f04e68c3ababd0c1be84b9e271920`, identità dichiarata `it.notes.ecosystem.lymlyc`. Nessuna firma di produzione né collaudo fisico attribuiti.

- [ ] Il codice Flutter attivo è in flutter_app/ e l'Android scaffold viene rigenerato in CI: confermare applicationId it.notes.ecosystem.lymlyc, targetSdk 36 e merged manifest finale.
- [ ] La linea Kotlin storica potrebbe avere package/firma diversi: aggiornamento conservativo, migrazione e backup devono essere provati, senza sovrascrivere dati.
- [ ] Needle 3 pack on-demand Play AI Delivery: verificare asset/peso/esclusione dal base AAB, licenza e test download/cancel/remove su dispositivo supportato.
- [ ] Cloud GitHub OAuth è un'area ad alto rischio: test permission/revoke, token storage, dati sincronizzati, conflitti e account deletion se occorre.
- [ ] Release Free fino all'attivazione reale del Billing: nessun claim di Plus acquistabile o AI sempre disponibile.

- [ ] Produrre AAB singolo da sorgente fissata solo dopo approvazione, registrando SHA-256, certificato, target SDK, versionCode e merged manifest.
- [ ] Test fisici installazione/upgrade conservativo, privacy UI, permessi/revoca, storage e test Play Internal; evidenza legata all'esatto artifact.
- [ ] Privacy HTTPS, Data Safety, screenshot reali, app content, supporto e autorizzazione Play Console prima del rollout.
