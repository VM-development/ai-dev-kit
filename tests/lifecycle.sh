#!/usr/bin/env bash
#
# Lifecycle tests: scaffold (default / --with-graphify / re-runs / conflicts / local
# mode), the OpenSpec and ponytail installers, update.sh, uninstall.sh, --dry-run, and
# setup.sh end to end.
#
# Hermetic: every external CLI the kit drives (claude, codex, copilot, openspec, brew,
# npm, uv, graphify) is a stub first on PATH that only records its call, and every
# script runs with HOME pointed inside its scratch project - so running this never
# installs, upgrades, or removes anything real, whatever is on your machine. No network.
#
set -euo pipefail
KIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
unset CLAUDE_CONFIG_DIR ADK_PONYTAIL_REPO NO_GRAPHIFY WANT_GRAPHIFY OPENSPEC_SKILLS_SCOPE || true
PASS=0; FAIL=0
ok()   { PASS=$((PASS+1)); echo "  ok: $1"; }
fail() { FAIL=$((FAIL+1)); echo "  FAIL: $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1"; fi }

# ---- stubs ----------------------------------------------------------------
STUB="$(mktemp -d)"; CALLS="$STUB/calls"; LOG="$STUB/setup.log"; : > "$CALLS"; export CALLS
stub() {  # stub <dir> <name> [bash line run before `exit 0`]
  printf '#!/usr/bin/env bash\necho "%s $*" >> "$CALLS"\n%s\nexit 0\n' "$2" "${3:-}" > "$1/$2"
  chmod +x "$1/$2"
}
for name in codex copilot uv graphify; do stub "$STUB" "$name"; done
# claude: `plugin list` prints whatever $STUB_CLAUDE_PLUGINS holds (nothing by default).
stub "$STUB" claude '[ "$1 $2" = "plugin list" ] && printf "%s\n" ${STUB_CLAUDE_PLUGINS:-}'
# brew / npm own an openspec install only when told to.
stub "$STUB" brew '[ "$1" = list ] && [ -z "${STUB_BREW_HAS_OPENSPEC:-}" ] && exit 1'
stub "$STUB" npm  '[ "$1" = ls ]   && [ -z "${STUB_NPM_HAS_OPENSPEC:-}" ]  && exit 1'
# openspec: records its call - with the skills scope it was given and whether its stdin
# is /dev/null (a heredoc or a pipe is not) - and mimics a project-scope init on disk.
cat > "$STUB/openspec" <<'EOS'
#!/usr/bin/env bash
src=other; [ /dev/stdin -ef /dev/null ] && src=devnull
echo "openspec $* [scope=${OPENSPEC_SKILLS_SCOPE:-unset} stdin=$src]" >> "$CALLS"
case "$1" in
  init)
    mkdir -p openspec/specs openspec/changes/archive .agents/skills/openspec-propose
    [ -f openspec/config.yaml ] || printf 'schema: spec-driven\n' > openspec/config.yaml
    printf '%s\n' "${3//,/$'\n'}" > .agents/skills/.openspec-target
    ;;
  version)   echo "OpenSpec 0.0.0 (${STUB_OPENSPEC_KIND:-standalone})" ;;
  --version) echo "0.0.0" ;;
esac
exit 0
EOS
chmod +x "$STUB/openspec"
# A Claude CLI from before `plugin install` existed, and one that refuses the install.
OLDCLI="$(mktemp -d)"; stub "$OLDCLI" claude '[ "$1 $2" = "plugin install" ] && exit 1'
REFUSE="$(mktemp -d)"; stub "$REFUSE" claude '[ "$1 $2 $3" = "plugin install ponytail@ponytail" ] && exit 1'
export PATH="$STUB:$PATH"
called() { grep -qF -- "$1" "$CALLS"; }

