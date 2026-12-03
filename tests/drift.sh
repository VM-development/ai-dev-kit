#!/usr/bin/env bash
#
# Drift guards. For templates/AGENTS.md.tmpl: every {{PLACEHOLDER}} in it must be
# referenced in templates/commands/fill-agents.md (so /fill-agents can't silently miss a
# field), and examples/filled/AGENTS.md must keep the same sections. For the kit as a
# whole: the checksum list knows the published files, the retired flow is presented
# nowhere, and the docs name the OpenSpec version the kit pins.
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

# The fixtures hold files exactly as published kits left them. The upgrade recognises
# such a kit's untouched files by checksum, so every file in a fixture at a path the list
# covers must be in lib/legacy-sums.txt.
covered=0
for tgz in "$root"/tests/fixtures/*.tar.gz; do
  fx="$(mktemp -d)"; tar -xzf "$tgz" -C "$fx"
  while IFS= read -r f; do
    grep -q " $f\$" "$root/lib/legacy-sums.txt" || continue        # a path the list does not cover
    covered=$((covered + 1))
    line="sum $(cksum < "$fx/$f" | tr ' ' :) $f"
    grep -qxF "$line" "$root/lib/legacy-sums.txt" || { echo "FAIL: lib/legacy-sums.txt does not list: $line (${tgz##*/})"; rm -rf "$fx"; exit 1; }
  done < <(cd "$fx" && find . -type f | sed 's|^\./||' | sort)
  rm -rf "$fx"
done
[ "$covered" -ge 31 ] || { echo "FAIL: only $covered fixture files are at paths lib/legacy-sums.txt covers"; exit 1; }
echo "OK: lib/legacy-sums.txt knows the $covered files of published kits that this one refreshes or retires"

# A fixture archive is published with the kit: it must not name the account that packed
# it, in an owner field or in an extended header (tests/fixtures/README.md has the flags).
python3 - "$root"/tests/fixtures/*.tar.gz <<'PY' || { echo "FAIL: a fixture archive names its packer (owner or extended header)"; exit 1; }
import sys, tarfile
sys.exit(any(m.uname not in ("", "root") or m.gname not in ("", "root") or m.pax_headers
             for f in sys.argv[1:] for m in tarfile.open(f)))
PY
echo "OK: the fixture archives name no account"

# The flow this kit used to install must not come back into what it writes or says:
# OpenSpec's own skills writing the design and the plan, an approval file, ponytail as an
# always-on mode. Two files may name those things - the workflow, in the sentence that
# says the skills are not used, and setup.sh, where a removed flag is explained.
retired='APPROVED\.md|ponytail rules apply|/openspec-(propose|apply-change|archive-change|explore)|\$openspec-'
hits="$(grep -rnE "$retired" "$root" \
          --include='*.sh' --include='*.md' --include='*.tmpl' --include='*.py' --include='*.yml' \
          --include='*.yaml' --include='*.html' --include='*.txt' \
          --exclude-dir=.git --exclude-dir=tests --exclude-dir=graphify-out --exclude-dir=node_modules 2>/dev/null \
        | grep -vE "^$root/(templates/claude/CLAUDE\.workflow\.md\.tmpl|setup\.sh):" || true)"
if [ -n "$hits" ]; then
  echo "FAIL: the retired flow is still presented here:"; printf '%s\n' "$hits" | sed "s|^$root/|  |"; exit 1
fi
echo "OK: the retired flow (/openspec-* skills, an approval file, always-on ponytail) is presented nowhere"

# One OpenSpec version: where the docs name the default, it is the one the kit pins.
pin="$(bash -c ". '$root/lib/install_openspec.sh'; echo \"\$ADK_OPENSPEC_VERSION\"")"
for f in README.md docs/setup-from-zero.md docs/DESIGN.md; do
  grep -qF "$pin" "$root/$f" || { echo "FAIL: $f does not name the pinned OpenSpec version ($pin)"; exit 1; }
done
echo "OK: the docs name the pinned OpenSpec version ($pin)"
