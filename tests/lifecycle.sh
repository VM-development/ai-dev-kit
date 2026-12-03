#!/usr/bin/env bash
#
# Lifecycle tests: scaffold (default / --with-graphify / re-runs / conflicts / local
# mode), the OpenSpec and ponytail installers, update.sh, uninstall.sh, --dry-run, and
# setup.sh end to end.
#
# Hermetic: every external CLI the kit drives (claude, codex, copilot, openspec, curl,
# node, npm, brew, uv, graphify) is a stub first on PATH that only records its call, and
# every script runs with HOME pointed inside its scratch project - so running this never
# installs, upgrades, or removes anything real, whatever is on your machine. No network.
#
set -euo pipefail
KIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
unset CLAUDE_CONFIG_DIR ADK_PONYTAIL_REPO NO_GRAPHIFY WANT_GRAPHIFY NO_GITIGNORE GITIGNORE_GENERATED ADK_OPENSPEC_VERSION OPENSPEC_VERSION || true
PIN="$(bash -c ". '$KIT/lib/install_openspec.sh'; echo \"\${ADK_OPENSPEC_VERSION:-}\"")"   # the version the kit pins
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
for name in brew npm; do stub "$STUB" "$name"; done
stub "$STUB" node 'echo "v${STUB_NODE_VERSION:-22.20.0}"'
# openspec: records its call and whether its stdin is /dev/null (a heredoc or a pipe is
# not), and creates what `init --tools none` creates. It reports the version the kit
# wants unless STUB_OPENSPEC_VERSION says this machine has another one.
cat > "$STUB/openspec" <<'EOS'
#!/usr/bin/env bash
src=other; [ /dev/stdin -ef /dev/null ] && src=devnull
echo "openspec $* [stdin=$src]" >> "$CALLS"
case "$1" in
  init)
    mkdir -p openspec/specs openspec/changes/archive
    [ -f openspec/config.yaml ] || printf 'schema: spec-driven\n# the default the CLI writes\n' > openspec/config.yaml
    ;;
  --version) echo "${STUB_OPENSPEC_VERSION:-${ADK_OPENSPEC_VERSION:-0.0.0}}" ;;
esac
exit 0
EOS
chmod +x "$STUB/openspec"
# curl: stands in for the download of OpenSpec's standalone installer. The "installer"
# it prints records the version it is asked for and puts a CLI of that version in
# ~/.local/bin (inside the scratch HOME), unless STUB_INSTALLER_FAILS.
cat > "$STUB/curl" <<'EOS'
#!/usr/bin/env bash
echo "curl $*" >> "$CALLS"
cat <<'INSTALLER'
echo "installer OPENSPEC_VERSION=${OPENSPEC_VERSION:-unset}" >> "$CALLS"
[ -z "${STUB_INSTALLER_FAILS:-}" ] || exit 1
mkdir -p "$HOME/.local/bin"
cat > "$HOME/.local/bin/openspec" <<LOCAL
#!/usr/bin/env bash
echo "local-openspec \$*" >> "\$CALLS"
case "\$1" in
  init) mkdir -p openspec/specs openspec/changes/archive; [ -f openspec/config.yaml ] || echo 'schema: spec-driven' > openspec/config.yaml ;;
  --version) echo "${OPENSPEC_VERSION#v}" ;;
esac
LOCAL
chmod +x "$HOME/.local/bin/openspec"
INSTALLER
EOS
chmod +x "$STUB/curl"
# A Claude CLI from before `plugin install` existed, and one that refuses the install.
OLDCLI="$(mktemp -d)"; stub "$OLDCLI" claude '[ "$1 $2" = "plugin install" ] && exit 1'
REFUSE="$(mktemp -d)"; stub "$REFUSE" claude '[ "$1 $2 $3" = "plugin install ponytail@ponytail" ] && exit 1'
export PATH="$STUB:$PATH"
called() { grep -qF -- "$1" "$CALLS"; }

# kit <target> <command...> : run kit library functions against <target> (all agents on).
kit() {
  local target="$1"; shift
  bash <<SH
set -euo pipefail
export ADK_ROOT="$KIT" TARGET_DIR="$target" CODEX_HOME="$target/.codex-home" HOME="$target/.home" \
  ADK_CLAUDE_PLUGINS_DIR="$target/.home/plugins" ADK_CLAUDE_SETTINGS="$target/.home/settings.json" \
  EN_CLAUDE="${EN_CLAUDE-1}" EN_CODEX="${EN_CODEX-1}" EN_COPILOT="${EN_COPILOT-1}" \
  CLAUDE_MODEL="${CLAUDE_MODEL:-}" CODEX_MODEL="${CODEX_MODEL:-m}" CODEX_REASONING=high \
  PROJECT_NAME=demo ADK_PKG=none WANT_GRAPHIFY="${WANT_GRAPHIFY:-}" NO_GRAPHIFY="${NO_GRAPHIFY:-}" \
  WANT_HOOKS="${WANT_HOOKS:-}" \
  GITIGNORE_GENERATED="${GITIGNORE_GENERATED:-}" NO_GITIGNORE="${NO_GITIGNORE:-}" ON_CONFLICT="${ON_CONFLICT:-prompt}" \
  ADK_PONYTAIL_REPO="${ADK_PONYTAIL_REPO:-https://github.com/DietrichGebert/ponytail}" ASSUME_YES=1
mkdir -p "\$HOME"
for f in log detect prompt idempotent toolinfo install_openspec install_ponytail scaffold; do
  . "$KIT/lib/\$f.sh"
done
{ $*; } >"${KIT_LOG:-/dev/null}" 2>&1
SH
}
# scaffold <target> : the scaffolding step alone. OSPEC=1 runs the OpenSpec step first, as
# a setup with OpenSpec does (the stub CLI above; nothing is installed).
scaffold()  { if [ -n "${OSPEC:-}" ]; then kit "$1" 'install_openspec; scaffold_project'; else kit "$1" scaffold_project; fi; }
# The three entry points, each with HOME inside the scratch project. Success means exit
# status 0 AND the script's last line: bash 3.2 exits 0 from an unbound-variable abort
# whenever an EXIT trap is set, so the status alone proves nothing.
setup()     { local t="$1"; shift; ( cd "$t" && HOME="$t/.home" CODEX_HOME="$t/.codex-home" bash "$KIT/setup.sh" "$t" --yes "$@" >"$LOG" 2>&1 ) && grep -q '^==> Done' "$LOG"; }
update()    { local t="$1"; shift; { ( cd "$t" && HOME="$t/.home" CODEX_HOME="$t/.codex-home" bash "$KIT/update.sh" "$t" "$@" >"$LOG" 2>&1 ) && grep -q '^==> Update complete' "$LOG"; } || fail "update.sh $* runs to the end"; }
uninstall() { local t="$1"; shift; { ( cd "$t" && HOME="$t/.home" CODEX_HOME="$t/.codex-home" bash "$KIT/uninstall.sh" "$t" "$@" >"$LOG" 2>&1 ) && grep -q '^==> Done' "$LOG"; } || fail "uninstall.sh $* runs to the end"; }
snapshot()  { ( cd "$1" && find . -path ./.home -prune -o -type f -exec cksum {} + | sort -k3 ); }
# json <file> <python expression over d> : true when the file parses and the expression holds.
json()      { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); sys.exit(0 if eval(sys.argv[2]) else 1)' "$1" "$2" 2>/dev/null; }
# What git would track in a project: no local kit state, backups, graph, or scratch homes.
committed() { ( cd "$1" && find . \( -path ./.home -o -path ./.codex-home -o -path ./graphify-out \) -prune -o \
                  -type f ! -name '.ai-dev-kit-*' ! -name '*.adk-bak' -exec cksum {} + | sort -k3 ); }