# kit <target> <command...> : run kit library functions against <target> (all agents on).
# OSPEC=1 stands in for a run where the kit's own `openspec init` created the skills.
kit() {
  local target="$1"; shift
  bash <<SH
set -euo pipefail
export ADK_ROOT="$KIT" TARGET_DIR="$target" CODEX_HOME="$target/.codex-home" HOME="$target/.home" \
  ADK_CLAUDE_PLUGINS_DIR="$target/.home/plugins" ADK_CLAUDE_SETTINGS="$target/.home/settings.json" \
  EN_CLAUDE="${EN_CLAUDE-1}" EN_CODEX="${EN_CODEX-1}" EN_COPILOT="${EN_COPILOT-1}" \
  CLAUDE_MODEL="${CLAUDE_MODEL:-m}" CODEX_MODEL="${CODEX_MODEL:-m}" CODEX_REASONING=high \
  PROJECT_NAME=demo ADK_PKG=none WANT_GRAPHIFY="${WANT_GRAPHIFY:-}" NO_GRAPHIFY="${NO_GRAPHIFY:-}" \
  WANT_HOOKS="${WANT_HOOKS:-}" \
  GITIGNORE_GENERATED="${GITIGNORE_GENERATED:-}" ON_CONFLICT="${ON_CONFLICT:-prompt}" \
  ADK_PONYTAIL_REPO="${ADK_PONYTAIL_REPO:-https://github.com/DietrichGebert/ponytail}" ASSUME_YES=1
mkdir -p "\$HOME"
for f in log detect prompt idempotent toolinfo install_openspec install_ponytail scaffold; do
  . "$KIT/lib/\$f.sh"
done
ADK_OPENSPEC_DONE="${OSPEC:-}"; ADK_OPENSPEC_OWNED="${OSPEC:-}"   # the lib resets both on load
export ADK_OPENSPEC_DONE ADK_OPENSPEC_OWNED
$* >/dev/null 2>&1
SH
}
scaffold()  { kit "$1" scaffold_project; }
# The three entry points, each with HOME inside the scratch project.
setup()     { local t="$1"; shift; ( cd "$t" && HOME="$t/.home" CODEX_HOME="$t/.codex-home" bash "$KIT/setup.sh" "$t" --yes "$@" >"$LOG" 2>&1 ); }
update()    { local t="$1"; shift; ( cd "$t" && HOME="$t/.home" CODEX_HOME="$t/.codex-home" bash "$KIT/update.sh" "$t" "$@" >"$LOG" 2>&1 ) || fail "update.sh $* exits 0"; }
uninstall() { local t="$1"; shift; ( cd "$t" && HOME="$t/.home" CODEX_HOME="$t/.codex-home" bash "$KIT/uninstall.sh" "$t" "$@" >"$LOG" 2>&1 ) || fail "uninstall.sh $* exits 0"; }
snapshot()  { ( cd "$1" && find . -path ./.home -prune -o -type f -exec cksum {} + | sort -k3 ); }
# What git would track in a project: no local kit state, backups, graph, or scratch homes.
committed() { ( cd "$1" && find . \( -path ./.home -o -path ./.codex-home -o -path ./graphify-out \) -prune -o \
                  -type f ! -name '.ai-dev-kit-*' ! -name '*.adk-bak' -exec cksum {} + | sort -k3 ); }
gitc()      { git -C "$1" -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -q -m init; }
ROOT="$(mktemp -d)"                          # every scratch project lives under here
newdir()    { mktemp -d "$ROOT/p.XXXXXX"; }

echo "=== A) default mode: zero graphify mentions in generated files ==="
T="$(newdir)"
OSPEC=1 scaffold "$T"
check "no graphify in AGENTS.md"            "! grep -qi graphify '$T/AGENTS.md'"
check "no graphify in CLAUDE.md"            "! grep -qi graphify '$T/CLAUDE.md'"
check "no graphify in any claude command"   "! grep -qril graphify '$T/.claude/commands/'"
check "no graphify in copilot prompts"      "! grep -qril graphify '$T/.github/prompts/'"
check "no graphify in codex prompts"        "! grep -qril graphify '$T/.codex-home/prompts/'"
check "no graphify in guides"               "! grep -qril graphify '$T/docs/guides/'"
check "no graphify-out in .gitignore"       "! grep -q 'graphify-out' '$T/.gitignore'"
check "no marker residue anywhere"          "! grep -rql 'adk:graphify' '$T'"
check "config says GRAPHIFY="               "grep -qx 'GRAPHIFY=' '$T/.ai-dev-kit-config'"
check "config says OPENSPEC=1"              "grep -qx 'OPENSPEC=1' '$T/.ai-dev-kit-config'"
check "openspec CI workflow written"        "[ -f '$T/.github/workflows/openspec-validate.yml' ]"
check "routing section present"             "grep -q 'OpenSpec change' '$T/AGENTS.md'"
check "10 claude commands"                  "[ \$(ls '$T/.claude/commands' | wc -l) -eq 10 ]"
check "10 copilot prompts"                  "[ \$(ls '$T/.github/prompts' | wc -l) -eq 10 ]"
check "10 codex prompts, marker-tagged"     "[ \$(grep -lx '<!-- ai-dev-kit:command -->' '$T'/.codex-home/prompts/*.md | wc -l) -eq 10 ]"
check "no legacy command scaffolded"        "[ ! -f '$T/.claude/commands/prepare.md' ]"
check "no unrendered setup tokens"          "! grep -rqE '@@(PROJECT_NAME|CLAUDE_MODEL|CODEX_MODEL|CODEX_REASONING|ADK_DATE)@@' '$T/AGENTS.md' '$T/.claude' '$T/.codex' '$T/.github'"
check "CLAUDE.md imports AGENTS.md"         "[ \"\$(head -n1 '$T/CLAUDE.md')\" = '@AGENTS.md' ]"
check "manifest lists only existing files"  "( while read -r f; do [ -e '$T'/\"\$f\" ] || exit 1; done < '$T/.ai-dev-kit-manifest' )"

echo "=== B) --with-graphify: section present, markers stripped ==="
T2="$(newdir)"
WANT_GRAPHIFY=1 scaffold "$T2"
check "graphify section in AGENTS.md"       "grep -q 'graphify query' '$T2/AGENTS.md'"
check "graphify notes in CLAUDE.md"         "grep -q 'graphify update' '$T2/CLAUDE.md'"
check "graphify-out ignored"                "grep -q 'graphify-out/' '$T2/.gitignore'"
check "no marker residue"                   "! grep -rql 'adk:graphify' '$T2'"
check "config says GRAPHIFY=1"              "grep -qx 'GRAPHIFY=1' '$T2/.ai-dev-kit-config'"
check "no CI workflow without openspec"     "[ ! -f '$T2/.github/workflows/openspec-validate.yml' ]"

