#!/usr/bin/env bash
# ARK-2232 Kiosk Kit - post-onboarding bootstrap
#
# Run inside the standard Terminal & SSH add-on of a freshly onboarded HAOS
# installation (or on a test system).  It installs/refreshes the ARK-2232
# Chromium kiosk add-on and the small HA payload (rest_command, automation,
# YAML dashboard, slider JS).  It never creates or changes Home Assistant
# users/passwords and never adds device integrations.
#
# Usage:
#   bash bootstrap.sh [REPO_URL] [REF]
# or:
#   curl -fsSL https://raw.githubusercontent.com/<owner>/<repo>/main/provision/bootstrap.sh -o /tmp/bootstrap.sh
#   bash /tmp/bootstrap.sh https://github.com/<owner>/<repo> main

set -euo pipefail

log()  { printf '[ark2232-kiosk] %s\n' "$*"; }
die()  { printf '[ark2232-kiosk] ERROR: %s\n' "$*" >&2; exit 1; }

REPO_URL="${1:-${ARK_REPO_URL:-https://github.com/REPLACE_GITHUB_OWNER/ark2232-kiosk-kit}}"
REF="${2:-main}"
REPO_URL="${REPO_URL%/}"
REPO_URL="${REPO_URL%.git}"

case "$REPO_URL" in
  *REPLACE_GITHUB_OWNER*) die "Passa l'URL del repository come primo argomento: bash bootstrap.sh https://github.com/<owner>/<repo> main" ;;
  https://github.com/*/*) ;;
  *) die "URL repository non riconosciuto: $REPO_URL (atteso https://github.com/<owner>/<repo>)" ;;
esac

for cmd in ha curl tar jq; do
  command -v "$cmd" >/dev/null 2>&1 || die "Comando mancante: $cmd (esegui dentro il Terminal & SSH add-on di HAOS)"
done

HA_CONFIG="/homeassistant"
[ -d "$HA_CONFIG" ] || HA_CONFIG="/config"
[ -f "$HA_CONFIG/configuration.yaml" ] || die "configuration.yaml non trovato in $HA_CONFIG (HA e' gia' stato avviato/onboardato?)"

OWNER_REPO="${REPO_URL#https://github.com/}"
TARBALL_URL="${KIT_TARBALL_URL:-https://github.com/${OWNER_REPO}/archive/refs/heads/${REF}.tar.gz}"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
log "Scarico il kit da $TARBALL_URL"
curl -fsSL "$TARBALL_URL" -o "$WORK/kit.tar.gz" || die "Download del kit fallito"
tar -xzf "$WORK/kit.tar.gz" -C "$WORK"
KIT_DIR="$(find "$WORK" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
[ -n "$KIT_DIR" ] && [ -d "$KIT_DIR/payload" ] || die "Archivio del kit non valido"

# ---------------------------------------------------------------------------
# 1. Copy payload files
# ---------------------------------------------------------------------------
mkdir -p "$HA_CONFIG/www"
cp -f "$KIT_DIR/payload/www/kiosk-touch-slider.js" "$HA_CONFIG/www/kiosk-touch-slider.js"
cp -f "$KIT_DIR/payload/kiosk-dashboard.yaml" "$HA_CONFIG/kiosk-dashboard.yaml"
log "Copiati payload: www/kiosk-touch-slider.js, kiosk-dashboard.yaml"

# ---------------------------------------------------------------------------
# 2. configuration.yaml (idempotent append)
# ---------------------------------------------------------------------------
CFG="$HA_CONFIG/configuration.yaml"
CFG_BAK="$HA_CONFIG/configuration.yaml.pre-ark2232-kiosk.bak"
AUT="$HA_CONFIG/automations.yaml"
AUT_BAK="$HA_CONFIG/automations.yaml.pre-ark2232-kiosk.bak"

if ! grep -qF 'ark2232-kiosk-kit:begin' "$CFG"; then
  if grep -Eq '^[[:space:]]*rest_command:[[:space:]]*$' "$CFG" || grep -Eq '^[[:space:]]*lovelace:[[:space:]]*$' "$CFG"; then
    die "configuration.yaml contiene gia' rest_command o lovelace; integra manualmente payload/configuration.kiosk.yaml"
  fi
  [ -f "$CFG_BAK" ] || cp -f "$CFG" "$CFG_BAK"
  [ -f "$AUT" ] && { [ -f "$AUT_BAK" ] || cp -f "$AUT" "$AUT_BAK"; }
  printf '\n' >> "$CFG"
  cat "$KIT_DIR/payload/configuration.kiosk.yaml" >> "$CFG"
  log "Aggiunto blocco configurazione kiosk a configuration.yaml"