gitc()      { git -C "$1" -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -q -m init; }
# notty <command...> : run it in a session of its own, so it has no terminal to ask on
# and every prompt takes its default instead of waiting for you.
notty()     { python3 -c 'import os, sys
try: os.setsid()
except OSError: pass
os.execvp(sys.argv[1], sys.argv[1:])' "$@" </dev/null; }
ROOT="$(mktemp -d)"                          # every scratch project lives under here
# legacy <dir> : unpack a project exactly as kit 39c24f2 left it - three agents, guardrail
# and process hooks, its manifest, and its Codex prompts in .codex-home (CODEX_HOME here).
legacy()    { tar -xzf "$KIT/tests/fixtures/kit-39c24f2.tar.gz" -C "$1"; }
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
check "openspec CI workflow written"        "[ -f '$T/.github/workflows/openspec-validate.yml' ]"
check "AGENTS.md: the four lanes, in plain steps" "[ \$(grep -cE '^\\| (Small|Medium|Large|Experiment) \\|' '$T/AGENTS.md') -eq 4 ]"
check "AGENTS.md: contracts, risk areas and hardware safety are yours to fill in" "grep -q '{{LARGE_CHANGE_CONTRACTS}}' '$T/AGENTS.md' && grep -q '{{RISK_AREAS}}' '$T/AGENTS.md' && grep -q '{{HARDWARE_SAFETY}}' '$T/AGENTS.md'"
check "AGENTS.md: hardware safety follows the real-device section" "awk '/^### Real device/{a=NR} /{{HARDWARE_SAFETY}}/{b=NR} /^## Development workflow/{c=NR} END{exit !(a && a<b && b<c)}' '$T/AGENTS.md'"
check "AGENTS.md: the old routing is gone"  "! grep -qiE 'openspec-propose|openspec-apply|APPROVED\\.md|ponytail rules apply|3\\+ files' '$T/AGENTS.md'"
check "10 claude commands"                  "[ \$(ls '$T/.claude/commands' | wc -l) -eq 10 ]"
check "10 copilot prompts"                  "[ \$(ls '$T/.github/prompts' | wc -l) -eq 10 ]"
check "10 codex prompts, marker-tagged"     "[ \$(grep -lx '<!-- ai-dev-kit:command -->' '$T'/.codex-home/prompts/*.md | wc -l) -eq 10 ]"
check "no legacy command scaffolded"        "[ ! -f '$T/.claude/commands/prepare.md' ]"
check "no command still follows the old flow" "! grep -rqE 'openspec-(propose|apply|archive)|APPROVED|verify-state|openspec update' '$T/.claude/commands' '$T/.github/prompts' '$T/.codex-home/prompts'"
check "/verify-feature says it is optional" "grep -q 'optional' '$T/.claude/commands/verify-feature.md' && grep -q 'No lane' '$T/.claude/commands/verify-feature.md'"
check "no unrendered setup tokens"          "! grep -rhoE '@@[A-Z_]+@@' '$T/AGENTS.md' '$T/.claude' '$T/.codex' '$T/.github' '$T/docs' '$T/openspec' | grep -vx '@@TOKENS@@'"
check "CLAUDE.md imports AGENTS.md"         "[ \"\$(head -n1 '$T/CLAUDE.md')\" = '@AGENTS.md' ]"
check "settings.json: ponytail is off unless you turn it on" "json '$T/.claude/settings.json' 'd[\"env\"][\"PONYTAIL_DEFAULT_MODE\"] == \"off\"'"
check "settings.json: no model is pinned unless asked" "json '$T/.claude/settings.json' '\"model\" not in d'"
check "manifest lists only existing files"  "( while read -r f; do [ -e '$T'/\"\$f\" ] || exit 1; done < '$T/.ai-dev-kit-manifest' )"

echo "=== A2) the lane workflow in a new CLAUDE.md ==="
C="$T/CLAUDE.md"
has() { grep -qF -- "$1" "$C"; }             # one fixed string, somewhere in CLAUDE.md
check "the workflow sits between the import and the notes block" "awk '/ai-dev-kit:claude-workflow >>>/{a=NR} /ai-dev-kit:claude-workflow <<</{b=NR} /ai-dev-kit:claude-notes >>>/{c=NR} END{exit !(a>1 && a<b && b<c)}' '$C'"
for h in '## Tools and what each one is for' '## Pick a lane first' '### Small' '### Medium' '### Large' \
         '### Experiment' '## Rules for the small, medium and large lanes' '## Before the PR'; do
  check "workflow section: $h"              "grep -qxF -- '$h' '$C'"
done
check "the lane is stated in one line, then work proceeds" "has 'say so in one line (\"Lane: small, because' && has 'then proceed without asking'"
check "the lane rule outranks Superpowers' own rule" "has 'This lane rule takes precedence over the Superpowers rule to invoke a skill whenever one'"
check "small and experiment lanes: no Superpowers skill but the risk review" "has 'In the small and experiment lanes, do not invoke Superpowers skills; the' && has 'one exception is the code review that the risk rule below requires.'"
check "medium lane: the four Superpowers steps, then /ponytail-review" "has 'superpowers:brainstorming' && has 'superpowers:test-driven-development' && has 'superpowers:verification-before-completion' && has 'superpowers:requesting-code-review\`, then \`/ponytail-review\`'"
check "large lane: the design goes into the change folder" "has 'openspec new change <id>' && has '\`openspec/changes/<id>/design.md\`, not \`docs/superpowers/specs/\`'"
check "large lane: so does the plan"        "has 'saved as \`openspec/changes/<id>/tasks.md\`, not' && has '\`docs/superpowers/plans/\`'"
check "large lane: a new capability starts with a Purpose" "has 'with a \`## Purpose\` section of at least 50 characters'"
check "large lane: the user approves design and delta before code" "has 'The user approves the' && has 'design and the delta before any code is written.'"
check "large lane: reviews run before finishing-a-development-branch" "has 'step 5 comes before' && has '\`superpowers:finishing-a-development-branch\`' && has '\`/ponytail-review\`, then \`/security-review\`'"
check "no /openspec-* skill is part of the workflow" "has 'No \`/openspec-*\` skill is used in this repository'"
check "before the PR: archive on the branch, strict validation" "has '\`openspec archive <id> --yes\`' && has '\`openspec validate --all --strict\`'"
check "project specifics are pointed at in AGENTS.md" "has 'listed under \"Contracts\" in \`AGENTS.md\`' && has '\"Risk' && has 'follow \"Hardware safety\" in \`AGENTS.md\`'"
check "... and not copied from one project" "! grep -qiE 'firmware|flash|board|wire protocol|npm (test|run)' '$C'"
check "ponytail is a review, nothing more"  "has 'ponytail, \`/ponytail-review\`' && ! grep -qi 'ponytail rules apply' '$C'"

echo "=== A3) what the workflow refers to: PR template, roadmap, decision log, guides ==="
PR="$T/.github/pull_request_template.md"; RM="$T/docs/roadmap.md"; DL="$T/docs/decisions/DECISIONS.md"
GD="$T/docs/guides/develop-a-feature.md"; GT="$T/docs/guides/test-a-feature.md"
check "PR template: Summary, Lane, Testing, Checklist" "[ \"\$(grep '^## ' '$PR' | tr '\n' ' ')\" = '## Summary ## Lane ## Testing ## Checklist ' ]"
check "PR template: the lane is one of four answers" "grep -q 'small | medium | large | outcome of an experiment' '$PR'"
check "PR template: checks, reviews, main spec, roadmap, decisions" "[ \$(grep -c '^- \[ \] ' '$PR') -eq 5 ] && grep -q 'Reviews for the lane are done' '$PR' && grep -q 'Main spec updated' '$PR' && grep -q 'docs/roadmap.md' '$PR' && grep -q 'docs/decisions/DECISIONS.md' '$PR'"
check "roadmap: what it is for, and the four statuses" "grep -q 'openspec/specs/' '$RM' && [ \$(grep -cE '^\| (Done|Partial|Mock-up|Not started) \|' '$RM') -eq 4 ]"
check "roadmap: one empty table with a Change / PR column" "grep -q '^| # | Feature | Description | Status | Also needs | Change / PR |\$' '$RM' && [ \"\$(tail -n1 '$RM')\" = '|---|---|---|---|---|---|' ]"
check "roadmap: rows are never deleted"     "grep -q 'Never delete a row' '$RM'"
check "decision log: reversals, then one table" "awk '/^## Superseded \/ notable reversals\$/{a=NR} /^\| Date \| Milestone \| Decision \| Why \|\$/{b=NR} END{exit !(a && a<b)}' '$DL' && [ \"\$(tail -n1 '$DL')\" = '|---|---|---|---|' ]"
for h in '## Set up once' '## Pick a lane' '## Example requests' '## What each lane leaves in the repository' \
         '## The large lane, step by step' '## How an experiment ends' '## Before the pull request' '## Useful commands'; do
  check "develop guide: $h"                 "grep -qxF -- '$h' '$GD'"
done
check "develop guide: the set-up command names this project's agents" "grep -q -- 'bootstrap.sh | bash -s -- --yes --agents=claude,codex,copilot\$' '$GD'"
check "develop guide: a request, a lane line and commands for the large lane" "grep -q 'Lane: large, because' '$GD' && grep -q 'openspec new change' '$GD' && grep -q 'openspec archive .* --yes' '$GD'"
check "test guide: checks come from AGENTS.md" "grep -q '^## Checks\$' '$GT' && grep -q 'AGENTS.md' '$GT' && ! grep -qE 'npm (test|run)|tsc' '$GT'"
check "test guide: reviews per lane, /verify-feature optional" "grep -q '^## Reviews per lane\$' '$GT' && grep -q '^## Optional deeper pass\$' '$GT' && grep -q '/verify-feature' '$GT'"
check "guides: nothing of the old flow or of one project" "! grep -rqiE 'openspec-propose|openspec-apply|APPROVED|firmware|on-conflict=skip' '$T/docs/guides'"

echo "=== B) --with-graphify: section present, markers stripped ==="
T2="$(newdir)"
WANT_GRAPHIFY=1 scaffold "$T2"
check "graphify section in AGENTS.md"       "grep -q 'graphify query' '$T2/AGENTS.md'"
check "graphify notes in CLAUDE.md"         "grep -q 'graphify update' '$T2/CLAUDE.md'"
check "graphify row in the workflow's tool table" "grep -q '^| Code search | graphify' '$T2/CLAUDE.md'"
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
check "single workflow block"               "[ \$(grep -c 'ai-dev-kit:claude-workflow' '$T/CLAUDE.md') -eq 2 ]"
scaffold "$T"                               # a run where openspec init did not happen
check "a run without OpenSpec keeps the CI workflow, and ownership of it" "[ \"\$before\" = \"\$(snapshot '$T')\" ] && grep -qx '.github/workflows/openspec-validate.yml' '$T/.ai-dev-kit-manifest'"
python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d["permissions"]={"allow":["Bash(ls:*)"]}; json.dump(d,open(p,"w"),indent=2)' "$T/.claude/settings.json"
printf '\n[mcp_servers.mine]\ncommand = "x"\n' >> "$T/.codex/config.toml"
printf '      - run: make toolchain\n' >> "$T/.github/workflows/copilot-setup-steps.yml"
echo '| 1 | Sign-in | Email and password | Done | | #12 |' >> "$T/docs/roadmap.md"
echo '| 2026-12-03 | setup | Use lanes | Cheaper small work |' >> "$T/docs/decisions/DECISIONS.md"
CLAUDE_MODEL=m2 CODEX_MODEL=g2 OSPEC=1 scaffold "$T"
check "--claude-model pins the model, your keys and ponytail-off stay" "json '$T/.claude/settings.json' 'd[\"model\"] == \"m2\" and d[\"permissions\"][\"allow\"] == [\"Bash(ls:*)\"] and d[\"env\"][\"PONYTAIL_DEFAULT_MODE\"] == \"off\"'"
check "config.toml: your block kept, model refreshed"  "grep -q 'mcp_servers.mine' '$T/.codex/config.toml' && grep -qx 'model = \"g2\"' '$T/.codex/config.toml'"
check "copilot-setup-steps.yml: your steps kept"       "grep -q 'make toolchain' '$T/.github/workflows/copilot-setup-steps.yml'"
check "roadmap and decision log: written once, then yours" "grep -q '^| 1 | Sign-in ' '$T/docs/roadmap.md' && grep -q '^| 2026-12-03 | setup ' '$T/docs/decisions/DECISIONS.md'"
before="$(cksum < "$T/.claude/settings.json")"; OSPEC=1 scaffold "$T"
check "a run without --claude-model leaves the pinned model alone" "[ \"$before\" = \"\$(cksum < '$T/.claude/settings.json')\" ]"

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
echo 'a second edit' >> "$TE/.claude/commands/review-fresh.md"
ON_CONFLICT=backup scaffold "$TE"
check "a backup is never overwritten: with one in place the file is kept" "grep -q 'a second edit' '$TE/.claude/commands/review-fresh.md' && grep -q 'our team rule' '$TE/.claude/commands/review-fresh.md.adk-bak' && ! grep -q 'a second edit' '$TE/.claude/commands/review-fresh.md.adk-bak'"
ON_CONFLICT=overwrite scaffold "$TE"
check "--on-conflict=overwrite replaces it, and says there is no backup" "! grep -q 'a second edit' '$TE/.claude/commands/review-fresh.md' && grep -q 'our team rule' '$TE/.claude/commands/review-fresh.md.adk-bak'"
rm -f "$TE/.claude/commands/review-fresh.md.adk-bak"; echo 'our team rule' >> "$TE/.claude/commands/review-fresh.md"
uninstall "$TE" --yes
check "uninstall keeps the files you edited" "grep -q 'our team rule' '$TE/docs/guides/test-a-feature.md' && grep -q 'our team rule' '$TE/.claude/commands/review-fresh.md' && grep -q 'our project overview' '$TE/AGENTS.md'"
check "... and removes the ones you left alone" "[ ! -e '$TE/.claude/commands/fill-agents.md' ] && [ ! -e '$TE/docs/guides/develop-a-feature.md' ] && [ ! -e '$TE/.claude/settings.json' ] && [ ! -e '$TE/docs/roadmap.md' ] && [ ! -e '$TE/docs/decisions' ] && [ ! -e '$TE/.github/pull_request_template.md' ]"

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
check "a roadmap and a decision log with rows in them stay" "grep -q '^| 1 | Sign-in ' '$T/docs/roadmap.md' && grep -q '^| 2026-12-03 | setup ' '$T/docs/decisions/DECISIONS.md'"
check "settings.json with your keys stays, minus the kit's" "json '$T/.claude/settings.json' 'd[\"permissions\"][\"allow\"] == [\"Bash(ls:*)\"] and \"env\" not in d'"
check "config removed"                      "[ ! -f '$T/.ai-dev-kit-config' ]"
check "gitignore block removed"             "! grep -q 'ai-dev-kit:gitignore' '$T/.gitignore' 2>/dev/null"
check "CI workflow removed"                 "[ ! -f '$T/.github/workflows/openspec-validate.yml' ]"
check "codex prompts removed"               "[ -z \"\$(ls '$T/.codex-home/prompts' 2>/dev/null)\" ]"

echo "=== F) update.sh legacy cleanup ==="
T4="$(newdir)"
mkdir -p "$T4/.claude/commands" "$T4/.claude/agents" "$T4/docs" "$T4/graphify-out"
tar -xzf "$KIT/tests/fixtures/kit-04bda19-retired.tar.gz" -C "$T4"    # retired files, as that kit wrote them
echo 'our own notes on shipping' > "$T4/.claude/commands/ship-report.md"   # a retired name, your content
echo '# our team rule' >> "$T4/.github/prompts/research.prompt.md"         # a retired prompt you edited
printf '{"mcpServers":{"grep":{"type":"http","url":"https://x"},"mine":{"type":"http","url":"https://y"}}}\n' > "$T4/.mcp.json"
printf '.mcp.json|mcpServers|grep\n' > "$T4/.ai-dev-kit-mcp"
printf 'GRAPHIFY=\nOPENSPEC=\n' > "$T4/.ai-dev-kit-config"; echo '{}' > "$T4/graphify-out/graph.json"
CH4="$T4/.codex-home"; mkdir -p "$CH4/prompts"
printf 'body\n<!-- ai-dev-kit:command -->\n' > "$CH4/prompts/prepare.md"
printf 'user prompt, no marker\n' > "$CH4/prompts/execute.md"
update "$T4" --yes; update "$T4" --yes
check "legacy claude command removed"       "[ ! -f '$T4/.claude/commands/research.md' ]"
check "legacy critic agent removed"         "[ ! -f '$T4/.claude/agents/critic-rollback.md' ]"
check "legacy process doc removed"          "[ ! -f '$T4/docs/delivery-process.md' ]"
check "a file of yours under a retired name is not the kit's to delete" "[ \"\$(cat '$T4/.claude/commands/ship-report.md')\" = 'our own notes on shipping' ]"
check "... nor a retired file you edited"   "grep -q 'our team rule' '$T4/.github/prompts/research.prompt.md'"
T4b="$(newdir)"; tar -xzf "$KIT/tests/fixtures/kit-04bda19-retired.tar.gz" -C "$T4b"
echo 'our own delivery notes' > "$T4b/docs/delivery-process.md.adk-bak"   # that kit had replaced a file of yours
update "$T4b" --yes
check "a retired file that had replaced one of yours: yours comes back" "[ \"\$(cat '$T4b/docs/delivery-process.md')\" = 'our own delivery notes' ] && [ ! -e '$T4b/docs/delivery-process.md.adk-bak' ]"
check "marked codex prompt removed"         "[ ! -f '$CH4/prompts/prepare.md' ]"
check "user codex prompt kept"              "[ -f '$CH4/prompts/execute.md' ]"
check "kit MCP entry removed"               "! grep -q '\"grep\"' '$T4/.mcp.json'"
check "user MCP entry kept"                 "grep -q '\"mine\"' '$T4/.mcp.json'"
check "MCP ledger removed"                  "[ ! -f '$T4/.ai-dev-kit-mcp' ]"
check "a hand-built graph is recorded once" "[ \"\$(grep '^GRAPHIFY=' '$T4/.ai-dev-kit-config')\" = 'GRAPHIFY=1' ]"
check "no manifest: update.sh scaffolds nothing" "[ ! -e '$T4/AGENTS.md' ] && [ ! -e '$T4/CLAUDE.md' ] && [ ! -e '$T4/docs/guides' ]"

echo "=== G) OpenSpec: one pinned version, the openspec/ folder only ==="
check "the kit pins one OpenSpec version"   "[ -n '$PIN' ]"
T5="$(newdir)"; : > "$CALLS"
OSPEC=1 scaffold "$T5"
check "pinned version already here: nothing is installed" "! called 'curl' && ! called 'npm install'"
check "init creates the folder and installs no skill" "called 'openspec init --tools none' && [ -d '$T5/openspec/specs' ] && [ ! -e '$T5/.agents' ] && [ ! -e '$T5/.claude/skills' ]"
check "init is detached from the terminal"  "grep -F 'openspec init' '$CALLS' | grep -q 'stdin=devnull'"
check "a new openspec/ gets the kit's config.yaml" "grep -q '^schema: spec-driven' '$T5/openspec/config.yaml' && grep -q 'CLAUDE.md' '$T5/openspec/config.yaml' && grep -q 'no proposal.md' '$T5/openspec/config.yaml' && ! grep -q 'default the CLI writes' '$T5/openspec/config.yaml'"
check "openspec/ is yours: nothing in it is in the manifest" "! grep -q '^openspec/' '$T5/.ai-dev-kit-manifest'"
echo '# our own rule' >> "$T5/openspec/config.yaml"; before="$(snapshot "$T5")"
OSPEC=1 scaffold "$T5"
check "config.yaml is written once, then left alone" "[ \"\$before\" = \"\$(snapshot '$T5')\" ]"
T5x="$(newdir)"; mkdir -p "$T5x/openspec"; printf 'schema: spec-driven\ncontext: |\n  ours\n' > "$T5x/openspec/config.yaml"
OSPEC=1 scaffold "$T5x"
check "a project's own openspec/config.yaml is kept" "[ \"\$(tail -n1 '$T5x/openspec/config.yaml')\" = '  ours' ]"
W5="$T5/.github/workflows/openspec-validate.yml"
check "CI check: the pinned OpenSpec version, not the latest" "grep -q '@fission-ai/openspec@$PIN\$' '$W5' && ! grep -q '@latest' '$W5'"
check "CI check: strict"                    "grep -q 'openspec validate --all --strict --no-interactive' '$W5'"
check "CI check: Node 22"                   "grep -q 'node-version: \"22\"' '$W5'"
check "CI check: runs when the workflow file itself changes" "[ \$(grep -c '\"\\.github/workflows/openspec-validate\\.yml\"' '$W5') -eq 2 ]"
check "CI check: on pull requests and on pushes to the default branch" "grep -q '^  pull_request:' '$W5' && grep -q 'branches: \\[\"main\"\\]' '$W5'"
check "copilot setup steps install the same version" "grep -q 'OPENSPEC_VERSION=$PIN ' '$T5/.github/workflows/copilot-setup-steps.yml'"
T5g="$(newdir)"; git -C "$T5g" init -q -b trunk
OSPEC=1 scaffold "$T5g"
check "CI check: the project's own default branch" "grep -q 'branches: \\[\"trunk\"\\]' '$T5g/.github/workflows/openspec-validate.yml'"
# The push branch is the repository's default, never the branch that happens to be checked out.
commit()    { git -C "$1" -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -q --allow-empty -m c; }
pushes_to() { grep -q "branches: \\[\"$2\"\\]" "$1/.github/workflows/openspec-validate.yml"; }
commit "$T5g"; git -C "$T5g" switch -q -c feat/later; OSPEC=1 scaffold "$T5g"
check "CI check: unchanged when a later run happens on another branch" "pushes_to '$T5g' trunk"
git -C "$T5g" switch -q --detach; OSPEC=1 scaffold "$T5g"
check "CI check: ... or with a detached HEAD" "pushes_to '$T5g' trunk"
T5h="$(newdir)"; git -C "$T5h" init -q -b main; commit "$T5h"; git -C "$T5h" switch -q -c chore/ai-dev-kit
OSPEC=1 scaffold "$T5h"
check "CI check: main, though setup ran on a branch" "pushes_to '$T5h' main"
T5i="$(newdir)"; git -C "$T5i" init -q -b work; commit "$T5i"
git -C "$T5i" update-ref refs/remotes/origin/release HEAD; git -C "$T5i" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/release
OSPEC=1 scaffold "$T5i"
check "CI check: the remote's default branch when git knows it" "pushes_to '$T5i' release"
T5j="$(newdir)"; git -C "$T5j" init -q -b develop; commit "$T5j"
OSPEC=1 scaffold "$T5j"
check "CI check: the only branch a repository has" "pushes_to '$T5j' develop"
T5k="$(newdir)"; git -C "$T5k" init -q -b develop; commit "$T5k"; git -C "$T5k" switch -q -c feat/x
OSPEC=1 scaffold "$T5k"
check "CI check: no way to tell: main, not the feature branch" "pushes_to '$T5k' main"

T5c="$(newdir)"; : > "$CALLS"
STUB_OPENSPEC_VERSION=1.0.0 OSPEC=1 scaffold "$T5c"
check "another version on PATH: the pinned one is installed" "called 'installer OPENSPEC_VERSION=$PIN'"
check "... as the standalone binary in ~/.local/bin" "[ -x '$T5c/.home/.local/bin/openspec' ] && ! called 'npm install'"
check "... and used for this run"           "called 'local-openspec init --tools none'"
check "... and nothing is removed"          "! grep -qE 'uninstall|brew' '$CALLS'"
T5d="$(newdir)"; : > "$CALLS"
ADK_OPENSPEC_VERSION=9.9.9 STUB_OPENSPEC_VERSION=1.0.0 OSPEC=1 scaffold "$T5d"
check "ADK_OPENSPEC_VERSION picks another version" "called 'installer OPENSPEC_VERSION=9.9.9'"
check "... for the CI check too"            "grep -q '@fission-ai/openspec@9.9.9\$' '$T5d/.github/workflows/openspec-validate.yml'"
T5e="$(newdir)"; : > "$CALLS"
STUB_INSTALLER_FAILS=1 STUB_OPENSPEC_VERSION=1.0.0 kit "$T5e" install_openspec
check "installer fails: npm installs the same version" "called 'npm install -g @fission-ai/openspec@$PIN'"
check "... and the copy on PATH still initialises the project" "called 'openspec init --tools none'"
: > "$CALLS"
STUB_INSTALLER_FAILS=1 STUB_OPENSPEC_VERSION=1.0.0 STUB_NODE_VERSION=18.17.1 kit "$T5e" install_openspec
check "npm is not tried on a Node too old for it" "! called 'npm install'"

echo "=== H) update.sh: moves OpenSpec to the pinned version, updates plugins, never prompts ==="
: > "$CALLS"
STUB_CLAUDE_PLUGINS="superpowers@claude-plugins-official ponytail@ponytail" update "$T5" --yes
check "pinned version already here: update installs nothing" "! called 'curl' && ! called 'npm install'"
check "no /openspec-* skills to refresh"    "! called 'openspec update'"
check "superpowers updated from its marketplace" "called 'claude plugin update superpowers@claude-plugins-official'"
check "ponytail plugin updated"             "called 'claude plugin update ponytail@ponytail'"
: > "$CALLS"; STUB_OPENSPEC_VERSION=1.0.0 update "$T5" --yes
check "another version: update installs the pinned one" "called 'installer OPENSPEC_VERSION=$PIN'"
check "... never the latest, never through Homebrew" "! grep -qE 'latest|brew|openspec install' '$CALLS'"
: > "$CALLS"; before="$(snapshot "$T5")"
STUB_OPENSPEC_VERSION=0.9.0 STUB_CLAUDE_PLUGINS="ponytail@ponytail" update "$T5" --dry-run
check "update --dry-run upgrades nothing"   "! grep -qE 'install|upgrade|update|curl' '$CALLS'"
check "update --dry-run changes no file"    "[ \"\$before\" = \"\$(snapshot '$T5')\" ]"
mkdir -p "$T5/.home/.agents/skills/openspec-propose"
update "$T5" --yes
check "machine-wide /openspec-* skills: named, not deleted" "grep -q 'openspec-\\*' '$LOG' && [ -d '$T5/.home/.agents/skills/openspec-propose' ]"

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
: > "$CALLS"; KIT_LOG="$LOG" kit "$T7" install_ponytail
check "already installed: updated, not installed again" "called 'claude plugin update ponytail@ponytail' && ! called 'claude plugin install'"
check "a current ponytail draws no warning" "! grep -q '4.10.3' '$LOG'"
python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d["plugins"]["ponytail@ponytail"][0]["version"]="4.8.4"; json.dump(d,open(p,"w"))' "$P7/installed_plugins.json"
KIT_LOG="$LOG" kit "$T7" install_ponytail
check "ponytail before 4.10.3: told why to update" "grep -q 'ponytail 4.8.4' '$LOG' && grep -q '4.10.3' '$LOG' && grep -q 'subagent' '$LOG'"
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
printf 'my roadmap\n' > "$T9/docs/roadmap.md"; mkdir -p "$T9/.github"
printf 'my PR template\n' > "$T9/.github/PULL_REQUEST_TEMPLATE.md"
printf 'node_modules/\n' > "$T9/.gitignore"; chmod 664 "$T9/.gitignore" "$T9/CLAUDE.md"
scaffold "$T9"
check "your files keep their permissions"   "[ \"\$(ls -l '$T9/.gitignore' | cut -c1-10)\" = '-rw-rw-r--' ] && [ \"\$(ls -l '$T9/CLAUDE.md' | cut -c1-10)\" = '-rw-rw-r--' ]"
check "generated files are not owner-only"  "[ \"\$(ls -l '$T9/.claude/commands/deep-test.md' | cut -c5-10)\" = \"\$(ls -l '$T9/AGENTS.md' | cut -c5-10)\" ]"
check "existing AGENTS.md never overwritten" "[ \"\$(cat '$T9/AGENTS.md')\" = 'my agents file' ]"
check "--yes keeps a guide you already have" "[ \"\$(cat '$T9/docs/guides/develop-a-feature.md')\" = 'my guide' ]"
check "--yes keeps a command you already have" "[ \"\$(cat '$T9/.claude/commands/pr-review.md')\" = 'my command' ]"
check "--yes keeps your roadmap"            "[ \"\$(cat '$T9/docs/roadmap.md')\" = 'my roadmap' ] && ! grep -qx 'docs/roadmap.md' '$T9/.ai-dev-kit-manifest'"
check "a PR template under another name is enough" "[ \"\$(find '$T9/.github' '$T9/docs' '$T9' -maxdepth 1 -iname 'pull_request_template*' | wc -l | tr -d ' ')\" = 1 ] && [ \"\$(cat '$T9/.github/PULL_REQUEST_TEMPLATE.md')\" = 'my PR template' ]"
check "your settings.json gains one key and loses none" "json '$T9/.claude/settings.json' 'd == {\"mine\": True, \"env\": {\"PONYTAIL_DEFAULT_MODE\": \"off\"}}'"
check "only the two merged files are backed up" "[ \"\$(cd '$T9' && find . -name '*.adk-bak' | sort | tr '\n' ' ')\" = './.claude/settings.json.adk-bak ./CLAUDE.md.adk-bak ' ]"
check "kept files are not claimed in the manifest" "! grep -qxE 'AGENTS\\.md|docs/guides/develop-a-feature\\.md|\\.claude/commands/pr-review\\.md|\\.claude/settings\\.json' '$T9/.ai-dev-kit-manifest'"
check "the files next to them are still written" "[ -f '$T9/docs/guides/test-a-feature.md' ] && [ -f '$T9/.claude/commands/deep-test.md' ]"
check "CLAUDE.md merged, not replaced"      "[ \"\$(head -n1 '$T9/CLAUDE.md')\" = '@AGENTS.md' ] && grep -q 'my claude notes' '$T9/CLAUDE.md'"
check "... your text first, then the workflow, then the notes" "awk '/^my claude notes/{a=NR} /ai-dev-kit:claude-workflow >>>/{b=NR} /ai-dev-kit:claude-notes >>>/{c=NR} END{exit !(a && a<b && b<c)}' '$T9/CLAUDE.md'"
before="$(snapshot "$T9")"; scaffold "$T9"
check "a second run changes nothing there"  "[ \"\$before\" = \"\$(snapshot '$T9')\" ]"
uninstall "$T9" --yes
check "uninstall leaves the files it never owned" "[ \"\$(cat '$T9/docs/guides/develop-a-feature.md')\" = 'my guide' ] && [ \"\$(cat '$T9/.claude/commands/pr-review.md')\" = 'my command' ]"
check "uninstall gives your settings.json back byte for byte" "[ \"\$(cat '$T9/.claude/settings.json')\" = '{\"mine\":true}' ] && [ ! -e '$T9/.claude/settings.json.adk-bak' ]"
check "uninstall keeps your CLAUDE.md text" "[ \"\$(cat '$T9/CLAUDE.md')\" = 'my claude notes' ]"
check "... and its permissions, and your .gitignore" "[ \"\$(ls -l '$T9/CLAUDE.md' | cut -c1-10)\" = '-rw-rw-r--' ] && [ \"\$(cat '$T9/.gitignore')\" = 'node_modules/' ]"
check "uninstall keeps your AGENTS.md"      "[ \"\$(cat '$T9/AGENTS.md')\" = 'my agents file' ]"
T9b="$(newdir)"; printf 'my agents file\n' > "$T9b/AGENTS.md"; ln -s AGENTS.md "$T9b/CLAUDE.md"
scaffold "$T9b"
check "a symlinked CLAUDE.md is left alone" "[ -L '$T9b/CLAUDE.md' ] && [ \"\$(cat '$T9b/AGENTS.md')\" = 'my agents file' ]"
T9w="$(newdir)"; WANT_GRAPHIFY=1 scaffold "$T9w"   # ... then the team writes its own workflow,
python3 - "$T9w/CLAUDE.md" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p).read()
own = "\n# CLAUDE.md\n\n## Pick a lane first\n\nOur own lanes.\n\n## Before the PR\n\nOur own steps.\n\n"
s = re.sub(r"<!-- >>> ai-dev-kit:claude-workflow >>> -->.*?<!-- <<< ai-dev-kit:claude-workflow <<< -->\n", own, s, flags=re.S)
open(p, "w").write(s)
PY
rm -f "$T9w"/.ai-dev-kit-*                     # commits it, and a teammate clones the repository
before="$(cksum < "$T9w/CLAUDE.md")"
scaffold "$T9w"
check "a CLAUDE.md with its own workflow gets no second one" "! grep -q 'ai-dev-kit:claude-workflow' '$T9w/CLAUDE.md' && [ \$(grep -c '^## Pick a lane first' '$T9w/CLAUDE.md') -eq 1 ]"
check "... and keeps its bytes: import, own text, the kit's notes block" "[ \"$before\" = \"\$(cksum < '$T9w/CLAUDE.md')\" ] && [ \"\$(head -n1 '$T9w/CLAUDE.md')\" = '@AGENTS.md' ] && grep -q 'ai-dev-kit:claude-notes' '$T9w/CLAUDE.md'"
scaffold "$T9w"
check "... on the run after as well"        "[ \"$before\" = \"\$(cksum < '$T9w/CLAUDE.md')\" ]"
T9u="$(newdir)"; scaffold "$T9u"               # ... then make CLAUDE.md what an older kit wrote
python3 - "$T9u/CLAUDE.md" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p).read()
s = re.sub(r"<!-- >>> ai-dev-kit:claude-workflow >>> -->.*?<!-- <<< ai-dev-kit:claude-workflow <<< -->\n", "", s, flags=re.S)
open(p, "w").write(s)
PY
old_notes="$(sed -n '/ai-dev-kit:claude-notes >>>/,$p' "$T9u/CLAUDE.md" | cksum)"
scaffold "$T9u"
check "a CLAUDE.md from an older kit gets the workflow, above its notes block" "awk '/ai-dev-kit:claude-workflow >>>/{a=NR} /ai-dev-kit:claude-notes >>>/{c=NR} END{exit !(a==2 && a<c)}' '$T9u/CLAUDE.md'"
check "... and the notes block itself is unchanged" "[ \"$old_notes\" = \"\$(sed -n '/ai-dev-kit:claude-notes >>>/,\$p' '$T9u/CLAUDE.md' | cksum)\" ]"
T9n="$(newdir)"; scaffold "$T9n"
check "... so the file equals a new project's" "cmp -s '$T9u/CLAUDE.md' '$T9n/CLAUDE.md'"
printf '\n## Our fast lane for hotfixes\n\nPage the on-call first.\n' >> "$T9n/CLAUDE.md"
scaffold "$T9n"
check "a heading about lanes, added beside the kit's workflow, does not remove it" "[ \$(grep -c 'ai-dev-kit:claude-workflow' '$T9n/CLAUDE.md') -eq 2 ] && grep -qx '## Pick a lane first' '$T9n/CLAUDE.md' && grep -qx '## Our fast lane for hotfixes' '$T9n/CLAUDE.md'"
T9c="$(newdir)"; printf '# Notes\n\n```bash\n# take the fast lane\nmake deploy\n```\n' > "$T9c/CLAUDE.md"
scaffold "$T9c"
check "the word in a code block is not a heading: the workflow is added" "grep -q 'ai-dev-kit:claude-workflow' '$T9c/CLAUDE.md' && grep -q 'take the fast lane' '$T9c/CLAUDE.md'"
T9v="$(newdir)"; printf '# Notes\n\n~~~bash\n# take the fast lane\n~~~\n\n1. Deploy:\n\n   ```bash\n# or the slow lane\n   ```\n' > "$T9v/CLAUDE.md"
scaffold "$T9v"
check "... also in a ~~~ block, and in one that is indented" "grep -q 'ai-dev-kit:claude-workflow' '$T9v/CLAUDE.md'"
T9w="$(newdir)"; printf '# Notes\n\n~~~markdown\n```bash\n# take the fast lane\n```\n~~~\n' > "$T9w/CLAUDE.md"
scaffold "$T9w"
check "... and a fence shown inside another kind of fence does not close it" "grep -q 'ai-dev-kit:claude-workflow' '$T9w/CLAUDE.md'"
T9t="$(newdir)"; mkdir -p "$T9t/docs"; printf 'our PR template\n' > "$T9t/docs/pull_request_template.md"
scaffold "$T9t"
check "a PR template in docs/ counts too: none is written to .github/" "[ ! -e '$T9t/.github/pull_request_template.md' ] && [ ! -e '$T9t/.github/PULL_REQUEST_TEMPLATE.md' ]"
T9y="$(newdir)"; mkdir -p "$T9y/.codex-home/prompts"; printf 'my own prompt\n' > "$T9y/.codex-home/prompts/pr-review.md"
scaffold "$T9y"
check "--yes keeps a Codex prompt of your own" "[ \"\$(cat '$T9y/.codex-home/prompts/pr-review.md')\" = 'my own prompt' ] && [ ! -e '$T9y/.codex-home/prompts/pr-review.md.adk-bak' ] && grep -qx '<!-- ai-dev-kit:command -->' '$T9y/.codex-home/prompts/deep-test.md'"
ON_CONFLICT=backup scaffold "$T9y"
check "... and --on-conflict=backup replaces it, with a backup" "grep -qx '<!-- ai-dev-kit:command -->' '$T9y/.codex-home/prompts/pr-review.md' && [ \"\$(cat '$T9y/.codex-home/prompts/pr-review.md.adk-bak')\" = 'my own prompt' ]"
printf 'my prompt, rewritten\n' > "$T9y/.codex-home/prompts/pr-review.md"
ON_CONFLICT=backup scaffold "$T9y"
check "a Codex prompt backup is never overwritten either: the prompt is kept" "[ \"\$(cat '$T9y/.codex-home/prompts/pr-review.md')\" = 'my prompt, rewritten' ] && [ \"\$(cat '$T9y/.codex-home/prompts/pr-review.md.adk-bak')\" = 'my own prompt' ]"
uninstall "$T9y" --yes
check "uninstall does not put an old backup over a prompt you rewrote" "[ \"\$(cat '$T9y/.codex-home/prompts/pr-review.md')\" = 'my prompt, rewritten' ] && [ \"\$(cat '$T9y/.codex-home/prompts/pr-review.md.adk-bak')\" = 'my own prompt' ]"
T9z="$(newdir)"; scaffold "$T9z"; rm -f "$T9z/.codex-home/prompts/deep-test.md"
update "$T9z" --yes
check "update.sh does not bring back a Codex prompt you removed" "[ ! -e '$T9z/.codex-home/prompts/deep-test.md' ] && [ -f '$T9z/.codex-home/prompts/pr-review.md' ]"
check "... and says so, as it does for a project file" "grep -q 'prompts/deep-test.md was removed' '$LOG'"
scaffold "$T9z"
check "... setup does"                      "[ -f '$T9z/.codex-home/prompts/deep-test.md' ]"
check "the commands whose Codex prompts this project got are on record" "grep -q '^CODEX_PROMPTS=.*deep-test' '$T9z/.ai-dev-kit-config'"
{ grep -v '^CODEX_PROMPTS=' "$T9z/.ai-dev-kit-config"; echo 'CODEX_PROMPTS=pr-review'; } > "$T9z/.cfg"; mv "$T9z/.cfg" "$T9z/.ai-dev-kit-config"
rm -f "$T9z/.codex-home/prompts/deep-test.md" "$T9z/.codex-home/prompts/pr-review.md"   # as after a kit that shipped pr-review only
update "$T9z" --yes
check "update.sh does write the prompt of a command the kit added since" "[ -f '$T9z/.codex-home/prompts/deep-test.md' ] && [ ! -e '$T9z/.codex-home/prompts/pr-review.md' ]"
scaffold "$T9z"
mkdir "$T9z/.aside"; mv "$T9z/docs/guides" "$T9z/.aside/guides"; mv "$T9z/.claude/commands/fill-agents.md" "$T9z/.aside/"
before="$(grep '^sum ' "$T9z/.ai-dev-kit-config" | cksum)"
update "$T9z" --yes                              # as when update.sh runs on a branch that lacks the kit's files
mv "$T9z/.aside/guides" "$T9z/docs/guides"; mv "$T9z/.aside/fill-agents.md" "$T9z/.claude/commands/"; rmdir "$T9z/.aside"
check "update.sh keeps the record of kit files that are absent for now" "[ \"$before\" = \"\$(grep '^sum ' '$T9z/.ai-dev-kit-config' | cksum)\" ]"
WANT_GRAPHIFY=1 scaffold "$T9z"
check "... so they are still the kit's when they are back" "grep -qi graphify '$T9z/.claude/commands/fill-agents.md' && ! grep -q '^sum edited' '$T9z/.ai-dev-kit-config'"
T9a="$(newdir)"; WANT_HOOKS=1 scaffold "$T9a"; cp "$T9a/.ai-dev-kit-manifest" "$ROOT/manifest.before"
mkdir "$T9a/.aside"; for p in .claude .codex .github docs AGENTS.md CLAUDE.md; do mv "$T9a/$p" "$T9a/.aside/"; done   # a branch with none of the kit's files
update "$T9a" --yes
for p in .claude .codex .github docs AGENTS.md CLAUDE.md; do rm -rf "${T9a:?}/$p"; mv "$T9a/.aside/$p" "$T9a/$p"; done; rmdir "$T9a/.aside"
check "update.sh on a branch without the kit's files forgets none of them" "cmp -s '$ROOT/manifest.before' '$T9a/.ai-dev-kit-manifest'"
uninstall "$T9a" --yes
check "... so uninstall still removes them all" "[ ! -e '$T9a/.claude/hooks/guard-bash.py' ] && [ ! -e '$T9a/.codex/config.toml' ] && [ ! -e '$T9a/docs/guides' ]"
T9s="$(newdir)"; mkdir -p "$T9s/.claude"          # committed by a team: already says off, laid out its own way
printf '{ "permissions": {"allow": []},\n      "env": {"PONYTAIL_DEFAULT_MODE": "off", "TZ": "UTC"} }\n' > "$T9s/.claude/settings.json"
before="$(cksum < "$T9s/.claude/settings.json")"
WANT_HOOKS="" scaffold "$T9s"
check "a settings.json that already says off keeps its bytes" "[ \"$before\" = \"\$(cksum < '$T9s/.claude/settings.json')\" ] && [ ! -e '$T9s/.claude/settings.json.adk-bak' ]"
uninstall "$T9s" --yes
check "... and uninstall leaves it alone"   "[ \"$before\" = \"\$(cksum < '$T9s/.claude/settings.json')\" ]"
T9f="$(newdir)"; mkdir -p "$T9f/.claude"; printf '{"env":{"PONYTAIL_DEFAULT_MODE":"full"}}\n' > "$T9f/.claude/settings.json"
scaffold "$T9f"
check "a mode you set yourself is not overridden" "[ \"\$(cat '$T9f/.claude/settings.json')\" = '{\"env\":{\"PONYTAIL_DEFAULT_MODE\":\"full\"}}' ]"
T9e="$(newdir)"; mkdir -p "$T9e/.claude"; printf '{"mine":true}\n' > "$T9e/.claude/settings.json"
scaffold "$T9e"
python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d["added_later"]=1; json.dump(d,open(p,"w"))' "$T9e/.claude/settings.json"
uninstall "$T9e" --yes
check "what you add after setup survives uninstall" "json '$T9e/.claude/settings.json' 'd == {\"mine\": True, \"added_later\": 1}' && [ ! -e '$T9e/.claude/settings.json.adk-bak' ]"
addkey()    { python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p)); d[sys.argv[2]]=json.loads(sys.argv[3]); json.dump(d,open(p,"w"),indent=2)' "$@"; }
T9k="$(newdir)"; mkdir -p "$T9k/.claude"; printf '{"mine":true}\n' > "$T9k/.claude/settings.json"
scaffold "$T9k"; addkey "$T9k/.claude/settings.json" model '"my-own-model"'
uninstall "$T9k" --yes
check "a model you set yourself after setup is not the kit's to remove" "json '$T9k/.claude/settings.json' 'd == {\"mine\": True, \"model\": \"my-own-model\"}'"
T9l="$(newdir)"; scaffold "$T9l"; addkey "$T9l/.claude/settings.json" model '"my-own-model"'
uninstall "$T9l" --yes
check "... nor is a settings.json the kit created, once it holds your model" "json '$T9l/.claude/settings.json' 'd[\"model\"] == \"my-own-model\" and \"env\" not in d'"
T9p="$(newdir)"; mkdir -p "$T9p/.claude"; printf '{"mine":true}\n' > "$T9p/.claude/settings.json"
CLAUDE_MODEL=pinned-by-flag scaffold "$T9p"
check "--claude-model is merged into your settings.json too" "json '$T9p/.claude/settings.json' 'd == {\"mine\": True, \"env\": {\"PONYTAIL_DEFAULT_MODE\": \"off\"}, \"model\": \"pinned-by-flag\"}'"
scaffold "$T9p"; uninstall "$T9p" --yes
check "... and uninstall takes the pinned model out with the rest" "[ \"\$(cat '$T9p/.claude/settings.json')\" = '{\"mine\":true}' ] && [ ! -e '$T9p/.claude/settings.json.adk-bak' ]"
T9q="$(newdir)"; CLAUDE_MODEL=pinned-by-flag scaffold "$T9q"; uninstall "$T9q" --yes
check "a settings.json the kit created, with the model it pinned, is removed" "[ ! -e '$T9q/.claude' ]"
T9d="$(newdir)"; mkdir -p "$T9d/.claude"; printf '{"mine":true}\n' > "$T9d/.claude/settings.json"
scaffold "$T9d"; rm -f "$T9d/.claude/settings.json"            # you deleted the merged file
uninstall "$T9d" --yes
check "a deleted settings.json: your original comes back, no backup is left" "[ \"\$(cat '$T9d/.claude/settings.json')\" = '{\"mine\":true}' ] && [ ! -e '$T9d/.claude/settings.json.adk-bak' ]"
T9x="$(newdir)"; mkdir -p "$T9x/.claude"; printf '{"mine":true}\n' > "$T9x/.claude/settings.json"
scaffold "$T9x"; printf '{ broken\n' > "$T9x/.claude/settings.json"
uninstall "$T9x" --yes
check "a settings.json that no longer parses is left, with its backup" "[ \"\$(cat '$T9x/.claude/settings.json')\" = '{ broken' ] && [ \"\$(cat '$T9x/.claude/settings.json.adk-bak')\" = '{\"mine\":true}' ]"
T9m="$(newdir)"; mkdir -p "$T9m/.claude"; printf '{ this is not json\n' > "$T9m/.claude/settings.json"
scaffold "$T9m"
check "an unparsable settings.json is left alone" "[ \"\$(cat '$T9m/.claude/settings.json')\" = '{ this is not json' ]"
T10="$(newdir)"; mkdir -p "$T10/docs/guides"; printf 'my guide\n' > "$T10/docs/guides/develop-a-feature.md"
ON_CONFLICT=backup scaffold "$T10"
check "--on-conflict=backup replaces a file and keeps a backup" "[ \"\$(cat '$T10/docs/guides/develop-a-feature.md.adk-bak')\" = 'my guide' ] && [ \"\$(cat '$T10/docs/guides/develop-a-feature.md')\" != 'my guide' ] && grep -qx 'docs/guides/develop-a-feature.md' '$T10/.ai-dev-kit-manifest'"
uninstall "$T10" --yes
check "uninstall restores what was backed up" "[ \"\$(cat '$T10/docs/guides/develop-a-feature.md')\" = 'my guide' ] && [ ! -e '$T10/docs/guides/develop-a-feature.md.adk-bak' ]"