echo "=== C) re-runs: nothing changes, and what you added to our files stays ==="
before="$(snapshot "$T")"
OSPEC=1 scaffold "$T"
check "re-run changes no file"              "[ \"\$before\" = \"\$(snapshot '$T')\" ]"
check "single gitignore block"              "[ \$(grep -c 'ai-dev-kit:gitignore' '$T/.gitignore') -eq 2 ]"
check "single claude-notes block"           "[ \$(grep -c 'ai-dev-kit:claude-notes' '$T/CLAUDE.md') -eq 2 ]"
scaffold "$T"                               # a run where openspec init did not happen
check "a failed re-init keeps OPENSPEC=1"   "grep -qx 'OPENSPEC=1' '$T/.ai-dev-kit-config'"
check "... and ownership of the CI workflow" "grep -qx '.github/workflows/openspec-validate.yml' '$T/.ai-dev-kit-manifest'"
python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d["permissions"]={"allow":["Bash(ls:*)"]}; json.dump(d,open(p,"w"),indent=2)' "$T/.claude/settings.json"
printf '\n[mcp_servers.mine]\ncommand = "x"\n' >> "$T/.codex/config.toml"
printf '      - run: make toolchain\n' >> "$T/.github/workflows/copilot-setup-steps.yml"
CLAUDE_MODEL=m2 CODEX_MODEL=g2 OSPEC=1 scaffold "$T"
check "settings.json: your keys kept, model refreshed" "grep -q 'Bash(ls' '$T/.claude/settings.json' && grep -q '\"model\": \"m2\"' '$T/.claude/settings.json'"
check "config.toml: your block kept, model refreshed"  "grep -q 'mcp_servers.mine' '$T/.codex/config.toml' && grep -qx 'model = \"g2\"' '$T/.codex/config.toml'"
check "copilot-setup-steps.yml: your steps kept"       "grep -q 'make toolchain' '$T/.github/workflows/copilot-setup-steps.yml'"

echo "=== C2) a file of ours that you changed is yours from then on ==="
TE="$(newdir)"; scaffold "$TE"
echo 'our team rule' >> "$TE/docs/guides/test-a-feature.md"
echo 'our team rule' >> "$TE/.claude/commands/review-fresh.md"
echo 'our project overview' >> "$TE/AGENTS.md"
WANT_GRAPHIFY=1 scaffold "$TE"              # a run that renders every command differently
check "an edited guide is kept"             "grep -q 'our team rule' '$TE/docs/guides/test-a-feature.md'"
check "an edited command is kept as it was" "grep -q 'our team rule' '$TE/.claude/commands/review-fresh.md' && ! grep -qi graphify '$TE/.claude/commands/review-fresh.md'"
check "untouched files are still refreshed" "grep -qi graphify '$TE/.claude/commands/fill-agents.md'"
check "an edited file stays the kit's to remove or ignore" "grep -qx 'docs/guides/test-a-feature.md' '$TE/.ai-dev-kit-manifest'"
scaffold "$TE"
check "... and is still kept on the run after" "grep -q 'our team rule' '$TE/docs/guides/test-a-feature.md' && grep -q 'our team rule' '$TE/.claude/commands/review-fresh.md'"
ON_CONFLICT=backup scaffold "$TE"
check "--on-conflict=backup takes the kit's version back, with a backup" "! grep -q 'our team rule' '$TE/.claude/commands/review-fresh.md' && grep -q 'our team rule' '$TE/.claude/commands/review-fresh.md.adk-bak'"
rm -f "$TE/.claude/commands/review-fresh.md.adk-bak"; echo 'our team rule' >> "$TE/.claude/commands/review-fresh.md"
uninstall "$TE" --yes
check "uninstall keeps the files you edited" "grep -q 'our team rule' '$TE/docs/guides/test-a-feature.md' && grep -q 'our team rule' '$TE/.claude/commands/review-fresh.md' && grep -q 'our project overview' '$TE/AGENTS.md'"
check "... and removes the ones you left alone" "[ ! -e '$TE/.claude/commands/fill-agents.md' ] && [ ! -e '$TE/docs/guides/develop-a-feature.md' ]"

echo "=== D) graphify stays on where it was on, with or without the flag ==="
T3="$(newdir)"
mkdir -p "$T3/graphify-out"; echo '{}' > "$T3/graphify-out/graph.json"
scaffold "$T3"
check "existing graph: config GRAPHIFY=1"   "grep -qx 'GRAPHIFY=1' '$T3/.ai-dev-kit-config'"
check "existing graph: files rendered with it" "grep -q 'graphify update' '$T3/CLAUDE.md' && grep -qril graphify '$T3/.claude/commands/'"
check "existing graph: graphify-out ignored" "grep -q 'graphify-out/' '$T3/.gitignore'"
before="$(snapshot "$T2")"
scaffold "$T2"                              # enabled earlier, no graph yet, no flag now
check "enabled earlier: a flagless re-run changes nothing" "[ \"\$before\" = \"\$(snapshot '$T2')\" ]"
T2c="$(newdir)"; cp -R "$T2/." "$T2c/"; rm -f "$T2c"/.ai-dev-kit-*    # a teammate's fresh clone
before="$(committed "$T2c")"
scaffold "$T2c"
check "teammate clone: graphify detected"   "grep -qx 'GRAPHIFY=1' '$T2c/.ai-dev-kit-config'"
check "teammate clone: committed files untouched" "[ \"\$before\" = \"\$(committed '$T2c')\" ]"
NO_GRAPHIFY=1 scaffold "$T2c"
check "--no-graphify turns it off"          "grep -qx 'GRAPHIFY=' '$T2c/.ai-dev-kit-config' && ! grep -q graphify-out '$T2c/.gitignore' && ! grep -qi graphify '$T2c/CLAUDE.md'"

