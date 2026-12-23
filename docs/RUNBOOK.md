# RUNBOOK - ARK-2232 Kiosk Kit

## 1. Prerequisiti

- ARK-2232 con SSD (64 GB o superiore) e display/touch originali.
- Rete Ethernet con DHCP e accesso a Internet durante l'installazione (download immagine HAOS/Core/add-on).
- Immagine ufficiale **HAOS generic-x86-64** (baseline testata: 18.4).
- Repository GitHub pubblica `<owner>/ark2232-kiosk-kit` con immagine add-on pubblicata su GHCR.
- Add-on **Terminal & SSH** standard per il debug iniziale.

## 2. Installazione su HAOS vergine

1. Scrivere l'immagine ufficiale HAOS sull'SSD della ARK con balenaEtcher/Rufus in modalità raw/DD.
2. Rimuovere la USB e accendere la ARK.
3. Attendere HAOS/Core e completare l'onboarding da browser (`http://<ip-ark>:8123` o `http://<ip-ark>/`):
   - il cliente crea il proprio account proprietario e imposta la password;
   - lingua, timezone e posizione;
   - nessuna integrazione dispositivo da aggiungere ora (le aggiungerà il cliente).
4. Installare **Terminal & SSH** (add-on ufficiale), configurarlo con una chiave pubblica temporanea o password temporanea e avviarlo.
5. Copiare ed eseguire il bootstrap:

   ```sh
   curl -fsSL https://raw.githubusercontent.com/<owner>/ark2232-kiosk-kit/main/provision/bootstrap.sh -o /tmp/bootstrap.sh
   bash /tmp/bootstrap.sh https://github.com/<owner>/ark2232-kiosk-kit main
   ```

   Il bootstrap:
   - copia `www/kiosk-touch-slider.js` e `kiosk-dashboard.yaml`;
   - aggiunge in modo idempotente il blocco `rest_command` + `lovelace` YAML a `configuration.yaml`;
   - aggiunge l'automation `kiosk_keyboard_ensure`;
   - esegue `ha core check`, riavvia Core;
   - aggiunge il repository add-on, scarica/installa l'add-on kiosk precompilato e lo avvia.

6. Verificare sul display:
   - il kiosk mostra il login di Home Assistant (nessuna credenziale precompilata);
   - effettuare il login manuale con l'account del cliente, lasciando selezionato **Keep me logged in**;
   - verificare dashboard scura, sidebar nascosta, pulsante tastiera flottante, Onboard, slider;
   - riavviare la ARK e verificare che la sessione Chromium resti autenticata.
7. A fine debug: fermare/disabilitare l'add-on Terminal & SSH, rimuovere la chiave temporanea e verificare che la porta 22 non sia raggiungibile dall'esterno.

## 3. Verifica del kit nel repository

```sh
bash scripts/verify-kit.sh
```

Deve fallire se nel repo compaiono credenziali dell'add-on, helper di auto-login, token, chiavi private, database, archivi o identificativi personali.

## 4. Rilascio add-on

1. Aggiornare `version` in `kiosk/config.yaml` e il changelog.
2. Commit e tag `vX.Y.Z` (es. `v1.4.0`) → GitHub Actions costruisce e pubblica `ghcr.io/<owner>/ark2232-kiosk:X.Y.Z` (`linux/amd64`).
3. Accertarsi che il package GHCR sia pubblico.
4. Verificare `docker buildx imagetools inspect ghcr.io/<owner>/ark2232-kiosk:X.Y.Z`.
5. Test su HAOS vergine/ARK fisica prima di distribuire.

## 5. Checklist di accettazione ARK-2232

- [ ] Primo avvio: onboarding visibile e account creato dal cliente
- [ ] Nessun utente preesistente, nessun token/profilo Chromium nel sistema
- [ ] Kiosk Chromium avviato su dashboard YAML standard, tema scuro, sidebar nascosta
- [ ] Touch calibrato su bordi/angoli/trascinamento
- [ ] Pulsante flottante apre/chiude Onboard; digitazione in onboarding/login
- [ ] `kiosk-touch-slider.js?v=13` caricato senza errori console
- [ ] Login manuale persistente dopo reboot completo
- [ ] Cold boot: il kiosk attende HA Core e non resta su "Unable to connect"
- [ ] SSH disabilitato/rimosso a fine debug
- [ ] Nessuna integrazione dispositivo/HACS/Mushroom installata dal kit

## 6. Note operative

- L'add-on kiosk non deve mai compilare localmente in produzione: usare l'immagine GHCR precompilata.
- Non cambiare l'URL del repository né lo slug dell'add-on dopo la distribuzione.
- Il profilo Chromium con la sessione del cliente è un dato sensibile: non va copiato su altri dispositivi né incluso in immagini/template.
- Se in futuro serve la distribuzione "accendi → onboarding già con kiosk", generare un'immagine disco automaticamente dalla stessa repo (fase C), mai clonando a mano un sistema configurato.
