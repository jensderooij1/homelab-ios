#!/usr/bin/env bash
# CI: writes Config/Private.xcconfig from the HOMELAB_CONFIG secret and checks that the secrets exist.
# Prints key names only, never values.
set -euo pipefail
cd "$(dirname "$0")/.."

fail=0
if [ -z "${HOMELAB_CONFIG:-}" ]; then
  echo "::error::Repository secret HOMELAB_CONFIG is missing or empty (format: Config/Private.example.xcconfig)"
  fail=1
fi
if [ -z "${DEMO_KEY:-}" ]; then
  echo "::error::Repository secret DEMO_KEY is missing or empty (needed to encrypt artifacts and decrypt fixtures)"
  fail=1
fi
[ $fail = 0 ] || exit 1

umask 077
printf '%s\n' "$HOMELAB_CONFIG" > Config/Private.xcconfig
for k in HOMELAB_BASE_URL HOMELAB_WEB_URL HOMELAB_AUTH_BASE HOMELAB_OAUTH_CLIENT_ID HOMELAB_OAUTH_ISSUER_SLUG \
         HOMELAB_URL_SCHEME HOMELAB_SSO_NAME HOMELAB_FLEET_CSRF HOMELAB_BANKS PRODUCT_BUNDLE_IDENTIFIER; do
  if ! grep -Eq "^[[:space:]]*$k[[:space:]]*=[[:space:]]*[^[:space:]]" Config/Private.xcconfig; then
    echo "::error::HOMELAB_CONFIG has no value for $k (see Config/Private.example.xcconfig)"
    fail=1
  fi
done
[ $fail = 0 ] || exit 1
echo "Config/Private.xcconfig written"