echo "=== E) uninstall round-trip ==="
uninstall "$T" --yes
check "AGENTS.md removed"                   "[ ! -f '$T/AGENTS.md' ]"
check "commands removed"                    "[ ! -d '$T/.claude/commands' ]"
check "config removed"                      "[ ! -f '$T/.ai-dev-kit-config' ]"
check "gitignore block removed"             "! grep -q 'ai-dev-kit:gitignore' '$T/.gitignore' 2>/dev/null"
check "CI workflow removed"                 "[ ! -f '$T/.github/workflows/openspec-validate.yml' ]"
check "codex prompts removed"               "[ -z \"\$(ls '$T/.codex-home/prompts' 2>/dev/null)\" ]"

echo "=== F) update.sh legacy cleanup ==="
T4="$(newdir)"
mkdir -p "$T4/.claude/commands" "$T4/.claude/agents" "$T4/docs" "$T4/graphify-out"
echo x > "$T4/.claude/commands/research.md"
echo x > "$T4/.claude/commands/ship-report.md"
echo x > "$T4/.claude/agents/critic-rollback.md"
echo x > "$T4/docs/delivery-process.md"
printf '{"mcpServers":{"grep":{"type":"http","url":"https://x"},"mine":{"type":"http","url":"https://y"}}}\n' > "$T4/.mcp.json"
printf '.mcp.json|mcpServers|grep\n' > "$T4/.ai-dev-kit-mcp"
printf 'GRAPHIFY=\nOPENSPEC=\n' > "$T4/.ai-dev-kit-config"; echo '{}' > "$T4/graphify-out/graph.json"
CH4="$T4/.codex-home"; mkdir -p "$CH4/prompts"
printf 'body\n<!-- ai-dev-kit:command -->\n' > "$CH4/prompts/prepare.md"
printf 'user prompt, no marker\n' > "$CH4/prompts/execute.md"
update "$T4" --yes; update "$T4" --yes
check "legacy claude command removed"       "[ ! -f '$T4/.claude/commands/research.md' ]"
check "legacy ship-report removed"          "[ ! -f '$T4/.claude/commands/ship-report.md' ]"
check "legacy critic agent removed"         "[ ! -f '$T4/.claude/agents/critic-rollback.md' ]"
check "legacy process doc removed"          "[ ! -f '$T4/docs/delivery-process.md' ]"
check "marked codex prompt removed"         "[ ! -f '$CH4/prompts/prepare.md' ]"
check "user codex prompt kept"              "[ -f '$CH4/prompts/execute.md' ]"
check "kit MCP entry removed"               "! grep -q '\"grep\"' '$T4/.mcp.json'"
check "user MCP entry kept"                 "grep -q '\"mine\"' '$T4/.mcp.json'"
check "MCP ledger removed"                  "[ ! -f '$T4/.ai-dev-kit-mcp' ]"
check "a hand-built graph is recorded once" "[ \"\$(grep '^GRAPHIFY=' '$T4/.ai-dev-kit-config')\" = 'GRAPHIFY=1' ]"

echo "=== G) OpenSpec installer: project-scope init, no terminal, recorded once ==="
T5="$(newdir)"; : > "$CALLS"
kit "$T5" install_openspec
check "init gets the enabled tools"         "called 'openspec init --tools claude,codex,github-copilot'"
check "init keeps skills in the project"    "grep -F 'openspec init' '$CALLS' | grep -q 'scope=project'"
check "init is detached from the terminal"  "grep -F 'openspec init' '$CALLS' | grep -q 'stdin=devnull'"
check "skillsScope recorded"                "grep -qx 'skillsScope: project' '$T5/openspec/config.yaml'"
kit "$T5" install_openspec
check "skillsScope recorded only once"      "[ \$(grep -c '^skillsScope:' '$T5/openspec/config.yaml') -eq 1 ]"
T5b="$(newdir)"; : > "$CALLS"
EN_CODEX="" EN_COPILOT="" kit "$T5b" install_openspec
check "tool list follows enabled agents"    "called 'openspec init --tools claude [' "

echo "=== H) update.sh: upgrades by install method, never prompts ==="
: > "$CALLS"
STUB_CLAUDE_PLUGINS="superpowers@claude-plugins-official ponytail@ponytail" update "$T5" --yes
check "standalone copy self-upgrades"       "called 'openspec install'"
check "project skills refreshed"            "called 'openspec update'"
check "openspec update is detached from the terminal" "grep -F 'openspec update' '$CALLS' | grep -q 'stdin=devnull'"
check "superpowers updated from its marketplace" "called 'claude plugin update superpowers@claude-plugins-official'"
check "ponytail plugin updated"             "called 'claude plugin update ponytail@ponytail'"
: > "$CALLS"; STUB_OPENSPEC_KIND=Homebrew STUB_BREW_HAS_OPENSPEC=1 update "$T5" --yes
check "Homebrew copy: brew upgrade, not switched" "called 'brew upgrade openspec' && ! called 'openspec install'"
: > "$CALLS"; STUB_OPENSPEC_KIND="npm, global" STUB_NPM_HAS_OPENSPEC=1 update "$T5" --yes
check "npm copy: npm install -g, not switched" "called 'npm install -g @fission-ai/openspec@latest' && ! called 'openspec install' && ! called 'brew upgrade'"
: > "$CALLS"; STUB_OPENSPEC_KIND="pnpm, global" update "$T5" --yes
check "unknown install method: left alone"  "! grep -qE 'openspec install|brew upgrade|npm install' '$CALLS'"
: > "$CALLS"; before="$(snapshot "$T5")"
STUB_CLAUDE_PLUGINS="ponytail@ponytail" update "$T5" --dry-run
check "update --dry-run upgrades nothing"   "! grep -qE 'install|upgrade|update' '$CALLS'"
check "update --dry-run changes no file"    "[ \"\$before\" = \"\$(snapshot '$T5')\" ]"