echo "=== K) uninstall removes only what the kit put there ==="
T11="$(newdir)"; : > "$CALLS"
GITIGNORE_GENERATED=1 OSPEC=1 scaffold "$T11"
check "--gitignore: generated files are ignored" "grep -qx '/AGENTS.md' '$T11/.gitignore' && grep -qx '/.claude/settings.json' '$T11/.gitignore' && grep -qx '/docs/roadmap.md' '$T11/.gitignore' && grep -qx '/.github/pull_request_template.md' '$T11/.gitignore'"
before="$(cksum < "$T11/.gitignore")"; GITIGNORE_GENERATED=1 OSPEC=1 scaffold "$T11"
check "--gitignore: the same list, in the same order, on the next run" "[ \"$before\" = \"\$(cksum < '$T11/.gitignore')\" ]"
OSPEC=1 scaffold "$T11"
check "--gitignore sticks on a run without the flag" "[ \"$before\" = \"\$(cksum < '$T11/.gitignore')\" ]"
T11n="$(newdir)"; GITIGNORE_GENERATED=1 scaffold "$T11n"; NO_GITIGNORE=1 scaffold "$T11n"
check "--no-gitignore turns it off"         "! grep -q '^/' '$T11n/.gitignore' && grep -qx '.ai-dev-kit-manifest' '$T11n/.gitignore'"
echo 'spec' > "$T11/openspec/specs/mine.md"
# What an older kit version left: /openspec-* skills in the project, recorded as its own.
mkdir -p "$T11/.agents/skills/openspec-propose" "$T11/.claude/skills"
ln -s ../../.agents/skills/openspec-propose "$T11/.claude/skills/openspec-propose"
sed 's/^OPENSPEC=$/OPENSPEC=1/' "$T11/.ai-dev-kit-config" > "$T11/cfg.tmp" && mv "$T11/cfg.tmp" "$T11/.ai-dev-kit-config"
GITIGNORE_GENERATED=1 OSPEC=1 scaffold "$T11"
check "a later run still knows the older kit's skills are its own" "grep -qx 'OPENSPEC=1' '$T11/.ai-dev-kit-config'"
uninstall "$T11" --yes
check "skills an older kit installed are removed" "[ ! -e '$T11/.agents' ] && [ ! -e '$T11/.claude/skills' ]"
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
echo '# our own extra rule' >> "$T13b/.claude/hooks/guard-bash.py"
WANT_HOOKS=1 scaffold "$T13b"
check "--with-hooks again keeps a guardrail script you edited" "grep -q 'our own extra rule' '$T13b/.claude/hooks/guard-bash.py'"
T13e="$(newdir)"; mkdir -p "$T13e/.claude/hooks"; printf '#!/bin/sh\n' > "$T13e/.claude/hooks/our-format.sh"   # a hook of yours, where hooks usually live
printf '{"hooks":{"PreToolUse":[{"matcher":"Edit","hooks":[{"type":"command","command":"$CLAUDE_PROJECT_DIR/.claude/hooks/our-format.sh"}]}]}}\n' > "$T13e/.claude/settings.json"
cp "$T13e/.claude/settings.json" "$ROOT/own-hook.json"
WANT_HOOKS=1 scaffold "$T13e"
check "a hook of yours in .claude/hooks/ is not taken for the kit's" "grep -q our-format.sh '$T13e/.claude/settings.json' && grep -q guard-bash.py '$T13e/.claude/settings.json'"
uninstall "$T13e" --yes
check "... and uninstall gives settings.json back as it was, your hook included" "cmp -s '$T13e/.claude/settings.json' '$ROOT/own-hook.json' && [ -f '$T13e/.claude/hooks/our-format.sh' ] && [ ! -e '$T13e/.claude/hooks/guard-bash.py' ]"
T13d="$(newdir)"; WANT_HOOKS=1 scaffold "$T13d"
echo '# as an older kit wrote it' >> "$T13d/.claude/hooks/guard-bash.py"       # an older version of the script, on record as the kit's
sed -i.x "s|^sum .* \.claude/hooks/guard-bash\.py\$|sum $(cksum < "$T13d/.claude/hooks/guard-bash.py" | tr ' ' :) .claude/hooks/guard-bash.py|" "$T13d/.ai-dev-kit-config"; rm -f "$T13d/.ai-dev-kit-config.x"
python3 "$KIT/lib/hooks_merge.py" --remove "$T13d/.claude/settings.json"        # ... in a project where you unwired the hooks yourself
update "$T13d" --yes
check "update.sh brings a guardrail script up to date, without --with-hooks" "cmp -s '$T13d/.claude/hooks/guard-bash.py' '$KIT/templates/claude/hooks/guard-bash.py'"
check "... and leaves the wiring as you have it" "! grep -q guard-bash.py '$T13d/.claude/settings.json'"
T13f="$(newdir)"; scaffold "$T13f"; update "$T13f" --yes
check "a project without the hooks gets none from a plain run or an update" "[ ! -e '$T13f/.claude/hooks' ]"

