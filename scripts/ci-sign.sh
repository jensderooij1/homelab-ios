#!/usr/bin/env bash
# CI only: ad-hoc signs the unsigned app + widget extension with their entitlements
# (Config/*.entitlements, App Group = group.<app bundle id>), so the entitlements are embedded in
# the ipa. Sideload tools (SideStore/AltStore/Sideloadly) read them when they re-sign and register
# the App Group for both bundles. Prints nothing private.
#   scripts/ci-sign.sh Payload/Homelab.app
set -euo pipefail
app=${1:?usage: scripts/ci-sign.sh <Homelab.app>}
appex="$app/PlugIns/HomelabWidgets.appex"
[ -d "$appex" ] || { echo "::error::Widget extension ontbreekt in de app (PlugIns/HomelabWidgets.appex)"; exit 1; }

app_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for name in Homelab HomelabWidgets; do
  sed "s/\$(HOMELAB_APP_ID)/$app_id/g" "Config/$name.entitlements" > "$tmp/$name.entitlements"
  plutil -lint "$tmp/$name.entitlements" >/dev/null
done

# Eerst de extensie, dan de app (de app-handtekening dekt de extensie).
codesign --force --sign - --entitlements "$tmp/HomelabWidgets.entitlements" --generate-entitlement-der "$appex" >/dev/null 2>&1 \
  || { echo "::error::codesign van de extensie mislukt"; exit 1; }
codesign --force --sign - --entitlements "$tmp/Homelab.entitlements" --generate-entitlement-der "$app" >/dev/null 2>&1 \
  || { echo "::error::codesign van de app mislukt"; exit 1; }

# Controle zonder waarden te tonen
for b in "$app" "$appex"; do
  codesign -d --entitlements - --xml "$b" 2>/dev/null | grep -q "com.apple.security.application-groups" \
    || { echo "::error::Entitlements niet ingebed in $(basename "$b")"; exit 1; }
done
echo "ad-hoc ondertekend met App Group-entitlements: $(basename "$app"), $(basename "$appex")"
