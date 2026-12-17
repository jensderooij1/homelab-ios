#!/usr/bin/env bash
# Downloads the encrypted ipa of the newest successful build on main and decrypts it.
#   scripts/fetch-ipa.sh <output.ipa> [run-id]
# Key: see scripts/crypt.sh. Artifacts are kept for 3 days; push to main again for a fresh build.
set -euo pipefail
out=${1:?usage: scripts/fetch-ipa.sh <output.ipa> [run-id]}
case "$out" in /*) ;; *) out="$PWD/$out" ;; esac
cd "$(dirname "$0")/.."

run_id=${2:-}
if [ -z "$run_id" ]; then
  run_id=$(gh run list --workflow build.yml --branch main --status success --limit 1 --json databaseId -q '.[0].databaseId')
fi
[ -n "$run_id" ] || { echo "No successful build on main found." >&2; exit 1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
gh run download "$run_id" --name Homelab-ipa-enc --dir "$tmp"
scripts/crypt.sh decrypt "$tmp/Homelab.ipa.enc" "$out"
echo "run $run_id -> $out ($(du -h "$out" | cut -f1))"
