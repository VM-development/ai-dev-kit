#!/usr/bin/env bash
#
# ai-dev-kit - set up a project for AI-assisted development across
# Claude Code (Claude), OpenAI Codex (GPT), and GitHub Copilot (any model).
#
# Usage:  ./setup.sh [TARGET_DIR] [options]
#
set -euo pipefail

ADK_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export ADK_ROOT

# ---- defaults -------------------------------------------------------------
TARGET_DIR="$(pwd)"
ASSUME_YES=""; QUIET=""; DRY_RUN=""
AGENTS_ARG=""
CLAUDE_MODEL=""                     # pinned only on request: --claude-model=NAME
CODEX_MODEL="gpt-5.5"
CODEX_REASONING="high"
WANT_SUPERPOWERS_ARG="yes"          # yes | no  (--no-superpowers)
WANT_PONYTAIL=1                     # default methodology tool; --no-ponytail opts out
WANT_OPENSPEC=1                     # default spec layer; --no-openspec opts out
WANT_GRAPHIFY=""                    # optional extra; --with-graphify opts in
NO_GRAPHIFY=""                      # --no-graphify: turn it off where an earlier run enabled it
GITIGNORE_GENERATED=""
NO_GITIGNORE=""
ON_CONFLICT="prompt"            # prompt | backup | skip | overwrite
WANT_HOOKS=""; NO_EXTRAS=""
SUPERPOWERS_MARKETPLACE="obra/superpowers-marketplace"
# shellcheck source=/dev/null
. "$ADK_ROOT/lib/install_openspec.sh"     # sets ADK_OPENSPEC_VERSION, the pinned default

usage() {
  cat <<EOF
ai-dev-kit setup

Usage: ./setup.sh [TARGET_DIR] [options]

  TARGET_DIR                  Project to configure (default: current directory)

Default tools, one job each: Superpowers (design, plan, implementation, code review),
ponytail (over-engineering review), OpenSpec (the main spec + a record of each large
change). Work is routed into four lanes - small, medium, large, experiment - which
CLAUDE.md describes after setup. Each tool has an opt-out below.

Options:
  --agents=LIST               Comma list of: claude,codex,copilot (default: prompt)
  --claude-model=NAME         Pin a Claude model in .claude/settings.json
                              (default: none - Claude Code's own choice applies)
  --codex-model=NAME          Default Codex/GPT model    (default: gpt-5.5)
  --codex-reasoning=LEVEL     Codex reasoning effort     (default: high)
  --no-superpowers            Skip Superpowers (the medium and large lanes are made of
                              its skills). --superpowers is accepted and changes
                              nothing: it is installed by default
  --no-ponytail               Skip the ponytail plugin install
  --no-openspec               Skip OpenSpec install + init
  --openspec-version=X        OpenSpec version to install and to pin in the CI check
                              (default: ${ADK_OPENSPEC_VERSION}; or set ADK_OPENSPEC_VERSION).
                              Without it, a project keeps the version its CI check names.
  --gitignore                 Add the generated files to .gitignore (keep them local).
                              A project set up this way stays so without the flag.
  --no-gitignore              Don't add generated files to .gitignore (and don't prompt);
                              turns --gitignore off where an earlier run enabled it
  --on-conflict=POLICY        When a file you already have collides: prompt | backup |
                              skip | overwrite (default: prompt; --yes treats it as
                              skip, so your file is kept). A file of the kit's that
                              you changed counts as yours.
  --with-graphify             Add graphify (code knowledge graph; Python/uv dependency,
                              graph rebuild needed after code changes). A project that
                              already has it enabled keeps it without the flag.
  --no-graphify               Turn graphify off for a project that enabled it earlier
  --with-hooks                Add Claude guardrail hooks (deny secrets/dangerous cmds)
  --with-all-extras           Enable both optional extras above
  --no-extras                 Don't prompt for optional extras
  -y, --yes                   Non-interactive; accept all defaults
  --quiet                     Reduce log output
  --dry-run                   Print planned actions; write/install nothing
  -h, --help                  Show this help
EOF
}