echo "=== I) ponytail installer ==="
T6="$(newdir)"; : > "$CALLS"
kit "$T6" install_ponytail
check "claude: marketplace added"           "called 'claude plugin marketplace add DietrichGebert/ponytail'"
check "claude: plugin installed via CLI"    "called 'claude plugin install ponytail@ponytail'"
check "CLI path writes no registry files"   "[ ! -e '$T6/.home/plugins/installed_plugins.json' ]"
check "codex: plugin add"                   "called 'codex plugin add ponytail@ponytail'"
check "copilot CLI: plugin install"         "called 'copilot plugin install ponytail@ponytail'"
# A plugin source on disk, so the file-level path needs no network.
SRC="$(newdir)"; mkdir -p "$SRC/.claude-plugin" "$SRC/skills"
printf '{"name":"ponytail","version":"9.9.9"}\n' > "$SRC/.claude-plugin/plugin.json"
git -C "$SRC" init -q && git -C "$SRC" add -A && gitc "$SRC"
T6r="$(newdir)"; : > "$CALLS"
( PATH="$REFUSE:$PATH" ADK_PONYTAIL_REPO="$SRC" EN_CODEX="" EN_COPILOT="" kit "$T6r" install_ponytail )
check "a refused install is not worked around" "called 'claude plugin install ponytail@ponytail' && [ ! -e '$T6r/.home/plugins/installed_plugins.json' ] && [ ! -d '$T6r/.home/plugins/cache' ]"
T7="$(newdir)"; mkdir -p "$T7/.home"; printf '{"model":"mine"}\n' > "$T7/.home/settings.json"
( PATH="$OLDCLI:$PATH" ADK_PONYTAIL_REPO="$SRC" EN_CODEX="" EN_COPILOT="" kit "$T7" install_ponytail )
P7="$T7/.home/plugins"
check "no plugin CLI: cache copy without .git" "[ -f '$P7/cache/ponytail/ponytail/9.9.9/.claude-plugin/plugin.json' ] && [ ! -e '$P7/cache/ponytail/ponytail/9.9.9/.git' ]"
check "no plugin CLI: registry entry (format v2)" "python3 -c \"import json;d=json.load(open('$P7/installed_plugins.json'));assert d['version']==2 and d['plugins']['ponytail@ponytail'][0]['version']=='9.9.9'\""
check "no plugin CLI: plugin enabled"       "python3 -c \"import json;assert json.load(open('$T7/.home/settings.json'))['enabledPlugins']['ponytail@ponytail'] is True\""
check "no plugin CLI: your settings kept + backed up" "grep -q '\"model\": \"mine\"' '$T7/.home/settings.json' && [ -f '$T7/.home/settings.json.adk-bak' ]"
: > "$CALLS"; kit "$T7" install_ponytail
check "already registered: nothing is re-run" "! grep -q '^claude ' '$CALLS'"
T8="$(newdir)"; mkdir -p "$T8/.home/plugins"; printf '{"version":3,"plugins":{}}\n' > "$T8/.home/plugins/installed_plugins.json"
( PATH="$OLDCLI:$PATH" ADK_PONYTAIL_REPO="$SRC" EN_CODEX="" EN_COPILOT="" kit "$T8" install_ponytail )
check "unknown registry format untouched"   "[ \"\$(cat '$T8/.home/plugins/installed_plugins.json')\" = '{\"version\":3,\"plugins\":{}}' ] && [ ! -d '$T8/.home/plugins/cache' ]"
T8b="$(newdir)"; mkdir -p "$T8b/.home"; printf '{ this is not json\n' > "$T8b/.home/settings.json"
( PATH="$OLDCLI:$PATH" ADK_PONYTAIL_REPO="$SRC" EN_CODEX="" EN_COPILOT="" kit "$T8b" install_ponytail )
check "unparsable settings.json left alone, nothing half-installed" "[ \"\$(cat '$T8b/.home/settings.json')\" = '{ this is not json' ] && [ ! -e '$T8b/.home/plugins/installed_plugins.json' ] && [ ! -d '$T8b/.home/plugins/cache/ponytail/ponytail/9.9.9' ]"
BAD="$(newdir)"; mkdir -p "$BAD/.claude-plugin"
printf '{"name":"ponytail","version":"../../../escaped"}\n' > "$BAD/.claude-plugin/plugin.json"
git -C "$BAD" init -q && git -C "$BAD" add -A && gitc "$BAD"
T8c="$(newdir)"
( PATH="$OLDCLI:$PATH" ADK_PONYTAIL_REPO="$BAD" EN_CODEX="" EN_COPILOT="" kit "$T8c" install_ponytail )
check "a version that is not a plain name is rejected" "[ ! -e '$T8c/.home/plugins/installed_plugins.json' ] && [ -z \"\$(find '$T8c' -name escaped)\" ]"

