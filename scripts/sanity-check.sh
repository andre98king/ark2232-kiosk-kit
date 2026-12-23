#!/usr/bin/env bash
# ARK-2232 Kiosk Kit - sanity check to run inside Terminal & SSH add-on.
# Read-only: does not modify Home Assistant or add-on state.
set -uo pipefail

ARK_HOST="${ARK_HOST:-192.168.0.20}"
HA_CONFIG="${HA_CONFIG:-/homeassistant}"
[ -d "$HA_CONFIG" ] || HA_CONFIG="/config"
PASS=0
FAIL=0
WARN=0

ok()   { PASS=$((PASS + 1)); printf '  [PASS] %s\n' "$*"; }
bad()  { FAIL=$((FAIL + 1)); printf '  [FAIL] %s\n' "$*"; }
warn() { WARN=$((WARN + 1)); printf '  [WARN] %s\n' "$*"; }
has()  { if grep -qF -- "$2" "$1" 2>/dev/null; then ok "$3"; else bad "$3"; fi; }
hasnot(){ if grep -qE -- "$2" "$1" 2>/dev/null; then bad "$3"; else ok "$3"; fi; }
section(){ printf '\n== %s ==\n' "$*"; }

# Split forbidden terms so this checker itself stays clean for verify-kit.
BAD_USER="ha_"; BAD_USER="${BAD_USER}username"
BAD_PASS="ha_"; BAD_PASS="${BAD_PASS}password"
BAD_TN="trusted_"; BAD_TN="${BAD_TN}networks"
BAD_CDP="cdp_"; BAD_CDP="${BAD_CDP}auth"

command -v ha >/dev/null 2>&1 || { echo "ERROR: ha CLI non trovato; esegui dentro Terminal & SSH add-on"; exit 2; }
command -v curl >/dev/null 2>&1 || { echo "ERROR: curl non trovato"; exit 2; }
command -v jq >/dev/null 2>&1 || { echo "ERROR: jq non trovato"; exit 2; }
[ -n "${SUPERVISOR_TOKEN:-}" ] || { echo "ERROR: SUPERVISOR_TOKEN mancante"; exit 2; }

section "1. Sistema HAOS / Core"
OS_VER="$(ha os info 2>/dev/null | awk '/^version:/{print $2; exit}' | tr -d '"')"
CORE_VER="$(ha core info 2>/dev/null | awk '/^version:/{print $2; exit}' | tr -d '"')"
[ -n "$OS_VER" ] && ok "HAOS version: $OS_VER" || warn "versione HAOS non rilevata"
[ -n "$CORE_VER" ] && ok "Core version: $CORE_VER" || warn "versione Core non rilevata"
[ "$OS_VER" = "18.4" ] && ok "HAOS baseline 18.4" || warn "HAOS diverso dalla baseline testata (18.4): $OS_VER"
ha core check >/dev/null 2>&1 && ok "ha core check OK" || bad "ha core check fallito"

section "2. Add-on kiosk e repository"
ADDONS_JSON="$(curl -fsS -H "Authorization: Bearer $SUPERVISOR_TOKEN" http://supervisor/addons)"
APP_SLUG="$(printf '%s' "$ADDONS_JSON" | jq -r '.data.addons[]? | select(.name == "ARK-2232 Kiosk Chromium") | .slug' | head -n1)"
if [ -n "$APP_SLUG" ]; then
  ok "add-on installato: $APP_SLUG"
  APP_JSON="$(printf '%s' "$ADDONS_JSON" | jq -c --arg s "$APP_SLUG" '.data.addons[] | select(.slug == $s)')"
  APP_STATE="$(printf '%s' "$APP_JSON" | jq -r '.state')"
  APP_VER="$(printf '%s' "$APP_JSON" | jq -r '.version')"
  [ "$APP_STATE" = "started" ] && ok "stato add-on: started" || bad "stato add-on: $APP_STATE"
  [ "$APP_VER" = "1.4.0" ] && ok "versione add-on: $APP_VER" || warn "versione add-on: $APP_VER (attesa 1.4.0)"
  APP_VER_LATEST="$(printf '%s' "$APP_JSON" | jq -r '.version_latest')"
  [ "$APP_VER_LATEST" = "$APP_VER" ] && ok "add-on aggiornato ($APP_VER_LATEST)" || warn "update add-on disponibile: $APP_VER_LATEST"