# ---- arg parsing ----------------------------------------------------------
while [ $# -gt 0 ]; do
  case "$1" in
    --agents=*)           AGENTS_ARG="${1#*=}" ;;
    --claude-model=*)     CLAUDE_MODEL="${1#*=}" ;;
    --codex-model=*)      CODEX_MODEL="${1#*=}" ;;
    --codex-reasoning=*)  CODEX_REASONING="${1#*=}" ;;
    --superpowers)        WANT_SUPERPOWERS_ARG="yes" ;;
    --no-superpowers)     WANT_SUPERPOWERS_ARG="no" ;;
    --no-ponytail)        WANT_PONYTAIL="" ;;
    --no-openspec)        WANT_OPENSPEC="" ;;
    --openspec-version=*) ADK_OPENSPEC_VERSION="${1#*=}"; ADK_OPENSPEC_VERSION="${ADK_OPENSPEC_VERSION#v}"; ADK_OPENSPEC_EXPLICIT=1 ;;
    --with-graphify)      WANT_GRAPHIFY=1 ;;
    --no-graphify)        WANT_GRAPHIFY=""; NO_GRAPHIFY=1 ;;
    --gitignore)          GITIGNORE_GENERATED=1 ;;
    --no-gitignore)       NO_GITIGNORE=1 ;;
    --on-conflict=*)      ON_CONFLICT="${1#*=}" ;;
    --with-hooks)         WANT_HOOKS=1 ;;
    --with-all-extras)    WANT_GRAPHIFY=1; WANT_HOOKS=1 ;;
    --with-process-hooks)
                          echo "note: $1 was removed (the process hooks are retired: the workflow has no APPROVED.md gate, and a project that has them loses them on this run); ignoring." >&2 ;;
    --with-grep|--with-journal)
                          echo "note: $1 was removed (Grep MCP / private-journal are no longer part of the kit); ignoring." >&2 ;;
    --no-extras)          NO_EXTRAS=1 ;;
    -y|--yes)             ASSUME_YES=1 ;;
    --quiet)              QUIET=1 ;;
    --dry-run)            DRY_RUN=1 ;;
    -h|--help)            usage; exit 0 ;;
    -*)                   echo "Unknown option: $1" >&2; usage; exit 2 ;;
    *)                    TARGET_DIR="$1" ;;
  esac
  shift
done

# ---- source libraries -----------------------------------------------------
for f in log detect prompt idempotent toolinfo \
         configure_claude configure_codex configure_copilot \
         install_graphify install_openspec install_ponytail scaffold; do
  # shellcheck source=/dev/null
  . "$ADK_ROOT/lib/$f.sh"
done

export ASSUME_YES QUIET DRY_RUN CLAUDE_MODEL CODEX_MODEL CODEX_REASONING \
       GITIGNORE_GENERATED ON_CONFLICT SUPERPOWERS_MARKETPLACE \
       WANT_GRAPHIFY NO_GRAPHIFY NO_GITIGNORE WANT_HOOKS WANT_PONYTAIL WANT_OPENSPEC

case "$ON_CONFLICT" in
  prompt|backup|skip|overwrite) ;;
  *) die "Invalid --on-conflict='$ON_CONFLICT' (use: prompt | backup | skip | overwrite)" ;;
esac
# The version ends up in a workflow file and on a command line: digits and dots first.
case "$ADK_OPENSPEC_VERSION" in
  [0-9]*) case "$ADK_OPENSPEC_VERSION" in *[!0-9A-Za-z.+-]*) die "Invalid OpenSpec version '$ADK_OPENSPEC_VERSION' (expected something like 2.1.0)" ;; esac ;;
  *) die "Invalid OpenSpec version '$ADK_OPENSPEC_VERSION' (expected something like 2.1.0)" ;;
esac
export ADK_OPENSPEC_VERSION ADK_OPENSPEC_EXPLICIT

# ---- selection helpers ----------------------------------------------------
choose_agents() {
  EN_CLAUDE=""; EN_CODEX=""; EN_COPILOT=""
  if [ -n "$AGENTS_ARG" ]; then
    case ",$AGENTS_ARG," in *,claude,*)  EN_CLAUDE=1 ;; esac
    case ",$AGENTS_ARG," in *,codex,*)   EN_CODEX=1 ;; esac
    case ",$AGENTS_ARG," in *,copilot,*) EN_COPILOT=1 ;; esac
  else
    confirm "Enable Claude Code (Claude models)?"   y && EN_CLAUDE=1  || true
    confirm "Enable OpenAI Codex (GPT models)?"     y && EN_CODEX=1   || true
    confirm "Enable GitHub Copilot (cloud agent)?"  y && EN_COPILOT=1 || true
  fi
  export EN_CLAUDE EN_CODEX EN_COPILOT
}

# Superpowers is installed without asking: two of the four lanes are made of its skills.
decide_superpowers() {
  WANT_SUPERPOWERS=1
  [ "$WANT_SUPERPOWERS_ARG" = no ] && WANT_SUPERPOWERS=""
  export WANT_SUPERPOWERS
}

decide_gitignore() {
  if [ -z "${GITIGNORE_GENERATED:-}" ] && [ -z "${NO_GITIGNORE:-}" ]; then
    if confirm "Add the generated files to .gitignore (keep them out of version control)?" n; then
      GITIGNORE_GENERATED=1
    fi
  fi
  export GITIGNORE_GENERATED
}

decide_extras() {
  local have="${WANT_GRAPHIFY:-}${WANT_HOOKS:-}"
  if [ -z "$have" ] && [ -z "$NO_EXTRAS" ] && [ -z "$ASSUME_YES" ]; then
    if confirm "Set up optional extras (graphify code graph, guardrail hooks)?" n; then
      confirm "  graphify - code knowledge graph (Python dep; rebuild after code changes)?" n && WANT_GRAPHIFY=1 || true
      [ -n "${EN_CLAUDE:-}" ] && { confirm "  Claude guardrail hooks - deny secrets/dangerous cmds?" y && WANT_HOOKS=1 || true; }
    fi
  fi
  export WANT_GRAPHIFY WANT_HOOKS
}