echo "=== L2) the retired process hooks leave a project an older kit set up ==="
T13c="$(newdir)"; legacy "$T13c"; S13c="$T13c/.claude/settings.json"
python3 - "$S13c" <<'PY'
import json, sys
p = sys.argv[1]; d = json.load(open(p))
d["hooks"]["Stop"].append({"hooks": [{"type": "command", "command": "my-stop-hook.sh"}]})
json.dump(d, open(p, "w"), indent=2)
PY
check "fixture: the older kit wired four hooks" "[ \$(ls '$T13c/.claude/hooks' | wc -l) -eq 4 ] && grep -q process-gate.py '$S13c' && grep -q process-stop.py '$S13c'"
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
T12c="$(newdir)"; printf '# my own notes\n' > "$T12c/CLAUDE.md"; scaffold "$T12c"; rm -f "$T12c/CLAUDE.md"   # you removed the merged file
uninstall "$T12c" --dry-run
check "uninstall --dry-run leaves the backup of your CLAUDE.md alone" "[ \"\$(cat '$T12c/CLAUDE.md.adk-bak' 2>/dev/null)\" = '# my own notes' ]"
uninstall "$T12c" --yes
check "uninstall puts your CLAUDE.md back when the merged one is gone" "[ \"\$(cat '$T12c/CLAUDE.md' 2>/dev/null)\" = '# my own notes' ] && [ ! -e '$T12c/CLAUDE.md.adk-bak' ]"

