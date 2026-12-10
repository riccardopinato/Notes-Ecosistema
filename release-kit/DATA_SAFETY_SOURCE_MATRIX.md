# Notes Ecosistema — matrice Data Safety (solo sorgente)

**SOURCE_ONLY_DATA_FLOW_INVENTORY / NOT APPROVED.** Esaminato `riccardopinato/Notes-Ecosistema@ed5cada6bc0f04e68c3ababd0c1be84b9e271920`. Non si tratta di dichiarazione Play o privacy policy approvata; nessun PASS.

| N. | Flusso o superficie da riconciliare |
|---|---|
| 1 | Note, task, allegati e media locali, backup manuali e import/export: retention, cifratura e cancellazione da verificare su device. |
| 2 | Possibile GitHub Private Repo Live Sync: OAuth/token, accesso repository, credenziali, sincronizzazione conflitti e cancellazione remota richiedono test indipendenti. |
| 3 | Needle 3 20L on-demand e Gemini Nano via AICore, privato local AI dichiarato: verificare licensing del modello, download e dati/telemetria reali. |
| 4 | Contenuti vocali/foto/media, permessi runtime generati dal workflow Flutter Android, feature flags Plus vs release Free: inventario preciso del candidato. |

Provenienza: `README.md`, `flutter_app/pubspec.yaml`, `flutter_app/lib/main.dart`, `release-kit/PLAY_PREPARATION.md`.

- [ ] Censire SDK transitivi, eventuali account/cloud, dati di utenti e minori se presenti, retention/export, backup e Google Play Data Safety sul bundle finale.
- [ ] Confermare posizione dei dati, flussi di rete reali, manifest unificato, autorizzazioni revocabili e cancellazione.
- [ ] Pubblicazione policy specifica HTTPS e accessibile in-app, questionari approvati dal titolare.