print_summary() {
  log_step "Done"
  log_info "Target: $TARGET_DIR"
  log_info "Agents: ${EN_CLAUDE:+Claude }${EN_CODEX:+Codex }${EN_COPILOT:+Copilot}"
  log_info "Tools:${WANT_SUPERPOWERS:+ superpowers}${WANT_PONYTAIL:+ ponytail (review only)}${WANT_OPENSPEC:+ openspec $ADK_OPENSPEC_VERSION}"
  [ -n "${GITIGNORE_GENERATED:-}" ] && log_info "Mode: local — generated files were added to .gitignore."
  if [ -n "${WANT_GRAPHIFY:-}${WANT_HOOKS:-}" ]; then
    log_info "Extras:${WANT_GRAPHIFY:+ graphify}${WANT_HOOKS:+ hooks}"
  fi
  echo
  log_info "Next steps:"
  log_dim "- Restart your agent, so that the plugins load."
  log_dim "- Fill in AGENTS.md - run /fill-agents: project rules, commands, contracts, risk areas."
  log_dim "- Then ask for work as usual. The agent names the lane first (\"Lane: small, because ...\")"
  log_dim "  and proceeds. How the lanes work: docs/guides/develop-a-feature.md"
  [ -n "${EN_CODEX:-}" ]   && log_dim "- Codex: open the project once and 'trust' it so .codex/config.toml loads."
  [ -n "${EN_COPILOT:-}" ] && log_dim "- Copilot: pick the model in the task model-picker; commit copilot-setup-steps.yml to the DEFAULT branch."
  [ -n "${WANT_GRAPHIFY:-}" ] && log_dim "- Keep the graph fresh after edits: graphify update ."
  echo
  log_dim "To undo everything ai-dev-kit added here: $ADK_ROOT/uninstall.sh \"$TARGET_DIR\""
}

# ---- main -----------------------------------------------------------------
main() {
  [ -d "$TARGET_DIR" ] || die "Target directory not found: $TARGET_DIR"
  TARGET_DIR="$(cd "$TARGET_DIR" && pwd)"; export TARGET_DIR

  detect_os; detect_arch; detect_pkg_mgr
  log_step "ai-dev-kit -> $TARGET_DIR   (${ADK_OS}/${ADK_ARCH}, pkg=${ADK_PKG})"
  is_dry && log_warn "DRY RUN - no installs or file writes will happen."

  choose_agents
  [ -n "${EN_CLAUDE:-}${EN_CODEX:-}${EN_COPILOT:-}" ] || die "No agents selected; nothing to do."
  # Models are NOT prompted for (a free-text answer is easy to fumble with a y/n reflex).
  # They come from defaults or --claude-model= / --codex-model=; the chosen value is logged below.
  [ -n "${EN_CLAUDE:-}" ] && log_dim "Claude model: ${CLAUDE_MODEL:-not pinned} (pin one with --claude-model=NAME)"
  [ -n "${EN_CODEX:-}" ]  && log_dim "Codex model:  $CODEX_MODEL (change with --codex-model=NAME)"
  decide_superpowers
  resolve_local_mode            # a project that ignores its generated files keeps doing so
  decide_gitignore
  resolve_graphify              # a project that already uses graphify keeps it
  decide_extras

  if [ -n "${EN_CLAUDE:-}" ]; then
    if is_dry; then log_info "[dry] configure Claude Code (superpowers=${WANT_SUPERPOWERS:-no})"; else configure_claude; fi
  fi
  if [ -n "${EN_CODEX:-}" ]; then
    if is_dry; then log_info "[dry] configure Codex (superpowers=${WANT_SUPERPOWERS:-no})"; else configure_codex; fi
  fi
  if [ -n "${EN_COPILOT:-}" ]; then
    if is_dry; then log_info "[dry] configure Copilot (superpowers=${WANT_SUPERPOWERS:-no})"; else configure_copilot; fi
  fi

  if [ -n "${WANT_PONYTAIL:-}" ]; then
    if is_dry; then log_info "[dry] install ponytail plugin"; else install_ponytail; fi
  fi

  if [ -n "${WANT_OPENSPEC:-}" ]; then
    if is_dry; then log_info "[dry] install OpenSpec CLI + openspec init"; else install_openspec; fi
  fi

  if [ -n "${WANT_GRAPHIFY:-}" ]; then
    if is_dry; then log_info "[dry] install graphify + build graph"; else install_graphify; fi
  fi

  if is_dry; then
    log_info "[dry] scaffold AGENTS.md + per-agent config + slash commands + guides${WANT_HOOKS:+ + hooks}"
  else
    scaffold_project
  fi

  print_summary
}

main