echo "=== N) setup.sh end to end (every installer stubbed) ==="
T14="$(newdir)"; : > "$CALLS"
if setup "$T14" --agents=claude,codex,copilot --with-all-extras; then ok "full setup exits 0"; else fail "full setup exits 0"; fi
check "superpowers installed (Claude)"      "called 'claude plugin install superpowers@superpowers-marketplace'"
check "superpowers installed (Copilot CLI)" "called 'copilot plugin install superpowers@superpowers-marketplace'"
check "ponytail installed (Claude)"         "called 'claude plugin install ponytail@ponytail'"
check "openspec initialized, without skills" "called 'openspec init --tools none'"
check "graph built"                         "called 'graphify update .'"
for f in AGENTS.md CLAUDE.md .claude/settings.json .codex/config.toml .github/copilot-instructions.md \
         .github/workflows/copilot-setup-steps.yml .github/workflows/openspec-validate.yml \
         openspec/config.yaml .claude/hooks/guard-bash.py \
         docs/guides/develop-a-feature.md .ai-dev-kit-manifest; do
  check "created $f"                        "[ -e '$T14/$f' ]"
done
check "--with-all-extras: guardrails only, no process hook" "[ ! -e '$T14/.claude/hooks/process-gate.py' ] && ! grep -q 'process-' '$T14/.claude/settings.json'"
check "config records graphify"             "grep -qx 'GRAPHIFY=1' '$T14/.ai-dev-kit-config'"
check "no /openspec-* skill lands in the project" "[ ! -e '$T14/.agents' ] && [ ! -e '$T14/.claude/skills' ]"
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
check "the summary says how work starts"    "grep -q 'Lane: small, because' '$LOG' && grep -q '/fill-agents' '$LOG' && ! grep -q 'openspec-propose' '$LOG'"
T15i="$(newdir)"; : > "$CALLS"                # no --yes: questions would be asked
( cd "$T15i" && HOME="$T15i/.home" CODEX_HOME="$T15i/.codex-home" notty bash "$KIT/setup.sh" "$T15i" --agents=claude --no-gitignore --no-extras >"$LOG" 2>&1 ) || fail "setup without --yes exits 0"
check "Superpowers is installed without asking" "called 'claude plugin install superpowers@superpowers-marketplace' && ! grep -qi 'Install Superpowers' '$LOG'"
check "... and nothing else is asked either" "! grep -q '\[y/n\]' '$LOG'"
T15q="$(newdir)"; mkdir -p "$T15q/docs/guides"; printf 'my guide\n' > "$T15q/docs/guides/develop-a-feature.md"
( cd "$T15q" && HOME="$T15q/.home" CODEX_HOME="$T15q/.codex-home" notty bash "$KIT/setup.sh" "$T15q" --agents=claude --no-gitignore --no-extras >"$LOG" 2>&1 ) || fail "setup without --yes, beside a file of yours, exits 0"
check "without --yes a file of yours is asked about, and the default keeps it" "grep -q 'docs/guides/develop-a-feature.md already exists' '$LOG' && [ \"\$(cat '$T15q/docs/guides/develop-a-feature.md')\" = 'my guide' ] && [ ! -e '$T15q/docs/guides/develop-a-feature.md.adk-bak' ]"
check "default: ponytail off, no model pinned" "json '$T15/.claude/settings.json' 'd[\"env\"] == {\"PONYTAIL_DEFAULT_MODE\": \"off\"} and \"model\" not in d'"
setup "$T15" --agents=claude --claude-model=claude-test-9 || fail "setup --claude-model exits 0"
check "--claude-model: pinned on request"   "json '$T15/.claude/settings.json' 'd[\"model\"] == \"claude-test-9\" and d[\"env\"] == {\"PONYTAIL_DEFAULT_MODE\": \"off\"}'"
check "default: no graphify, no hooks"      "! called graphify && [ ! -e '$T15/.claude/hooks' ] && grep -qx 'GRAPHIFY=' '$T15/.ai-dev-kit-config'"
check "default: only Claude files"          "[ ! -e '$T15/.codex' ] && [ ! -e '$T15/.github/copilot-instructions.md' ]"
T16="$(newdir)"; : > "$CALLS"
if setup "$T16" --agents=claude --no-superpowers --no-ponytail --no-openspec --with-grep --with-process-hooks; then
  ok "opt-outs + removed flags exit 0"; else fail "opt-outs + removed flags exit 0"; fi
