# Notes Ecosistema — pre-onboarding Play, non certificato

Fonte: PDF Checklist burocratica App Factory 09/12/2026, sezioni 1–12. Sorgente `22892b336e4587dc2daa1e8df970b873e72e41d7`.

**STATO: FLUTTER_NATIVE_PACKAGE_UNRESOLVED.** Flutter attivo in flutter_app/ 0.56.3+74, vecchia Kotlin congelata, android/ non verificato nella linea Flutter corrente. Nessun `release-kit/manifest.json` v1 viene inventato in assenza di applicationId Android certo; `STAGING.json` è distinto dal Release Kit ufficiale.

## Verifiche specifiche
- [ ] Contenuti note, allegati, aree condivise, backup, dati personali: individuare storage, cifratura, sync reale e cancellazione backend.
- [ ] Needle AI locale e modelli scaricabili: verificare licenze binari/pesi, memoria, telemetria, permessi, criteri di contenuti privati e release exact-AAB.
- [ ] Premium/plus, feature di cloud e collaborazione: verificare SDK e provider montati solo nella build scelta; non promuovere demo web/PR in store.
- [ ] Stabilire package definitivo per Flutter; vecchia Kotlin non equivale alla release attuale.

## Standard obbligatorio per avanzare allo Store
- [ ] Determinare package ID stabile, framework/build Android firmabile e versione/source SHA riproducibili.
- [ ] Censire SDK/permessi del merged AAB, dati e cloud reali, account, Ads/UMP, Billing, FGS e casi privacy particolari.
- [ ] Creare informativa privacy HTTPS specifica per quest'app con titolare reale e link nell'app; raccogliere Data Safety e uso dati verificato.
- [ ] Definire trader/merchant/fisco, app gratuita/a pagamento e disponibilità; verifica account Play da proprietario.
- [ ] Scheda locale, diritti su contenuti/immagini, assets, screenshot reali e collaudo Android/Play Internal Testing.
- [ ] Solo dopo identità/pacchetto reali adottare manifest v1 con 14 gate tutti NON VERIFICATI, senza falso PASS.

Nessun servizio Google Play, build firmata, policy legale, segreto o acquisto è stato attivato.