echo "=== J) files you already have: --yes keeps them and never claims them ==="
T9="$(newdir)"; mkdir -p "$T9/.claude/commands" "$T9/docs/guides"
printf '{"mine":true}\n' > "$T9/.claude/settings.json"
printf 'my agents file\n' > "$T9/AGENTS.md"
printf 'my claude notes\n' > "$T9/CLAUDE.md"
printf 'my guide\n' > "$T9/docs/guides/develop-a-feature.md"
printf 'my command\n' > "$T9/.claude/commands/pr-review.md"
printf 'node_modules/\n' > "$T9/.gitignore"; chmod 664 "$T9/.gitignore" "$T9/CLAUDE.md"
scaffold "$T9"
check "your files keep their permissions"   "[ \"\$(ls -l '$T9/.gitignore' | cut -c1-10)\" = '-rw-rw-r--' ] && [ \"\$(ls -l '$T9/CLAUDE.md' | cut -c1-10)\" = '-rw-rw-r--' ]"
check "generated files are not owner-only"  "[ \"\$(ls -l '$T9/.claude/commands/deep-test.md' | cut -c5-10)\" = \"\$(ls -l '$T9/AGENTS.md' | cut -c5-10)\" ]"
check "existing AGENTS.md never overwritten" "[ \"\$(cat '$T9/AGENTS.md')\" = 'my agents file' ]"
check "--yes keeps a guide you already have" "[ \"\$(cat '$T9/docs/guides/develop-a-feature.md')\" = 'my guide' ]"
check "--yes keeps a command you already have" "[ \"\$(cat '$T9/.claude/commands/pr-review.md')\" = 'my command' ]"
check "--yes keeps your settings.json"      "[ \"\$(cat '$T9/.claude/settings.json')\" = '{\"mine\":true}' ]"
check "nothing is backed up when nothing is replaced" "[ -z \"\$(find '$T9' -name '*.adk-bak' ! -name 'CLAUDE.md.adk-bak')\" ]"
check "kept files are not claimed in the manifest" "! grep -qxE 'AGENTS\\.md|docs/guides/develop-a-feature\\.md|\\.claude/commands/pr-review\\.md|\\.claude/settings\\.json' '$T9/.ai-dev-kit-manifest'"
check "the files next to them are still written" "[ -f '$T9/docs/guides/test-a-feature.md' ] && [ -f '$T9/.claude/commands/deep-test.md' ]"
check "CLAUDE.md merged, not replaced"      "[ \"\$(head -n1 '$T9/CLAUDE.md')\" = '@AGENTS.md' ] && grep -q 'my claude notes' '$T9/CLAUDE.md'"
before="$(snapshot "$T9")"; scaffold "$T9"
check "a second run changes nothing there"  "[ \"\$before\" = \"\$(snapshot '$T9')\" ]"
uninstall "$T9" --yes
check "uninstall leaves the files it never owned" "[ \"\$(cat '$T9/docs/guides/develop-a-feature.md')\" = 'my guide' ] && [ \"\$(cat '$T9/.claude/commands/pr-review.md')\" = 'my command' ] && [ \"\$(cat '$T9/.claude/settings.json')\" = '{\"mine\":true}' ]"
check "uninstall keeps your CLAUDE.md text" "[ \"\$(cat '$T9/CLAUDE.md')\" = 'my claude notes' ]"
check "... and its permissions, and your .gitignore" "[ \"\$(ls -l '$T9/CLAUDE.md' | cut -c1-10)\" = '-rw-rw-r--' ] && [ \"\$(cat '$T9/.gitignore')\" = 'node_modules/' ]"
check "uninstall keeps your AGENTS.md"      "[ \"\$(cat '$T9/AGENTS.md')\" = 'my agents file' ]"
T9b="$(newdir)"; printf 'my agents file\n' > "$T9b/AGENTS.md"; ln -s AGENTS.md "$T9b/CLAUDE.md"
scaffold "$T9b"
check "a symlinked CLAUDE.md is left alone" "[ -L '$T9b/CLAUDE.md' ] && [ \"\$(cat '$T9b/AGENTS.md')\" = 'my agents file' ]"
T10="$(newdir)"; mkdir -p "$T10/docs/guides"; printf 'my guide\n' > "$T10/docs/guides/develop-a-feature.md"
ON_CONFLICT=backup scaffold "$T10"
check "--on-conflict=backup replaces a file and keeps a backup" "[ \"\$(cat '$T10/docs/guides/develop-a-feature.md.adk-bak')\" = 'my guide' ] && [ \"\$(cat '$T10/docs/guides/develop-a-feature.md')\" != 'my guide' ] && grep -qx 'docs/guides/develop-a-feature.md' '$T10/.ai-dev-kit-manifest'"
uninstall "$T10" --yes
check "uninstall restores what was backed up" "[ \"\$(cat '$T10/docs/guides/develop-a-feature.md')\" = 'my guide' ] && [ ! -e '$T10/docs/guides/develop-a-feature.md.adk-bak' ]"

