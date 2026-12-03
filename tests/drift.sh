#!/usr/bin/env bash
#
# Drift guards for templates/AGENTS.md.tmpl: every {{PLACEHOLDER}} in it must be
# referenced in templates/commands/fill-agents.md (so /fill-agents can't silently miss a
# field), and examples/filled/AGENTS.md must keep the same sections.
#
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmpl="$root/templates/AGENTS.md.tmpl"
cmd="$root/templates/commands/fill-agents.md"

# Real fields only; {{PLACEHOLDER}} is the template's own how-to example, not a field.
placeholders="$(grep -oE '\{\{[A-Z_]+\}\}' "$tmpl" | sort -u | grep -vx '{{PLACEHOLDER}}')"
[ -n "$placeholders" ] || { echo "FAIL: no {{...}} placeholders found in $tmpl"; exit 1; }

missing=0
while IFS= read -r p; do
  grep -qF "$p" "$cmd" || { echo "MISSING: $p is in AGENTS.md.tmpl but not in fill-agents.md"; missing=1; }
done <<< "$placeholders"

[ "$missing" -eq 0 ] || { echo "FAIL: fill-agents.md is out of sync with AGENTS.md.tmpl"; exit 1; }
echo "OK: fill-agents.md covers all $(printf '%s\n' "$placeholders" | wc -l | tr -d ' ') placeholders"

# The worked example must keep the template's sections (minus the opt-in graphify one)
# and must not have an unfilled field.
example="$root/examples/filled/AGENTS.md"
headings() { awk '/^```/{fence=!fence; next} !fence && /^##/' "$1"; }   # skip fenced blocks
if ! diff <(headings "$tmpl" | grep -vi graphify) <(headings "$example") >/dev/null; then
  echo "FAIL: examples/filled/AGENTS.md sections differ from templates/AGENTS.md.tmpl"; exit 1
fi
if grep -qE '\{\{[A-Z_]+\}\}' "$example"; then
  echo "FAIL: examples/filled/AGENTS.md still has an unfilled {{PLACEHOLDER}}"; exit 1
fi
echo "OK: examples/filled/AGENTS.md matches the template's sections"

# The fixtures are files a published kit wrote into projects. The upgrade recognises such a
# file by its checksum, so each one must be in lib/legacy-sums.txt.
fx="$root/tests/fixtures/kit-39c24f2"
while IFS= read -r f; do
  line="sum $(cksum < "$fx/$f" | tr ' ' :) $f"
  grep -qxF "$line" "$root/lib/legacy-sums.txt" || { echo "FAIL: lib/legacy-sums.txt does not list: $line"; exit 1; }
done < <(cd "$fx" && find . -type f ! -name README.md | sed 's|^\./||' | sort)
echo "OK: lib/legacy-sums.txt knows the files of the published kit"