check "opt-outs: no installer runs"         "! grep -qE 'install|init' '$CALLS'"
check "--no-superpowers: told which lanes need it" "grep -q 'medium and large lanes' '$LOG'"
check "opt-outs: no OpenSpec files"         "[ ! -e '$T16/openspec' ] && [ ! -e '$T16/.github/workflows/openspec-validate.yml' ]"
check "removed flag is announced"           "grep -q -- '--with-grep was removed' '$LOG'"
check "the retired --with-process-hooks is announced, and installs nothing" "grep -q -- '--with-process-hooks was removed' '$LOG' && [ ! -e '$T16/.claude/hooks' ]"
check "a new project: nothing the workflow points at is missing" "! grep -q 'which the workflow in CLAUDE.md refers to' '$LOG'"
T16b="$(newdir)"; printf '# our own agents file\n' > "$T16b/AGENTS.md"
setup "$T16b" --agents=claude --no-superpowers --no-ponytail --no-openspec || fail "setup beside an own AGENTS.md exits 0"
check "an AGENTS.md without the sections the workflow points at is flagged" "grep -q 'AGENTS.md has no \"Contracts\", \"Risk areas\" and \"Hardware safety\" sections' '$LOG' && grep -q '/fill-agents' '$LOG'"
T16c="$(newdir)"; : > "$CALLS"
( PATH="$OLDCLI:$PATH" setup "$T16c" --agents=claude --no-ponytail --no-openspec ) || fail "setup with a failing plugin install exits 0"
check "Superpowers could not be installed: told which lanes need it" "grep -q 'medium and large lanes' '$LOG'"
T17="$(newdir)"; : > "$CALLS"
if STUB_OPENSPEC_VERSION=1.0.0 setup "$T17" --agents=claude --no-superpowers --no-ponytail --openspec-version=v3.2.1; then
  ok "--openspec-version exits 0"; else fail "--openspec-version exits 0"; fi