echo "=== K) uninstall removes only what the kit put there ==="
T11="$(newdir)"; : > "$CALLS"
kit "$T11" install_openspec
GITIGNORE_GENERATED=1 OSPEC=1 scaffold "$T11"
check "--gitignore: generated files are ignored" "grep -qx '/AGENTS.md' '$T11/.gitignore' && grep -qx '/.claude/settings.json' '$T11/.gitignore'"
echo 'spec' > "$T11/openspec/specs/mine.md"
uninstall "$T11" --yes
check "skills the kit installed are removed" "[ ! -e '$T11/.agents' ]"
check "openspec/ is never touched"          "[ -f '$T11/openspec/specs/mine.md' ] && [ -f '$T11/openspec/config.yaml' ]"
T11b="$(newdir)"; mkdir -p "$T11b/.agents/skills/openspec-propose"; echo mine > "$T11b/.agents/skills/openspec-propose/SKILL.md"
setup "$T11b" --agents=claude --no-superpowers --no-ponytail
check "skills that were already there are not claimed" "grep -qx 'OPENSPEC=' '$T11b/.ai-dev-kit-config'"
uninstall "$T11b" --yes
check "... and survive an uninstall"        "[ \"\$(cat '$T11b/.agents/skills/openspec-propose/SKILL.md')\" = mine ]"
T11c="$(newdir)"; mkdir -p "$T11c/graphify-out"; echo '{}' > "$T11c/graphify-out/graph.json"
WANT_GRAPHIFY=1 scaffold "$T11c"; uninstall "$T11c" --yes
check "the graph is kept by default"        "[ -f '$T11c/graphify-out/graph.json' ]"
WANT_GRAPHIFY=1 scaffold "$T11c"; uninstall "$T11c" --yes --with-graphify
check "--with-graphify removes it"          "[ ! -e '$T11c/graphify-out' ]"
T11d="$(newdir)"; mkdir -p "$T11d/graphify-out"; echo '{}' > "$T11d/graphify-out/graph.json"
git -C "$T11d" init -q && git -C "$T11d" add -f graphify-out && gitc "$T11d"
WANT_GRAPHIFY=1 scaffold "$T11d"; uninstall "$T11d" --yes --with-graphify
check "... unless it is tracked in git"     "[ -f '$T11d/graphify-out/graph.json' ]"

echo "=== L) Claude hooks: merged beside yours, kept across re-runs, removed cleanly ==="
T13="$(newdir)"; mkdir -p "$T13/.claude"
printf '{"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"my-own-hook.sh"}]}]}}\n' > "$T13/.claude/settings.json"
WANT_HOOKS=1 scaffold "$T13"
S13="$T13/.claude/settings.json"
check "the 2 guardrail scripts are installed" "[ \"\$(ls '$T13/.claude/hooks' | tr '\n' ' ')\" = 'guard-bash.py guard-paths.py ' ]"
check "both guardrail hooks are wired"      "grep -q guard-bash.py '$S13' && grep -q guard-paths.py '$S13'"
check "your own hook is preserved"          "grep -q my-own-hook.sh '$S13'"
scaffold "$T13"
check "re-run without the flag keeps ownership" "grep -qx '.claude/hooks/guard-bash.py' '$T13/.ai-dev-kit-manifest'"
uninstall "$T13" --yes
check "uninstall removes the hook scripts"  "[ ! -e '$T13/.claude/hooks' ]"
check "uninstall strips only the kit's hooks" "grep -q my-own-hook.sh '$S13' && ! grep -q '.claude/hooks' '$S13'"
T13b="$(newdir)"
WANT_HOOKS=1 scaffold "$T13b"; scaffold "$T13b"   # settings.json is the kit's own here
check "re-run without the flag keeps the hooks wired" "grep -q guard-bash.py '$T13b/.claude/settings.json' && grep -q guard-paths.py '$T13b/.claude/settings.json'"

echo "=== L2) the retired process hooks leave a project an older kit set up ==="
T13c="$(newdir)"; WANT_HOOKS=1 scaffold "$T13c"   # ... then give it what that kit added
S13c="$T13c/.claude/settings.json"
for f in process-gate.py process-stop.py; do
  echo '# written by an older ai-dev-kit' > "$T13c/.claude/hooks/$f"
  echo ".claude/hooks/$f" >> "$T13c/.ai-dev-kit-manifest"
done
python3 - "$S13c" <<'PY'
import json, sys
p = sys.argv[1]; d = json.load(open(p)); kit = "$CLAUDE_PROJECT_DIR/.claude/hooks/"
d["hooks"]["PreToolUse"].append({"matcher": "Edit|Write|MultiEdit", "hooks": [{"type": "command", "command": kit + "process-gate.py"}]})
d["hooks"]["Stop"] = [{"hooks": [{"type": "command", "command": kit + "process-stop.py"}]},
                      {"hooks": [{"type": "command", "command": "my-stop-hook.sh"}]}]
json.dump(d, open(p, "w"), indent=2)
PY
scaffold "$T13c"
check "retired hook scripts are removed"    "[ ! -e '$T13c/.claude/hooks/process-gate.py' ] && [ ! -e '$T13c/.claude/hooks/process-stop.py' ]"
check "... and unwired"                     "! grep -q 'process-' '$S13c'"
check "guardrail hooks stay, script and wiring" "[ -f '$T13c/.claude/hooks/guard-bash.py' ] && grep -q guard-bash.py '$S13c' && grep -q guard-paths.py '$S13c'"
check "your own Stop hook stays"            "grep -q my-stop-hook.sh '$S13c'"
check "the manifest forgets them"           "! grep -q 'process-' '$T13c/.ai-dev-kit-manifest'"
before="$(snapshot "$T13c")"; scaffold "$T13c"
check "the run after changes nothing"       "[ \"\$before\" = \"\$(snapshot '$T13c')\" ]"

