#!/usr/bin/env bash
# Demo fixtures (Visual QA, see ARCHITECTURE.md) are recorded API responses and are only stored
# encrypted in git.
#   scripts/fixtures.sh decrypt   Fixtures/demo-fixtures.tar.gz.enc -> Homelab/Resources/DemoFixtures/ (gitignored)
#   scripts/fixtures.sh encrypt   Homelab/Resources/DemoFixtures/ -> Fixtures/demo-fixtures.tar.gz.enc
# Key: see scripts/crypt.sh. Never commit the decrypted folder.
set -euo pipefail
cd "$(dirname "$0")/.."
blob=Fixtures/demo-fixtures.tar.gz.enc
dir=Homelab/Resources/DemoFixtures
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT

case "${1:-}" in
  decrypt)
    scripts/crypt.sh decrypt "$blob" "$tmp"
    rm -rf "$dir"
    mkdir -p "$dir"
    tar -xzf "$tmp" -C "$dir"
    echo "$(find "$dir" -type f | wc -l | tr -d ' ') fixtures decrypted"
    ;;
  encrypt)
    [ -d "$dir" ] || { echo "$dir does not exist (run decrypt first)" >&2; exit 1; }
    tar -czf "$tmp" -C "$dir" .
    mkdir -p Fixtures
    scripts/crypt.sh encrypt "$tmp" "$blob"
    echo "encrypted -> $blob"
    ;;
  *) echo "usage: $0 decrypt|encrypt" >&2; exit 2 ;;
esac
