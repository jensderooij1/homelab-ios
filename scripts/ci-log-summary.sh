#!/usr/bin/env bash
# Prints the parts of an xcodebuild log needed to fix a build: Swift diagnostics (public source),
# generic errors without fixture/config details, and pass/fail summaries. The full log is never
# printed; on failure CI uploads it encrypted.
log=${1:?usage: $0 <xcodebuild.log>}
[ -f "$log" ] || { echo "no log"; exit 0; }
grep -E '\.swift:[0-9]+:[0-9]+: (error|warning):' "$log" \
  | sed -E 's#^.*/(Homelab|HomelabUITests)/#\1/#' | sort -u | head -150
grep -E '^(error|xcodebuild: error):' "$log" | grep -viE 'demo_|DemoFixtures|Private\.xcconfig|https?:' | sort -u | head -30
failed=$(grep -cE "Test Case .* failed" "$log" || true)
[ "${failed:-0}" = 0 ] || echo "failed test cases: $failed"
grep -oE '\*\* (BUILD|TEST) (SUCCEEDED|FAILED) \*\*' "$log" | sort -u
exit 0
