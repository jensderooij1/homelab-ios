#!/usr/bin/env bash
# Symmetric encryption for everything private that passes through this public repository
# (demo fixtures, CI artifacts):
#   scripts/crypt.sh encrypt <in> <out>
#   scripts/crypt.sh decrypt <in> <out>
# Key: $DEMO_KEY, else the file $DEMO_KEY_FILE (default: ../homelab-ios-private/demo.key next to the repo).
# Scheme: openssl enc -aes-256-cbc -pbkdf2 -iter 200000 -salt -md sha256.
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"

if [ -z "${DEMO_KEY:-}" ]; then
  keyfile="${DEMO_KEY_FILE:-$repo/../homelab-ios-private/demo.key}"
  [ -r "$keyfile" ] || { echo "crypt.sh: DEMO_KEY is not set and no key file at $keyfile" >&2; exit 1; }
  DEMO_KEY=$(tr -d '\r\n' < "$keyfile")
fi
[ -n "$DEMO_KEY" ] || { echo "crypt.sh: empty DEMO_KEY" >&2; exit 1; }
export DEMO_KEY

# macOS ships LibreSSL; prefer OpenSSL 3 so both sides use the same implementation.
openssl=openssl
for c in /opt/homebrew/opt/openssl@3/bin/openssl /usr/local/opt/openssl@3/bin/openssl; do
  if [ -x "$c" ]; then openssl=$c; break; fi
done

args=(-aes-256-cbc -pbkdf2 -iter 200000 -md sha256 -pass env:DEMO_KEY)
case "${1:-}" in
  encrypt) "$openssl" enc "${args[@]}" -salt -in "$2" -out "$3" ;;
  decrypt) "$openssl" enc -d "${args[@]}" -in "$2" -out "$3" ;;
  *) echo "usage: $0 encrypt|decrypt <in> <out>" >&2; exit 2 ;;
esac
