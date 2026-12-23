# Test report — 2026-12-23

Ambiente: **Advantech ARK-2232** (x86-64, SSD 64 GB, touch eGalax, display 1024×768).

- HAOS **18.4** ufficiale (`haos_generic-x86-64-18.4`)
- Home Assistant Core **2026.12.3**
- Repository: `https://github.com/andre98king/ark2232-kiosk-kit`
- Add-on: `ghcr.io/andre98king/ark2232-kiosk:1.4.0` (linux/amd64, pubblica su GHCR)
- Bootstrap: `provision/bootstrap.sh` eseguito nel terminale web di **Terminal & SSH** dopo onboarding pulito
- Add-on installato come `f53746c5_haoskiosk` dall'immagine prebuilt (nessuna build locale sul Celeron)

## Esito

- [x] Onboarding HA completato con account di test creato dall'utente
- [x] Bootstrap completato senza errori (`ha core check` OK)
- [x] Add-on kiosk Chromium scaricato da GHCR, installato e avviato
- [x] Login manuale sul kiosk con account Home Assistant locale (nessuna credenziale nell'add-on)
- [x] Dashboard YAML `/kiosk-main/home` con card standard, tema scuro, sidebar nascosta
- [x] `kiosk-touch-slider.js?v=13` servito con HTTP 200
- [x] Pulsante tastiera flottante + Onboard funzionanti
- [x] Touch e calibrazione eGalax funzionanti
- [x] Riavvio completo: sessione Chromium persistente, kiosk già loggato sulla dashboard, nessun errore di connessione

## Sanity check automatico (`scripts/sanity-check.sh`)

- Esito: **PASS=59, FAIL=0, WARN=1** (l'unico WARN era Terminal & SSH ancora attivo per il debug)
- Verificati: HAOS 18.4 / Core 2026.12.3, `ha core check`, add-on `f53746c5_haoskiosk` 1.4.0 started, opzioni add-on (URL locale, dashboard, Chromium, dark mode, sidebar, calibrazione eGalax, nessuna credenziale), repository GitHub presente, assenza vecchio Luakit, configurazione/automazione/dashboard/risorsa slider, assenza custom components/HACS/integrazioni dispositivo personali, file persistiti pulsante/Onboard/modulo evdev, log Onboard pronto e pulsante avviato, endpoint HTTP 200, onboarding completato, Chromium/REST server/wait_for_ha nei log
- I due `media_player` Cast rilevati durante il test sono dispositivi della LAN di laboratorio scoperti automaticamente da HA (zeroconf), non fanno parte del kit
- **Terminal & SSH disabilitato a fine debug**: add-on fermato, `boot: manual`, `authorized_keys` e password rimossi; porta 22 chiusa

## Note

- L'unità di test contiene l'account creato durante il test: per un cliente reale partire da HAOS vergine e far creare l'account al cliente.
- L'add-on Terminal & SSH va fermato/disabilitato al termine del debug.