else
  log "configuration.yaml gia' configurato, salto"
fi

# ---------------------------------------------------------------------------
# 3. automations.yaml (idempotent)
# ---------------------------------------------------------------------------
if [ -f "$AUT" ] && grep -q 'id: kiosk_keyboard_ensure' "$AUT"; then
  log "automation kiosk gia' presente, salto"
else
  [ -f "$AUT" ] && { [ -f "$AUT_BAK" ] || cp -f "$AUT" "$AUT_BAK"; }
  trimmed="$(tr -d '[:space:]' < "$AUT" 2>/dev/null || true)"
  if [ -z "$trimmed" ] || [ "$trimmed" = "[]" ]; then
    cp -f "$KIT_DIR/payload/automations.kiosk.yaml" "$AUT"
  else
    printf '\n' >> "$AUT"
    cat "$KIT_DIR/payload/automations.kiosk.yaml" >> "$AUT"
  fi
  log "Aggiunta automation pulsante tastiera kiosk"
fi

# ---------------------------------------------------------------------------
# 4. Validate HA configuration
# ---------------------------------------------------------------------------
log "Verifica configurazione Home Assistant (ha core check)..."
if ! ha core check; then
  [ -f "$CFG_BAK" ] && cp -f "$CFG_BAK" "$CFG"
  [ -f "$AUT_BAK" ] && cp -f "$AUT_BAK" "$AUT"
  die "ha core check fallito: ripristinati configuration.yaml e automations.yaml"
fi

log "Riavvio Home Assistant Core per caricare dashboard/risorsa YAML..."
ha core restart >/dev/null 2>&1 || true

# ---------------------------------------------------------------------------
# 5. Add custom repository and install/start kiosk add-on
# ---------------------------------------------------------------------------
log "Aggiungo il repository add-on: $REPO_URL"
ha store add "$REPO_URL" >/dev/null 2>&1 || true
ha store reload >/dev/null 2>&1 || true

APP_SLUG=""
if [ -n "${SUPERVISOR_TOKEN:-}" ]; then
  APP_SLUG="$(curl -fsS -H "Authorization: Bearer $SUPERVISOR_TOKEN" http://supervisor/store/addons 2>/dev/null \
    | jq -r '.data.addons[]? | select(.name == "ARK-2232 Kiosk Chromium") | .slug' | head -n 1 || true)"
  if [ -z "$APP_SLUG" ]; then
    REPO_SLUG="$(curl -fsS -H "Authorization: Bearer $SUPERVISOR_TOKEN" http://supervisor/store/repositories 2>/dev/null \
      | jq -r --arg url "$REPO_URL" '.data[]? | select((.source // "") == $url) | .slug' | head -n 1 || true)"
    [ -n "$REPO_SLUG" ] && APP_SLUG="${REPO_SLUG}_haoskiosk"
  fi
fi
if [ -z "$APP_SLUG" ]; then
  APP_SLUG="$(ha apps --raw-json 2>/dev/null | jq -r '.data.addons[]? | select(.name == "ARK-2232 Kiosk Chromium") | .slug' | head -n 1 || true)"
fi
[ -n "$APP_SLUG" ] || die "Add-on 'ARK-2232 Kiosk Chromium' non trovato nel repository. Controlla repository.yaml/config.yaml e riprova."

if ha apps --raw-json 2>/dev/null | jq -e --arg slug "$APP_SLUG" '.data.addons[]? | select(.slug == $slug)' >/dev/null 2>&1; then
  log "Add-on gia' installato: $APP_SLUG"
else
  log "Installo add-on $APP_SLUG (pull immagine prebuilt)..."
  ha apps install "$APP_SLUG"
fi
log "Avvio add-on $APP_SLUG..."
ha apps start "$APP_SLUG" >/dev/null 2>&1 || true

log "Fatto! Il kiosk mostrera' il login di Home Assistant; accedi una volta con il tuo account (Keep me logged in)."
log "SSH add-on: ricordati di fermarlo/disabilitarlo al termine del debug."
