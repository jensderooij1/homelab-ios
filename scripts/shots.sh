#!/usr/bin/env bash
# Visual QA: haalt de screenshots van de CI-job "screenshots" op (zie ARCHITECTURE.md).
#
#   scripts/shots.sh            nieuwste screenshots-run van de huidige branch (wacht als hij nog loopt)
#   scripts/shots.sh --trigger [tab] [modes] [runner]  start eerst een nieuwe run (workflow_dispatch) op de huidige branch
#        tab = apps|servers|actual|marktspeur|gebruikers|settings|login|lab|widgets (leeg = alles), modes = light,dark,xxxl
#        runner = macos-15 (standaard, heeft Xcode 26) of macos-26 (vaak lange wachtrij)
#        VOORBEELD (zuinig): scripts/shots.sh --trigger servers light,dark   (~1/5 van een volledige run)
#   scripts/shots.sh <run-id>   specifieke run
#
# Resultaat: PNG's in /tmp/shots-<branch>/ (max 1400 px hoog, bekijk ze met de Read-tool).
# Het artifact is versleuteld (screenshots-enc); sleutel: zie scripts/crypt.sh.
# Schijf is krap: ruim de map op als je klaar bent (rm -rf /tmp/shots-<branch>).
set -euo pipefail
cd "$(dirname "$0")/.."

branch=$(git rev-parse --abbrev-ref HEAD)
workflow=build.yml
run_id=""

case "${1:-}" in
  --trigger)
    gh workflow run "$workflow" --ref "$branch" -f job=screenshots -f tab="${2:-}" -f modes="${3:-}" \
      -f runner="${4:-macos-15}" >/dev/null
    echo "Run gestart op $branch, even wachten tot hij zichtbaar is…" >&2
    sleep 8
    ;;
  "") ;;
  *) run_id=$1 ;;
esac

if [ -z "$run_id" ]; then
  # Nieuwste run op deze branch die een screenshots-job heeft (dispatch of push met [shots])
  for id in $(gh run list --workflow "$workflow" --branch "$branch" --limit 15 --json databaseId -q '.[].databaseId'); do
    if gh run view "$id" --json jobs -q '.jobs[] | select(.name=="screenshots") | select(.conclusion!="skipped") | .name' | grep -q screenshots; then
      run_id=$id
      break
    fi
  done
fi
[ -n "$run_id" ] || { echo "Geen screenshots-run gevonden op $branch (start er een met --trigger)." >&2; exit 1; }

echo "Run $run_id: https://github.com/$(gh repo view --json nameWithOwner -q .nameWithOwner)/actions/runs/$run_id" >&2
while :; do
  status=$(gh run view "$run_id" --json jobs -q '.jobs[] | select(.name=="screenshots") | .status')
  [ "$status" = "completed" ] && break
  echo "  screenshots-job: ${status:-wachten}…" >&2
  sleep 30
done
conclusion=$(gh run view "$run_id" --json jobs -q '.jobs[] | select(.name=="screenshots") | .conclusion')
echo "screenshots-job: $conclusion" >&2

out="/tmp/shots-${branch//\//-}"
rm -rf "$out"
mkdir -p "$out"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
gh run download "$run_id" --name screenshots-enc --dir "$tmp"
scripts/crypt.sh decrypt "$tmp/screenshots.enc" "$tmp/screenshots.zip"
python3 -m zipfile -e "$tmp/screenshots.zip" "$out"
ls -1 "$out"
echo "$(ls "$out"/*.png 2>/dev/null | wc -l) screenshots in $out ($(du -sh "$out" | cut -f1))" >&2
