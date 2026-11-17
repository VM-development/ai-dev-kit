#!/usr/bin/env bash
#
# Process-hook tests: the OpenSpec approval gate (process-gate.py) and the
# red-build stop gate (process-stop.py), invoked exactly as Claude Code would
# (JSON on stdin, exit code 0=allow / 2=block).
#
set -euo pipefail
KIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GATE="$KIT/templates/claude/hooks/process-gate.py"
STOP="$KIT/templates/claude/hooks/process-stop.py"
PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ok: $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL: $1"; }

T=$(mktemp -d)
git -C "$T" init -q -b feat-x
git -C "$T" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
mkdir -p "$T/src"

gate() {  # gate <file_path> -> exit code
  printf '{"cwd":"%s","tool_input":{"file_path":"%s"}}' "$T" "$1" | python3 "$GATE" >/dev/null 2>&1
}
stopg() {  # stopg [extra-json-kv] -> exit code
  printf '{"cwd":"%s"%s}' "$T" "${1:-}" | python3 "$STOP" >/dev/null 2>&1
}

echo "=== process-gate.py ==="
if gate "$T/src/a.py"; then ok "inert without a change folder"; else fail "inert without a change folder"; fi

mkdir -p "$T/openspec/changes/feat-x"
if gate "$T/src/a.py"; then fail "blocks unapproved code edit"; else ok "blocks unapproved code edit"; fi
if gate "$T/openspec/changes/feat-x/design.md"; then ok "openspec/ stays editable"; else fail "openspec/ stays editable"; fi
if gate "$T/docs/notes.md"; then ok "docs/ stays editable"; else fail "docs/ stays editable"; fi
if ADK_PROCESS_OFF=1 python3 "$GATE" >/dev/null 2>&1 <<<"{\"cwd\":\"$T\",\"tool_input\":{\"file_path\":\"$T/src/a.py\"}}"; then
  ok "ADK_PROCESS_OFF=1 escape"; else fail "ADK_PROCESS_OFF=1 escape"; fi

touch "$T/openspec/changes/feat-x/APPROVED.md"
if gate "$T/src/a.py"; then ok "APPROVED.md unlocks edits"; else fail "APPROVED.md unlocks edits"; fi

git -C "$T" checkout -q -b other-branch
if gate "$T/src/a.py"; then ok "inert on a branch without a change"; else fail "inert on a branch without a change"; fi
git -C "$T" checkout -q feat-x

echo "=== process-stop.py ==="
if stopg; then ok "inert without state file"; else fail "inert without state file"; fi
echo '{"tests":"red"}' > "$T/openspec/changes/feat-x/.verify-state.json"
if stopg; then fail "blocks on red tests"; else ok "blocks on red tests"; fi
if stopg ',"stop_hook_active":true'; then ok "loop guard (stop_hook_active)"; else fail "loop guard (stop_hook_active)"; fi
echo '{"tests":"green"}' > "$T/openspec/changes/feat-x/.verify-state.json"
if stopg; then ok "passes on green tests"; else fail "passes on green tests"; fi
echo 'not json' > "$T/openspec/changes/feat-x/.verify-state.json"
if stopg; then ok "fails open on malformed state"; else fail "fails open on malformed state"; fi

rm -rf "$T"
echo
echo "process-hooks: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