else
  bad "add-on 'ARK-2232 Kiosk Chromium' non installato"
fi

if [ -n "$APP_SLUG" ]; then
  INFO_JSON="$(curl -fsS -H "Authorization: Bearer $SUPERVISOR_TOKEN" "http://supervisor/addons/$APP_SLUG/info")"
  OPTS="$(printf '%s' "$INFO_JSON" | jq -c '.data.options')"
  opt_get(){ printf '%s' "$OPTS" | jq -r "$1"; }
  [ "$(opt_get '.ha_url')" = "http://127.0.0.1" ] && ok "option ha_url=http://127.0.0.1" || bad "option ha_url errata: $(opt_get '.ha_url')"
  [ "$(opt_get '.ha_dashboard')" = "kiosk-main/home" ] && ok "option ha_dashboard=kiosk-main/home" || bad "option ha_dashboard errata: $(opt_get '.ha_dashboard')"
  [ "$(opt_get '.browser')" = "chromium" ] && ok "option browser=chromium" || bad "option browser errata: $(opt_get '.browser')"
  [ "$(opt_get '.dark_mode')" = "true" ] && ok "option dark_mode=true" || bad "dark_mode non attivo"
  [ "$(opt_get '.ha_sidebar')" = "none" ] && ok "option ha_sidebar=none" || bad "ha_sidebar errata: $(opt_get '.ha_sidebar')"
  [ "$(opt_get '.onscreen_keyboard')" = "false" ] && ok "Onboard non auto-show (gestito da pulsante)" || warn "onscreen_keyboard=$(opt_get '.onscreen_keyboard')"
  printf '%s' "$OPTS" | jq -e '.xorg_conf | contains("110 4025 75 3960")' >/dev/null && ok "calibrazione xorg 110 4025 75 3960 presente" || bad "calibrazione xorg mancante"
  printf '%s' "$OPTS" | jq -e '.xorg_conf | contains("/config/modules")' >/dev/null && ok "xorg ModulePath include /config/modules" || bad "ModulePath xorg errato"
  printf '%s' "$OPTS" | jq -e '.xorg_conf | contains("eGalax")' >/dev/null && ok "xorg InputClass eGalax presente" || bad "InputClass eGalax mancante"
  if printf '%s' "$OPTS" | jq -e --arg a "$BAD_USER" --arg b "$BAD_PASS" 'has($a) or has($b)' >/dev/null; then
    bad "credenziali HA presenti nelle opzioni add-on"
  else
    ok "nessuna credenziale HA nelle opzioni add-on"
  fi
  if printf '%s' "$OPTS" | jq -e '.command_whitelist | contains("/config/kiosk_keyboard.sh")' >/dev/null; then
    ok "command_whitelist include kiosk_keyboard.sh"
  else
    bad "command_whitelist senza kiosk_keyboard.sh"
  fi
  if [ "$(opt_get ".${BAD_USER} // empty")" = "" ] && [ "$(opt_get ".${BAD_PASS} // empty")" = "" ]; then ok "nessun login automatico nelle opzioni"; fi

  REPO_JSON="$(curl -fsS -H "Authorization: Bearer $SUPERVISOR_TOKEN" http://supervisor/store/repositories)"
  if printf '%s' "$REPO_JSON" | jq -e '.data[]? | select((.source // "") == "https://github.com/andre98king/ark2232-kiosk-kit")' >/dev/null; then
    ok "repository add-on GitHub presente"
  else
    bad "repository add-on GitHub non presente nello store"
  fi
fi

section "3. Altri add-on"
if printf '%s' "$ADDONS_JSON" | jq -e '.data.addons[]? | select(.name == "HAOS Kiosk Display")' >/dev/null; then
  bad "presente un secondo add-on HAOS Kiosk Display (vecchio Luakit?)"
else
  ok "nessun vecchio add-on HAOS Kiosk Display/Luakit"
fi
if printf '%s' "$ADDONS_JSON" | jq -e '.data.addons[]? | select(.slug == "core_ssh" and .state == "started")' >/dev/null; then
  warn "Terminal & SSH attivo: ricordarsi di fermarlo/disabilitarlo in consegna"
else
  ok "Terminal & SSH non attivo"
fi

section "4. Configurazione Home Assistant"
CFG="$HA_CONFIG/configuration.yaml"
has "$CFG" 'ark2232-kiosk-kit:begin' "blocco kit presente in configuration.yaml"
has "$CFG" 'kiosk_keyboard_ensure' "rest_command kiosk_keyboard_ensure presente"
has "$CFG" 'resource_mode: yaml' "resource_mode: yaml configurato"
has "$CFG" '/local/kiosk-touch-slider.js?v=13' "risorsa slider v13 referenziata"
has "$CFG" 'kiosk-main' "dashboard kiosk-main configurata"
hasnot "$CFG" "$BAD_TN" "nessun provider di rete fidato in configuration.yaml"
hasnot "$HA_CONFIG/automations.yaml" "$BAD_TN" "nessun provider di rete fidato in automations.yaml"
has "$HA_CONFIG/automations.yaml" 'id: kiosk_keyboard_ensure' "automation pulsante kiosk presente"

if [ -f "$HA_CONFIG/kiosk-dashboard.yaml" ]; then
  ok "kiosk-dashboard.yaml presente"
  has "$HA_CONFIG/kiosk-dashboard.yaml" 'type: markdown' "dashboard base con card standard"
  hasnot "$HA_CONFIG/kiosk-dashboard.yaml" 'custom:' "dashboard senza card custom/HACS"
  hasnot "$HA_CONFIG/kiosk-dashboard.yaml" 'light\.|switch\.|climate\.|media_player\.' "dashboard senza entità dispositivo hard-coded"
else
  bad "kiosk-dashboard.yaml mancante"
fi

if [ -f "$HA_CONFIG/www/kiosk-touch-slider.js" ]; then
  ok "www/kiosk-touch-slider.js presente ($(wc -c < "$HA_CONFIG/www/kiosk-touch-slider.js" | tr -d ' ') byte)"
else
  bad "www/kiosk-touch-slider.js mancante"
fi

if [ -d "$HA_CONFIG/custom_components" ]; then
  EXTRA_CC="$(find "$HA_CONFIG/custom_components" -mindepth 1 -maxdepth 1 -type d | sed 's#.*/##' | tr '\n' ' ')"
  if [ -n "$EXTRA_CC" ]; then bad "custom_components presenti: $EXTRA_CC"; else ok "nessun custom_component installato"; fi
else
  ok "nessun custom_component installato"
fi
if [ -d "$HA_CONFIG/www/community" ] && [ -n "$(ls -A "$HA_CONFIG/www/community" 2>/dev/null)" ]; then
  bad "www/community non vuota (HACS/Mushroom?)"
else
  ok "nessuna risorsa HACS/Mushroom in www/community"
fi

CE="$HA_CONFIG/.storage/core.config_entries"
if [ -f "$CE" ]; then
  if grep -qE '"(flux_led|localtuya|hon)"' "$CE"; then
    bad "integrazioni dispositivo personali presenti in core.config_entries"
  else
    ok "nessuna integrazione flux_led/localtuya/hon configurata"
  fi
else
  warn "core.config_entries non trovato"
fi
if [ -f "$HA_CONFIG/.storage/core.entity_registry" ]; then
  if jq -e '.data.entities[]? | select(.platform == "flux_led" or .platform == "localtuya" or .platform == "hon")' "$HA_CONFIG/.storage/core.entity_registry" >/dev/null 2>&1; then
    bad "entità di integrazioni dispositivo personali nel entity registry"
  elif grep -qiE 'bf9a164a03d4241328i2c4|bhotthor|addressable_v2' "$HA_CONFIG/.storage/core.entity_registry"; then
    bad "identificativi dispositivo personali nel entity registry"
  else
    ok "entity registry senza integrazioni/identificativi personali del kit"
  fi
fi
if [ -f "$HA_CONFIG/.storage/core.device_registry" ]; then
  if jq -e '.data.devices[]? | select(any(.identifiers[]?; .[0] == "flux_led" or .[0] == "localtuya" or .[0] == "hon"))' "$HA_CONFIG/.storage/core.device_registry" >/dev/null 2>&1; then
    bad "dispositivi di integrazioni personali nel device registry"
  else
    ok "device registry senza dispositivi di integrazioni personali"
  fi
  if jq -e '.data.deleted_devices[]? | select(any(.identifiers[]?; .[0] == "flux_led" or .[0] == "localtuya" or .[0] == "hon"))' "$HA_CONFIG/.storage/core.device_registry" >/dev/null 2>&1; then
    bad "residui di dispositivi personali (deleted_devices) nel device registry"
  else
    ok "nessun residuo di dispositivi personali in deleted_devices"
  fi
fi
for f in "$HA_CONFIG/configuration.yaml" "$HA_CONFIG/automations.yaml" "$HA_CONFIG/.storage/core.config_entries"; do
  [ -f "$f" ] && hasnot "$f" "$BAD_CDP" "nessun helper di auto-login in $(basename "$f")"
done

section "5. File persistiti dell'add-on kiosk"
if [ -n "$APP_SLUG" ]; then
  AD="$HA_CONFIG/../app_configs/$APP_SLUG"
  [ -d "$AD" ] || AD="/app_configs/$APP_SLUG"
  for f in kiosk_button.py kiosk_keyboard.sh kiosk_repaint.py libgdk_unsandboxed.so modules/input/evdev_drv.so; do
    if [ -f "$AD/$f" ]; then ok "presente $f"; else bad "mancante $f"; fi
  done
  if [ -f "$AD/kiosk_keyboard.log" ] && grep -q 'onboard warm ready' "$AD/kiosk_keyboard.log"; then
    ok "Onboard pronto (log: onboard warm ready)"
  else
    warn "log Onboard 'onboard warm ready' non trovato in $AD/kiosk_keyboard.log"
  fi
  if [ -f "$AD/kiosk_button.log" ] && grep -q 'started at' "$AD/kiosk_button.log"; then
    ok "pulsante flottante avviato (log: started at)"
  else
    warn "log pulsante flottante non trovato in $AD/kiosk_button.log"
  fi
fi

section "6. Servizi HTTP e kiosk"
for path in "/" "/kiosk-main/home" "/local/kiosk-touch-slider.js?v=13"; do
  CODE="$(curl -sS --max-time 6 -o /dev/null -w '%{http_code}' "http://$ARK_HOST$path" 2>/dev/null || echo 000)"
  [ "$CODE" = "200" ] && ok "HTTP $path -> 200" || bad "HTTP $path -> $CODE"
done
ONB="$(curl -sS --max-time 6 -o /dev/null -w '%{http_code}' "http://$ARK_HOST/api/onboarding" 2>/dev/null || echo 000)"
[ "$ONB" = "404" ] && ok "onboarding completato (api onboarding 404)" || warn "api onboarding status: $ONB"

if [ -n "$APP_SLUG" ]; then
  LOGS="$(ha apps logs "$APP_SLUG" 2>/dev/null | tail -n 200)"
  if printf '%s' "$LOGS" | grep -q 'Launching chromium browser'; then ok "Chromium avviato dall'add-on"; else bad "log 'Launching chromium browser' assente"; fi
  if printf '%s' "$LOGS" | grep -q 'Server started'; then ok "REST server kiosk avviato"; else warn "log REST server kiosk non trovato"; fi
  if printf '%s' "$LOGS" | grep -q 'Home Assistant is reachable'; then ok "wait_for_ha: Home Assistant raggiungibile prima di Chromium"; else warn "log wait_for_ha non trovato (potrebbe essere ruotato)"; fi
  if printf '%s' "$LOGS" | grep -q "$BAD_CDP"; then bad "riferimento a helper di auto-login nei log (immagine vecchia?)"; else ok "nessun helper di auto-login nei log"; fi
fi

printf '\n========================================\n'
printf 'SANITY CHECK: PASS=%d  FAIL=%d  WARN=%d\n' "$PASS" "$FAIL" "$WARN"
printf '========================================\n'
[ "$FAIL" -eq 0 ]
