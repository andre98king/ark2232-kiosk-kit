#!/usr/bin/env bash
# Verify that the kit contains no personal data / access credentials.
set -euo pipefail
cd "$(dirname "$0")/.."

fail=0
check_absent() {
  local label="$1"; shift
  if grep -RIlE --exclude-dir=.git --exclude-dir=.github --exclude=verify-kit.sh --exclude=sanity-check.sh "$@" . ; then
    echo "FAIL: found forbidden content ($label)" >&2
    fail=1
  else
    echo "OK: no $label"
  fi
}

# Stored Home Assistant credentials or auto-login helpers must not exist.
check_absent "ha_username/ha_password" -- 'ha_username|ha_password'
check_absent "cdp_auth/trusted_networks auto-login" -- 'cdp_auth|trusted_networks'
check_absent "GitHub/HA tokens" -- 'gho_[A-Za-z0-9]{10,}|ghp_[A-Za-z0-9]{10,}|eyJhbGciOiJIUzI1NiI'
check_absent "personal device/account identifiers" -- 'bhotthor|bf9a164a03d4241328i2c4|192\.168\.0\.(50|118)|cameretta|soggiorno|luce_principale'
check_absent "private key material" -- 'BEGIN (OPENSSH|RSA|EC|DSA) PRIVATE KEY'

if find . -path ./.git -prune -o \( -name '.storage' -o -name '*.db' -o -name '*.tar' -o -name '*.img' -o -name 'authorized_keys' \) -print | grep -q .; then
  echo "FAIL: forbidden database/archive/key files present" >&2
  fail=1
else
  echo "OK: no databases/archives/authorized_keys"
fi

exit "$fail"
