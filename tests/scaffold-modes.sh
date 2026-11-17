#!/usr/bin/env bash
#
# Scaffold-mode tests: default (no graphify anywhere), --with-graphify, the
# OpenSpec init path (stubbed CLI), idempotent re-run, uninstall round-trip,
# and update.sh legacy cleanup. No network; openspec/uv are PATH stubs.
#
set -euo pipefail
KIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ok: $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL: $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1"; fi }

# Stub bin: a fake `openspec` that mimics init's documented on-disk effect.
STUB="$(mktemp -d)"
cat > "$STUB/openspec" <<'EOS'
#!/usr/bin/env bash
case "$1" in
  init)
    mkdir -p openspec/specs openspec/changes/archive .agents/skills/openspec-propose
    touch openspec/config.yaml
    tools="${3:-}"
    printf '%s\n' "${tools//,/$'\n'}" > .agents/skills/.openspec-target
    ;;
  version) echo "stub 0.0.0" ;;
esac
exit 0
EOS
chmod +x "$STUB/openspec"
export PATH="$STUB:$PATH"

scaffold() {  # scaffold <target> [env overrides via caller export]
  bash <<SH
set -euo pipefail
export ADK_ROOT="$KIT" TARGET_DIR="$1" CODEX_HOME="$1/.codex-home" \
  EN_CLAUDE=1 EN_CODEX=1 EN_COPILOT=1 \
  CLAUDE_MODEL=m CODEX_MODEL=m CODEX_REASONING=high PROJECT_NAME=demo \
  WANT_GRAPHIFY="${WANT_GRAPHIFY:-}" ADK_OPENSPEC_DONE="${ADK_OPENSPEC_DONE:-}" \
  GITIGNORE_GENERATED="${GITIGNORE_GENERATED:-}" ASSUME_YES=1
. "$KIT/lib/log.sh"; . "$KIT/lib/detect.sh"; . "$KIT/lib/prompt.sh"
. "$KIT/lib/idempotent.sh"; . "$KIT/lib/scaffold.sh"
scaffold_project >/dev/null 2>&1
SH
}

echo "=== A) default mode: zero graphify mentions in generated files ==="
T=$(mktemp -d)
WANT_GRAPHIFY="" ADK_OPENSPEC_DONE=1 scaffold "$T"
check "no graphify in AGENTS.md"            "! grep -qi graphify '$T/AGENTS.md'"
check "no graphify in CLAUDE.md"            "! grep -qi graphify '$T/CLAUDE.md'"
check "no graphify in any claude command"   "! grep -qril graphify '$T/.claude/commands/'"
check "no graphify in guides"               "! grep -qril graphify '$T/docs/guides/'"
check "no graphify-out in .gitignore"       "! grep -q 'graphify-out' '$T/.gitignore'"
check "no marker residue anywhere"          "! grep -rql 'adk:graphify' '$T'"
check "config says GRAPHIFY="               "grep -qx 'GRAPHIFY=' '$T/.ai-dev-kit-config'"
check "config says OPENSPEC=1"              "grep -qx 'OPENSPEC=1' '$T/.ai-dev-kit-config'"
check "openspec CI workflow written"        "[ -f '$T/.github/workflows/openspec-validate.yml' ]"
check "routing section present"             "grep -q 'OpenSpec change' '$T/AGENTS.md'"
check "10 claude commands"                  "[ \$(ls '$T/.claude/commands' | wc -l) -eq 10 ]"
check "no legacy command scaffolded"        "[ ! -f '$T/.claude/commands/prepare.md' ]"

echo "=== B) --with-graphify: section present, markers stripped ==="
T2=$(mktemp -d)
WANT_GRAPHIFY=1 ADK_OPENSPEC_DONE="" scaffold "$T2"
check "graphify section in AGENTS.md"       "grep -q 'graphify query' '$T2/AGENTS.md'"
check "graphify notes in CLAUDE.md"         "grep -q 'graphify update' '$T2/CLAUDE.md'"
check "graphify-out ignored"                "grep -q 'graphify-out/' '$T2/.gitignore'"
check "no marker residue"                   "! grep -rql 'adk:graphify' '$T2'"
check "config says GRAPHIFY=1"              "grep -qx 'GRAPHIFY=1' '$T2/.ai-dev-kit-config'"
check "no CI workflow without openspec"     "[ ! -f '$T2/.github/workflows/openspec-validate.yml' ]"

echo "=== C) idempotent re-run (default mode) ==="
WANT_GRAPHIFY="" ADK_OPENSPEC_DONE=1 scaffold "$T"
check "single gitignore block"              "[ \$(grep -c 'ai-dev-kit:gitignore' '$T/.gitignore') -eq 2 ]"
check "still 10 commands"                   "[ \$(ls '$T/.claude/commands' | wc -l) -eq 10 ]"

echo "=== D) upgrade path: existing graph flips config to enabled ==="
T3=$(mktemp -d)
mkdir -p "$T3/graphify-out"; echo '{}' > "$T3/graphify-out/graph.json"
WANT_GRAPHIFY="" ADK_OPENSPEC_DONE="" scaffold "$T3"
check "config upgraded to GRAPHIFY=1"       "grep -qx 'GRAPHIFY=1' '$T3/.ai-dev-kit-config'"
check "graphify-out stays ignored"          "grep -q 'graphify-out/' '$T3/.gitignore'"

echo "=== E) uninstall round-trip ==="
( cd "$T" && CODEX_HOME="$T/.codex-home" bash "$KIT/uninstall.sh" "$T" --yes >/dev/null 2>&1 )
check "AGENTS.md removed"                   "[ ! -f '$T/AGENTS.md' ]"
check "commands removed"                    "[ ! -d '$T/.claude/commands' ]"
check "config removed"                      "[ ! -f '$T/.ai-dev-kit-config' ]"
check "gitignore block removed"             "! grep -q 'ai-dev-kit:gitignore' '$T/.gitignore' 2>/dev/null"
check "CI workflow removed"                 "[ ! -f '$T/.github/workflows/openspec-validate.yml' ]"

echo "=== F) update.sh legacy cleanup ==="
T4=$(mktemp -d)
mkdir -p "$T4/.claude/commands" "$T4/.claude/agents" "$T4/docs"
echo x > "$T4/.claude/commands/research.md"
echo x > "$T4/.claude/commands/ship-report.md"
echo x > "$T4/.claude/agents/critic-rollback.md"
echo x > "$T4/docs/delivery-process.md"
CH4="$T4/.codex-home"; mkdir -p "$CH4/prompts"
printf 'body\n<!-- ai-dev-kit:command -->\n' > "$CH4/prompts/prepare.md"
printf 'user prompt, no marker\n' > "$CH4/prompts/execute.md"
( cd "$T4" && CODEX_HOME="$CH4" bash "$KIT/update.sh" "$T4" --yes >/dev/null 2>&1 )
check "legacy claude command removed"       "[ ! -f '$T4/.claude/commands/research.md' ]"
check "legacy ship-report removed"          "[ ! -f '$T4/.claude/commands/ship-report.md' ]"
check "legacy critic agent removed"         "[ ! -f '$T4/.claude/agents/critic-rollback.md' ]"
check "legacy process doc removed"          "[ ! -f '$T4/docs/delivery-process.md' ]"
check "marked codex prompt removed"         "[ ! -f '$CH4/prompts/prepare.md' ]"
check "user codex prompt kept"              "[ -f '$CH4/prompts/execute.md' ]"

rm -rf "$T" "$T2" "$T3" "$T4" "$STUB"
echo
echo "scaffold-modes: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