echo "=== M) --dry-run: setup and uninstall write nothing ==="
T12="$(newdir)"; : > "$CALLS"
for agents in claude codex copilot claude,codex,copilot; do
  setup "$T12" --dry-run --agents="$agents" --with-all-extras || fail "setup --dry-run --agents=$agents exits 0"
done
check "setup --dry-run creates no file"     "[ -z \"\$(ls -A '$T12')\" ]"
check "setup --dry-run runs no installer"   "[ ! -s '$CALLS' ]"
before="$(snapshot "$T2")"
uninstall "$T2" --dry-run
check "uninstall --dry-run changes no file" "[ \"\$before\" = \"\$(snapshot '$T2')\" ]"

echo "=== N) setup.sh end to end (every installer stubbed) ==="
T14="$(newdir)"; : > "$CALLS"
if setup "$T14" --agents=claude,codex,copilot --with-all-extras; then ok "full setup exits 0"; else fail "full setup exits 0"; fi
check "superpowers installed (Claude)"      "called 'claude plugin install superpowers@superpowers-marketplace'"
check "superpowers installed (Copilot CLI)" "called 'copilot plugin install superpowers@superpowers-marketplace'"
check "ponytail installed (Claude)"         "called 'claude plugin install ponytail@ponytail'"
check "openspec initialized"                "called 'openspec init --tools claude,codex,github-copilot'"
check "graph built"                         "called 'graphify update .'"
for f in AGENTS.md CLAUDE.md .claude/settings.json .codex/config.toml .github/copilot-instructions.md \
         .github/workflows/copilot-setup-steps.yml .github/workflows/openspec-validate.yml \
         openspec/config.yaml .agents/skills/openspec-propose .claude/hooks/guard-bash.py \
         docs/guides/develop-a-feature.md .ai-dev-kit-manifest; do
  check "created $f"                        "[ -e '$T14/$f' ]"
done
check "--with-all-extras: guardrails only, no process hook" "[ ! -e '$T14/.claude/hooks/process-gate.py' ] && ! grep -q 'process-' '$T14/.claude/settings.json'"
check "config records both choices"         "grep -qx 'GRAPHIFY=1' '$T14/.ai-dev-kit-config' && grep -qx 'OPENSPEC=1' '$T14/.ai-dev-kit-config'"
# A teammate's clone: committed files only, and they forget every optional flag.
T14c="$(newdir)"; cp -R "$T14/." "$T14c/"; rm -rf "$T14c"/.ai-dev-kit-* "$T14c/.home" "$T14c/.codex-home"
find "$T14c" -name '*.adk-bak' -delete
before="$(committed "$T14c")"; : > "$CALLS"
if setup "$T14c" --agents=claude,codex,copilot; then ok "teammate setup exits 0"; else fail "teammate setup exits 0"; fi
check "teammate: committed files untouched" "[ \"\$before\" = \"\$(committed '$T14c')\" ]"
check "teammate: graphify found without the flag" "called 'graphify update .'"
check "teammate: plugins installed for them" "called 'claude plugin install ponytail@ponytail'"
T14b="$(newdir)"; : > "$CALLS"
if STUB_CLAUDE_PLUGINS="superpowers@claude-plugins-official" setup "$T14b" --agents=claude --no-ponytail --no-openspec; then
  ok "setup with Superpowers present exits 0"; else fail "setup with Superpowers present exits 0"; fi
check "superpowers not installed twice"     "grep -q 'Superpowers already installed' '$LOG' && ! called 'claude plugin install superpowers'"
T15="$(newdir)"; : > "$CALLS"
if setup "$T15" --agents=claude; then ok "default setup exits 0"; else fail "default setup exits 0"; fi
check "default: no graphify, no hooks"      "! called graphify && [ ! -e '$T15/.claude/hooks' ] && grep -qx 'GRAPHIFY=' '$T15/.ai-dev-kit-config'"
check "default: only Claude files"          "[ ! -e '$T15/.codex' ] && [ ! -e '$T15/.github/copilot-instructions.md' ]"
T16="$(newdir)"; : > "$CALLS"
if setup "$T16" --agents=claude --no-superpowers --no-ponytail --no-openspec --with-grep --with-process-hooks; then
  ok "opt-outs + removed flags exit 0"; else fail "opt-outs + removed flags exit 0"; fi
check "opt-outs: no installer runs"         "! grep -qE 'install|init' '$CALLS'"
check "opt-outs: no OpenSpec files"         "[ ! -e '$T16/openspec' ] && [ ! -e '$T16/.github/workflows/openspec-validate.yml' ]"
check "removed flag is announced"           "grep -q -- '--with-grep was removed' '$LOG'"
check "the retired --with-process-hooks is announced, and installs nothing" "grep -q -- '--with-process-hooks was removed' '$LOG' && [ ! -e '$T16/.claude/hooks' ]"

rm -rf "$ROOT" "$STUB" "$OLDCLI" "$REFUSE"
echo
echo "lifecycle: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