check "--openspec-version: installed and pinned in CI" "called 'installer OPENSPEC_VERSION=3.2.1' && grep -q '@fission-ai/openspec@3.2.1\$' '$T17/.github/workflows/openspec-validate.yml'"
check "setup says which copy your shell runs when it is not the pinned one" "grep -q 'OpenSpec 3.2.1 is in ~/.local/bin, but .*/openspec (1.0.0) comes first on your PATH' '$LOG'"
W17="$T17/.github/workflows/openspec-validate.yml"; : > "$CALLS"
STUB_OPENSPEC_VERSION=1.0.0 setup "$T17" --agents=claude --no-superpowers --no-ponytail || fail "setup after --openspec-version exits 0"
check "the project's OpenSpec version sticks on a run without the flag" "grep -q '^==> OpenSpec 3.2.1 ' '$LOG' && grep -q '@fission-ai/openspec@3.2.1\$' '$W17' && ! called 'installer OPENSPEC_VERSION=$PIN'"
check "... and the copy already in ~/.local/bin is not downloaded again" "! called 'installer'"
: > "$CALLS"; STUB_OPENSPEC_VERSION=1.0.0 update "$T17" --yes
check "... and on update.sh"                "grep -q '@fission-ai/openspec@3.2.1\$' '$W17' && ! called 'installer OPENSPEC_VERSION=$PIN' && grep -q 'OpenSpec 3.2.1' '$LOG'"
check "update.sh: another copy first on your PATH is reported, not hidden" "grep -q 'comes first on your PATH' '$LOG' && ! grep -q 'is at the pinned version' '$LOG'"
T17s="$(newdir)"; scaffold "$T17s"; mkdir -p "$T17s/.home/.local/bin"       # the copy on your PATH is right; an old one sits in ~/.local/bin
printf '#!/bin/sh\n[ "$1" = --version ] && echo 1.0.0\n' > "$T17s/.home/.local/bin/openspec"; chmod +x "$T17s/.home/.local/bin/openspec"
: > "$CALLS"; update "$T17s" --yes
check "update.sh: a stale copy off your PATH does not make it report the wrong version" "! grep -q 'is still' '$LOG' && grep -q 'OpenSpec $PIN is installed' '$LOG' && ! called 'installer'"
NOOS="$(mktemp -d)"; cp "$STUB"/* "$NOOS"/; rm -f "$NOOS/openspec" "$NOOS/calls" "$NOOS/setup.log"   # a PATH with no openspec on it
T17n="$(newdir)"; scaffold "$T17n"; mkdir -p "$T17n/.home/.local/bin"
printf '#!/bin/sh\n[ "$1" = --version ] && echo %s\n' "$PIN" > "$T17n/.home/.local/bin/openspec"; chmod +x "$T17n/.home/.local/bin/openspec"
( PATH="$NOOS:/usr/bin:/bin:/usr/sbin:/sbin"; update "$T17n" --yes )
check "update.sh: the pinned copy in ~/.local/bin, off your PATH, is named where it is" "grep -q 'OpenSpec $PIN is installed (.*/.local/bin/openspec)' '$LOG'"
T17c="$(newdir)"; cp -R "$T17/." "$T17c/"; find "$T17c" -name '.ai-dev-kit-*' -delete; rm -rf "$T17c/.home"   # a teammate's clone
: > "$CALLS"; STUB_OPENSPEC_VERSION=1.0.0 setup "$T17c" --agents=claude --no-superpowers --no-ponytail || fail "teammate setup exits 0"
check "a teammate gets the version the committed CI check names" "called 'installer OPENSPEC_VERSION=3.2.1' && grep -q '@fission-ai/openspec@3.2.1\$' '$T17c/.github/workflows/openspec-validate.yml'"
: > "$CALLS"; STUB_OPENSPEC_VERSION=1.0.0 setup "$T17c" --agents=claude --no-superpowers --no-ponytail --openspec-version=4.0.0 || fail "setup --openspec-version on a clone exits 0"
check "an explicit --openspec-version still wins (and the CI check there is theirs: kept)" "called 'installer OPENSPEC_VERSION=4.0.0' && grep -q '@fission-ai/openspec@3.2.1\$' '$T17c/.github/workflows/openspec-validate.yml'"
check "... and the run says that the CI check still installs the other version" "grep -q 'openspec-validate.yml installs OpenSpec 3.2.1' '$LOG'"
T17w="$(newdir)"; setup "$T17w" --agents=claude,copilot --no-superpowers --no-ponytail || fail "setup with Copilot exits 0"
check "one OpenSpec version in every file: nothing to warn about" "! grep -q 'installs OpenSpec' '$LOG'"
setup "$T17w" --agents=claude,copilot --no-superpowers --no-ponytail --openspec-version=3.2.1 || fail "setup --openspec-version beside Copilot exits 0"
check "copilot-setup-steps.yml, written once, is named when it installs another version" "grep -q 'copilot-setup-steps.yml installs OpenSpec $PIN' '$LOG' && ! grep -q 'openspec-validate.yml installs OpenSpec' '$LOG'"
if setup "$T17" --agents=claude --openspec-version='2.1.0;id' 2>/dev/null; then fail "a malformed --openspec-version is refused"; else ok "a malformed --openspec-version is refused"; fi
if bash "$KIT/setup.sh" --help | grep -A1 -- '--openspec-version=' | grep -q "default: $PIN;"; then ok "--help names the pinned default"; else fail "--help names the pinned default"; fi

