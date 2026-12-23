# ARK-2232 Kiosk Kit

Deployment kit per mini PC **Advantech ARK-2232** (x86-64, touch eGalax, display 1024×768) con:

- HAOS ufficiale (nessuna immagine disco artigianale)
- add-on kiosk **Chromium** precompilato (`ghcr.io/<owner>/ark2232-kiosk`)
  - dark mode forzato, sidebar nascosta
  - driver `evdev` patchato e calibrazione touch `110 4025 75 3960`
  - pulsante tastiera flottante + Onboard
  - nessuna credenziale Home Assistant salvata nell'add-on
  - attesa di HA Core prima di aprire Chromium + reload automatico dopo errori di connessione
  - profilo Chromium persistente in `/data/chromium` (login manuale una volta)
- dashboard base YAML con sole card standard Home Assistant
- `kiosk-touch-slider.js` come risorsa Lovelace
- **nessun** HACS/Mushroom/Local Tuya/hOn/FluxLED o altra integrazione dispositivo
- **nessun** utente/password/token/dato personale nel kit

## Struttura

```text
repository.yaml          # metadati repository add-on Home Assistant
kiosk/                   # sorgente add-on (prebuilt via GitHub Actions)
  config.yaml            # opzioni di default per ARK-2232 (senza credenziali)
  Dockerfile
  run.sh / kiosk_overlay.py / ...
  rootfs/opt/kiosk-config/   # script pulsante/Onboard/modulo evdev inclusi nell'immagine
payload/
  configuration.kiosk.yaml   # blocco rest_command + lovelace YAML
  automations.kiosk.yaml     # automation pulsante tastiera
  kiosk-dashboard.yaml       # dashboard base standard
  www/kiosk-touch-slider.js
provision/bootstrap.sh   # setup post-onboarding su HAOS vergine
scripts/verify-kit.sh    # controllo assenza segreti/dati personali
.github/workflows/       # CI + build/push add-on su GHCR
docs/RUNBOOK.md          # procedura operativa e checklist
```

## Prima di pubblicare

Owner GitHub configurato: `andre98king` (repo `ark2232-kiosk-kit`). Se cambi owner, aggiorna:

- `kiosk/config.yaml` (`url`, `image`)
- `repository.yaml` (`url`)
- `README.md` / `docs/RUNBOOK.md` (esempi comandi)

L'immagine add-on deve essere **pubblica** su GHCR (Settings del package → Change visibility → Public), altrimenti Supervisor non può scaricarla senza credenziali.

## Flusso rapido su HAOS vergine

1. Scrivere `haos_generic-x86-64-18.4.img.xz` ufficiale sull'SSD (Etcher/Rufus in modalità DD), rimuovere la USB e avviare.
2. Collegare la rete; completare l'**onboarding** creando l'account del cliente (il cliente sceglie la propria password).
3. Installare l'add-on standard **Terminal & SSH** (per il debug iniziale) e aprire il terminale.
4. Eseguire il bootstrap:

   ```sh
   curl -fsSL https://raw.githubusercontent.com/<owner>/ark2232-kiosk-kit/main/provision/bootstrap.sh -o /tmp/bootstrap.sh
   bash /tmp/bootstrap.sh https://github.com/<owner>/ark2232-kiosk-kit main
   ```

5. Il kiosk si avvia e mostra il login di Home Assistant: accedere una volta con l'account del cliente (Keep me logged in). La sessione resta nel profilo persistente.
6. A fine debug, fermare/disabilitare Terminal & SSH e rimuovere la chiave temporanea.

Dettagli e checklist: [docs/RUNBOOK.md](docs/RUNBOOK.md). Esito ultimo test su ARK reale: [docs/TEST-REPORT.md](docs/TEST-REPORT.md).