echo "=== O) a project the published kit set up: new versions, retired pieces gone, your edits kept ==="
upgrade()   { OSPEC=1 scaffold "$1"; }        # the next setup run in that project
NEW="$(newdir)"; WANT_HOOKS=1 OSPEC=1 scaffold "$NEW"   # what a new project with the same choices gets
same()      { cmp -s "$1/$3" "$2/$3"; }      # same <dir> <dir> <path>
# refreshed <dir> : every file the kit regenerates is byte-identical to the new project's.
refreshed() { local f; for f in docs/guides/develop-a-feature.md docs/guides/test-a-feature.md \
                .github/workflows/openspec-validate.yml .github/copilot-instructions.md CLAUDE.md \
                $(cd "$NEW" && ls .claude/commands/*.md .github/prompts/*.prompt.md); do
                same "$1" "$NEW" "$f" || { echo "    (differs: $f)"; return 1; }; done; }
TL="$(newdir)"; legacy "$TL"
check "fixture: the old flow, no workflow, no checksums" "grep -q 'APPROVED.md' '$TL/docs/guides/develop-a-feature.md' && grep -q 'openspec-archive-change' '$TL/.claude/commands/verify-feature.md' && ! grep -q 'Pick a lane' '$TL/CLAUDE.md' && ! grep -q '^sum ' '$TL/.ai-dev-kit-config'"
cp "$TL/AGENTS.md" "$ROOT/agents.before"
upgrade "$TL"
check "upgrade: guides, CI check, commands, prompts and CLAUDE.md are the new versions" "refreshed '$TL'"
check "upgrade: process hooks removed and unwired" "[ ! -e '$TL/.claude/hooks/process-gate.py' ] && [ ! -e '$TL/.claude/hooks/process-stop.py' ] && ! grep -q 'process-' '$TL/.claude/settings.json'"
check "upgrade: guardrail hooks kept"       "[ -f '$TL/.claude/hooks/guard-bash.py' ] && grep -q guard-bash.py '$TL/.claude/settings.json'"
check "upgrade: settings.json gains ponytail-off and keeps its model" "json '$TL/.claude/settings.json' 'd[\"env\"][\"PONYTAIL_DEFAULT_MODE\"] == \"off\" and d[\"model\"] == \"claude-opus-4-8\"'"
check "upgrade: PR template, roadmap and decision log arrive" "[ -f '$TL/.github/pull_request_template.md' ] && [ -f '$TL/docs/roadmap.md' ] && [ -f '$TL/docs/decisions/DECISIONS.md' ]"
check "upgrade: AGENTS.md is yours and is not rewritten" "cmp -s '$TL/AGENTS.md' '$ROOT/agents.before'"
check "upgrade: the manifest lists what a new project's does" "[ \"\$(sort '$TL/.ai-dev-kit-manifest')\" = \"\$(sort '$NEW/.ai-dev-kit-manifest')\" ]"
before="$(snapshot "$TL")"; upgrade "$TL"
check "upgrade: the run after changes nothing" "[ \"\$before\" = \"\$(snapshot '$TL')\" ]"
TL2="$(newdir)"; legacy "$TL2"                  # ... where the team edited what the kit wrote
edited="docs/guides/test-a-feature.md .github/workflows/openspec-validate.yml .claude/hooks/process-gate.py .claude/commands/pr-review.md .github/prompts/deep-test.prompt.md .github/copilot-instructions.md"
for f in $edited AGENTS.md .github/workflows/copilot-setup-steps.yml; do echo '# our team rule' >> "$TL2/$f"; done
kept()      { local f; for f in $edited; do grep -q 'our team rule' "$1/$f" || { echo "    (lost: $f)"; return 1; }; done; }
upgrade "$TL2"
check "upgrade: every file you edited is kept: guide, CI check, command, prompt, instructions" "kept '$TL2'"
check "... and the ones you did not are replaced" "same '$TL2' '$NEW' docs/guides/develop-a-feature.md && same '$TL2' '$NEW' .claude/commands/verify-feature.md && same '$TL2' '$NEW' .github/prompts/pr-review.prompt.md"
check "upgrade: a retired hook you edited stays as a file, unwired" "grep -q 'our team rule' '$TL2/.claude/hooks/process-gate.py' && ! grep -q 'process-' '$TL2/.claude/settings.json' && [ ! -e '$TL2/.claude/hooks/process-stop.py' ]"
update "$TL2" --yes
check "update.sh keeps them as well"        "kept '$TL2'"
uninstall "$TL2" --yes
check "uninstall after an upgrade keeps what you had edited" "kept '$TL2' && grep -q 'our team rule' '$TL2/AGENTS.md' && grep -q 'our team rule' '$TL2/.github/workflows/copilot-setup-steps.yml'"
check "... and removes what you had not"    "[ ! -e '$TL2/docs/guides/develop-a-feature.md' ] && [ ! -e '$TL2/.claude/commands/verify-feature.md' ] && [ ! -e '$TL2/.github/prompts/pr-review.prompt.md' ]"
TL3="$(newdir)"; legacy "$TL3"                  # ... where the manifest claims files the team has since written itself
for f in docs/guides/develop-a-feature.md docs/guides/test-a-feature.md .github/workflows/openspec-validate.yml; do
  printf 'the team wrote this\n' > "$TL3/$f"
done
upgrade "$TL3"
check "a stale manifest does not make the kit replace a team's files" "[ \"\$(cat '$TL3/docs/guides/develop-a-feature.md' '$TL3/docs/guides/test-a-feature.md' '$TL3/.github/workflows/openspec-validate.yml' | sort -u)\" = 'the team wrote this' ]"
uninstall "$TL3" --yes
check "... nor remove them on uninstall"    "[ \"\$(cat '$TL3/docs/guides/develop-a-feature.md' '$TL3/docs/guides/test-a-feature.md' '$TL3/.github/workflows/openspec-validate.yml' | sort -u)\" = 'the team wrote this' ]"
TL8="$(newdir)"; legacy "$TL8"; rm -f "$TL8"/.ai-dev-kit-*   # ... cloned by a teammate: the old files, no manifest
upgrade "$TL8"
check "no manifest: untouched files of the older kit are still recognised and replaced" "refreshed '$TL8'"
check "... and its process hooks removed"   "[ ! -e '$TL8/.claude/hooks/process-gate.py' ] && [ ! -e '$TL8/.claude/hooks/process-stop.py' ] && ! grep -q 'process-' '$TL8/.claude/settings.json'"
TL9="$(newdir)"; legacy "$TL9"; echo '# filled in' >> "$TL9/AGENTS.md"   # ... uninstalled without ever being upgraded
uninstall "$TL9" --yes
check "uninstalling an older kit's project: its untouched files go" "[ ! -e '$TL9/.claude/commands' ] && [ ! -e '$TL9/.github/prompts' ] && [ ! -e '$TL9/docs/guides' ] && [ ! -e '$TL9/.claude/hooks' ] && [ ! -e '$TL9/.claude/settings.json' ]"
check "... and the AGENTS.md you filled in stays" "grep -q 'filled in' '$TL9/AGENTS.md'"
TLa="$(newdir)"; legacy "$TLa"; printf '{"mine":true}\n' > "$TLa/.claude/settings.json.adk-bak"   # ... whose settings.json that kit had replaced
uninstall "$TLa" --yes
check "an older kit's replaced settings.json: your original is put back" "[ \"\$(cat '$TLa/.claude/settings.json')\" = '{\"mine\":true}' ] && [ ! -e '$TLa/.claude/settings.json.adk-bak' ]"
TLb="$(newdir)"; legacy "$TLb"; printf '{"mine":true}\n' > "$TLb/.claude/settings.json.adk-bak"
addkey "$TLb/.claude/settings.json" permissions '{"allow": ["Bash(ls:*)"]}'      # ... and you added to the kit's copy since
upgrade "$TLb"; uninstall "$TLb" --yes
check "... unless you added to the kit's copy: then both stay, minus the kit's keys" "json '$TLb/.claude/settings.json' 'd == {\"\$schema\": d[\"\$schema\"], \"permissions\": {\"allow\": [\"Bash(ls:*)\"]}}' && [ \"\$(cat '$TLb/.claude/settings.json.adk-bak')\" = '{\"mine\":true}' ]"
TLd="$(newdir)"; legacy "$TLd"; rm -f "$TLd/.ai-dev-kit-config"; printf '{"mine":true}\n' > "$TLd/.claude/settings.json.adk-bak"
uninstall "$TLd" --yes                           # ... from a kit so old that it kept no config file
check "a project without a config file uninstalls all the same" "[ \"\$(cat '$TLd/.claude/settings.json')\" = '{\"mine\":true}' ] && [ ! -e '$TLd/.claude/commands' ]"
TLe="$(newdir)"; legacy "$TLe"; printf 'model = "mine"\n' > "$TLe/.codex/config.toml.adk-bak"   # ... which had replaced your Codex config
uninstall "$TLe" --yes
check "a replaced file the kit cannot tell about: both copies stay, and it says why" "[ -f '$TLe/.codex/config.toml' ] && [ \"\$(cat '$TLe/.codex/config.toml.adk-bak')\" = 'model = \"mine\"' ] && grep -q '.codex/config.toml.*cannot tell' '$LOG' && ! grep -q '.codex/config.toml.*changed after' '$LOG'"
TLm="$(newdir)"; git -C "$TLm" init -q -b master; commit "$TLm"                 # ... in a repository whose default branch is master
git -C "$TLm" update-ref refs/remotes/origin/master HEAD; git -C "$TLm" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/master
legacy "$TLm"; upgrade "$TLm"
check "upgrade: the older kit's hard-coded main is not taken for the default branch" "pushes_to '$TLm' master"
TLc="$(newdir)"; legacy "$TLc"; upgrade "$TLc"; uninstall "$TLc" --yes
check "an upgraded project: the model the older kit pinned goes with its settings.json" "[ ! -e '$TLc/.claude/settings.json' ]"
TL4="$(newdir)"; legacy "$TL4"                  # ... upgraded by update.sh instead of a setup run
update "$TL4" --yes
check "update.sh: the same refresh, for all three agents" "refreshed '$TL4'"
check "update.sh: retired hooks gone"       "[ ! -e '$TL4/.claude/hooks/process-gate.py' ] && ! grep -q 'process-' '$TL4/.claude/settings.json'"
TLx="$(newdir)"; legacy "$TLx"; mkdir "$TLx/.aside"; mv "$TLx/.codex" "$TLx/.aside/"   # ... first updated where its Codex config is absent
update "$TLx" --yes; mv "$TLx/.aside/.codex" "$TLx/.codex"; rmdir "$TLx/.aside"
check "update.sh reads an older kit's agents off its manifest, not off what is there today" "grep -qx 'AGENTS=claude,codex,copilot' '$TLx/.ai-dev-kit-config' && grep -qx '.codex/config.toml' '$TLx/.ai-dev-kit-manifest'"
check "update.sh: the Codex config keeps its model" "grep -qx 'model = \"gpt-5.5\"' '$TL4/.codex/config.toml'"
before="$(snapshot "$TL4")"; update "$TL4" --yes
check "update.sh: the run after changes nothing" "[ \"\$before\" = \"\$(snapshot '$TL4')\" ]"
TL5="$(newdir)"; legacy "$TL5"; before="$(snapshot "$TL5")"
update "$TL5" --dry-run
check "update.sh --dry-run: the project is left as it is" "[ \"\$before\" = \"\$(snapshot '$TL5')\" ]"
check "update.sh: what the new kit adds arrives too" "[ -f '$TL4/.github/pull_request_template.md' ] && [ -f '$TL4/docs/roadmap.md' ] && [ -f '$TL4/docs/decisions/DECISIONS.md' ]"
gone="docs/roadmap.md docs/guides/test-a-feature.md .claude/commands/deep-test.md .github/pull_request_template.md .codex/config.toml AGENTS.md"
for f in $gone; do rm -f "$TL4/$f"; done           # ... then you remove some of the kit's files on purpose
absent()    { local f; for f in $gone; do [ ! -e "$1/$f" ] || { echo "    (came back: $f)"; return 1; }; done; }
update "$TL4" --yes
check "update.sh does not bring back a kit file you removed" "absent '$TL4'"
update "$TL4" --yes
check "... on the update after that either" "absent '$TL4'"
upgrade "$TL4"
check "... setup does: that is what it is for" "[ -f '$TL4/docs/roadmap.md' ] && [ -f '$TL4/.claude/commands/deep-test.md' ] && [ -f '$TL4/AGENTS.md' ]"
TL7="$(newdir)"; mkdir -p "$TL7/.codex"; printf 'model = "ours"\n' > "$TL7/.codex/config.toml"   # set up for three agents,
scaffold "$TL7"; before="$(snapshot "$TL7")"                                                       # with a Codex config of its own
update "$TL7" --yes
check "update.sh: the agents are the ones setup was run with" "[ \"\$before\" = \"\$(snapshot '$TL7')\" ] && grep -q -- '--agents=claude,codex,copilot\$' '$TL7/docs/guides/develop-a-feature.md'"
TL6="$(newdir)"; GITIGNORE_GENERATED=1 scaffold "$TL6"; before="$(cksum < "$TL6/.gitignore")"
update "$TL6" --yes
check "update.sh: a project in --gitignore mode stays in it" "[ \"$before\" = \"\$(cksum < '$TL6/.gitignore')\" ]"
echo 'our team rule' >> "$TL6/docs/guides/test-a-feature.md"; echo 'our team rule' >> "$TL6/.claude/commands/pr-review.md"
GITIGNORE_GENERATED=1 scaffold "$TL6"
check "--gitignore: editing a kit file does not reorder the ignore list" "[ \"$before\" = \"\$(cksum < '$TL6/.gitignore')\" ]"

rm -rf "$ROOT" "$STUB" "$OLDCLI" "$REFUSE"
echo
echo "lifecycle: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
