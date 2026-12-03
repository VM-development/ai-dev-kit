#!/usr/bin/env bash
#
# ai-dev-kit update - bring the tools ai-dev-kit installs up to date and clean up
# anything a previous kit version left behind.
#
#   ~/.ai-dev-kit/update.sh [TARGET_DIR]
#
# Only touches what's actually installed (detected on PATH): the OpenSpec CLI, which
# moves to the version the kit pins (never "latest" - it has to match the project's CI
# check); graphify where enabled; and the Claude Code plugins (Superpowers, ponytail)
# through `claude plugin update`. Codex / Copilot CLI plugins update inside those agents.
#
# In a project the kit set up (it has a manifest), the files the kit wrote and you have
# not changed are brought up to date as well - guides, commands, the CI check, the
# workflow in CLAUDE.md - and what the kit has retired is removed. A file of yours, or one
# of the kit's that you edited, is kept. Nothing is installed here: setup.sh does that.
#
set -euo pipefail

ADK_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export ADK_ROOT

TARGET_DIR="$(pwd)"
DRY_RUN=""; ASSUME_YES=""

# shellcheck source=/dev/null
. "$ADK_ROOT/lib/install_openspec.sh"     # sets ADK_OPENSPEC_VERSION, the pinned default

usage() {
  cat <<EOF
ai-dev-kit update - bring installed tools up to date + legacy cleanup

Usage: ~/.ai-dev-kit/update.sh [TARGET_DIR] [options]

  TARGET_DIR             Project to refresh (default: current dir)

Options:
  --openspec-version=X   OpenSpec version to move to (default: the one this project's
                         CI check names, else ${ADK_OPENSPEC_VERSION}; or set ADK_OPENSPEC_VERSION)
  --dry-run              Print what would be upgraded; change nothing
  -y, --yes              Non-interactive
  -h, --help             Show this help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --openspec-version=*) ADK_OPENSPEC_VERSION="${1#*=}"; ADK_OPENSPEC_VERSION="${ADK_OPENSPEC_VERSION#v}"; ADK_OPENSPEC_EXPLICIT=1 ;;
    --dry-run)  DRY_RUN=1 ;;
    -y|--yes)   ASSUME_YES=1 ;;
    -h|--help)  usage; exit 0 ;;
    -*)         echo "Unknown option: $1" >&2; usage; exit 2 ;;
    *)          TARGET_DIR="$1" ;;
  esac
  shift
done
export DRY_RUN ASSUME_YES ADK_OPENSPEC_VERSION ADK_OPENSPEC_EXPLICIT

# shellcheck source=/dev/null
for f in log detect prompt idempotent commands; do . "$ADK_ROOT/lib/$f.sh"; done
case "$ADK_OPENSPEC_VERSION" in
  [0-9]*) case "$ADK_OPENSPEC_VERSION" in *[!0-9A-Za-z.+-]*) die "Invalid OpenSpec version '$ADK_OPENSPEC_VERSION' (expected something like 2.1.0)" ;; esac ;;
  *) die "Invalid OpenSpec version '$ADK_OPENSPEC_VERSION' (expected something like 2.1.0)" ;;
esac
detect_os; detect_arch; detect_pkg_mgr

# uv/standalone tool binaries live in ~/.local/bin by default; make sure this run sees them.
# ADK_USER_PATH keeps the PATH your own shell has: which `openspec` you run is judged on it.
ADK_USER_PATH="$PATH"; export ADK_USER_PATH
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) PATH="$HOME/.local/bin:$PATH"; export PATH ;; esac

# run <description> <cmd...> : log + execute, or just print under --dry-run.
run() {
  local desc="$1"; shift
  log_info "$desc"
  if is_dry; then log_dim "[dry] $*"; return 0; fi
  "$@"
}

[ -d "$TARGET_DIR" ] || die "Target directory not found: $TARGET_DIR"
TARGET_DIR="$(cd "$TARGET_DIR" && pwd)"

log_step "ai-dev-kit update -> $TARGET_DIR   (${ADK_OS}/${ADK_ARCH}, pkg=${ADK_PKG})"
is_dry && log_warn "DRY RUN - nothing will be upgraded, rebuilt, or removed."

# _cfg <KEY> : read a value from the project's .ai-dev-kit-config (empty if absent).
_cfg() {
  [ -f "$TARGET_DIR/.ai-dev-kit-config" ] || return 0
  sed -n "s/^$1=//p" "$TARGET_DIR/.ai-dev-kit-config" | head -n1
}

# 1. OpenSpec: move the CLI to the pinned version - the one this project's CI check
#    names, else the kit's default - instead of whatever is newest. Nothing is refreshed
#    in the project: the workflow uses the CLI only, and no /openspec-* skill is installed.
openspec_use_project_version
OPENSPEC_YOURS="$(PATH="$ADK_USER_PATH"; command -v openspec 2>/dev/null || true)"     # what your shell runs
if [ -z "$OPENSPEC_YOURS" ] && ! has_cmd openspec; then
  log_dim "OpenSpec not on PATH - skipping (setup.sh installs it)."
elif is_dry; then
  log_dim "[dry] make sure OpenSpec $ADK_OPENSPEC_VERSION is installed (your shell runs: ${OPENSPEC_YOURS:-none} $(_openspec_version "${OPENSPEC_YOURS:-openspec}"))"
else
  _openspec_install_cli || true
  # Report the copy your shell runs when it is the pinned one; else the one this run uses.
  # (An old copy in ~/.local/bin, which only this run has on PATH, says nothing about yours.)
  OPENSPEC_NOW="$(PATH="$ADK_USER_PATH"; command -v openspec 2>/dev/null || true)"
  if [ "$(_openspec_version "${OPENSPEC_NOW:-openspec}")" != "$ADK_OPENSPEC_VERSION" ]; then
    OPENSPEC_NOW="$(command -v openspec 2>/dev/null || true)"
  fi
  if [ "$(_openspec_version "${OPENSPEC_NOW:-openspec}")" = "$ADK_OPENSPEC_VERSION" ]; then
    log_success "OpenSpec $ADK_OPENSPEC_VERSION is installed ($OPENSPEC_NOW)."
  else
    log_warn "OpenSpec is still $(_openspec_version "${OPENSPEC_NOW:-openspec}") - install $ADK_OPENSPEC_VERSION: curl -fsSL https://openspec.dev/cli/install.sh | OPENSPEC_VERSION=$ADK_OPENSPEC_VERSION sh"
  fi
fi

# 2. graphify: only when this project enabled it (.ai-dev-kit-config GRAPHIFY=1, or an
#    existing graph from an older kit version - treat that as enabled, don't strand it).
GRAPHIFY_ON="$(_cfg GRAPHIFY)"
if [ -z "$GRAPHIFY_ON" ] && [ -f "$TARGET_DIR/graphify-out/graph.json" ]; then
  GRAPHIFY_ON=1
  if ! is_dry && [ -f "$TARGET_DIR/.ai-dev-kit-config" ]; then
    # Replace the line, don't append: _cfg reads the first GRAPHIFY= it finds.
    { grep -v '^GRAPHIFY=' "$TARGET_DIR/.ai-dev-kit-config" || true; echo 'GRAPHIFY=1'; } \
      > "$TARGET_DIR/.ai-dev-kit-config.tmp" \
      && put_file "$TARGET_DIR/.ai-dev-kit-config.tmp" "$TARGET_DIR/.ai-dev-kit-config"
  fi
fi
if [ -n "$GRAPHIFY_ON" ]; then
  if has_cmd uv && has_cmd graphify; then
    run "graphify -> latest" uv tool upgrade graphifyy || log_warn "graphify upgrade failed."
  elif has_cmd graphify; then
    log_warn "graphify is installed but 'uv' is not on PATH - can't upgrade it."
  fi
  if has_cmd graphify; then      # also builds the first graph of a project set up empty
    log_info "rebuild code graph (graphify update .)"
    if is_dry; then
      log_dim "[dry] (cd \"$TARGET_DIR\" && graphify update .)"
    else
      ( cd "$TARGET_DIR" && graphify update . ) || log_warn "graph rebuild failed - run 'graphify update .' manually."
    fi
  fi
fi

# 3. Agent plugins. Claude Code has a headless plugin CLI; Codex and the Copilot CLI
#    update theirs in-session.
log_step "Agent plugins"
if has_cmd claude; then
  # Whichever marketplace each was installed from (Superpowers has two).
  PLUGINS="$(claude plugin list 2>/dev/null | grep -oE '(superpowers|ponytail)@[A-Za-z0-9._-]+' | sort -u || true)"
  [ -n "$PLUGINS" ] || log_dim "Claude Code: neither Superpowers nor ponytail is installed - nothing to update."
  for p in $PLUGINS; do
    if is_dry; then
      log_dim "[dry] claude plugin marketplace update ${p#*@} && claude plugin update $p"
      continue
    fi
    claude plugin marketplace update "${p#*@}" </dev/null >/dev/null 2>&1 || true
    if claude plugin update "$p" </dev/null >/dev/null 2>&1; then
      log_success "Claude Code: $p is at the latest version (restart sessions to load an upgrade)."
    else
      log_warn "Claude Code: could not update $p - try: claude plugin update $p"
    fi
  done
else
  log_dim "Claude Code CLI not found - skipping its plugins."
fi
log_dim "Codex / Copilot CLI: update plugins inside the agent (/plugins)."

# 4. Legacy cleanup - things previous kit versions installed and this one no longer ships:
#    spec-kit docs/upgrades, the Grep + private-journal MCP entries, delivery-process commands.
log_step "Legacy cleanup (previous kit versions)"
LEGACY_FOUND=""

# 4a. Kit-added MCP servers (ledger-driven; keys only - user servers untouched).
if [ -f "$TARGET_DIR/.ai-dev-kit-mcp" ]; then
  LEGACY_FOUND=1; MCP_LEFT=""
  while IFS='|' read -r file root name; do
    [ -n "$file" ] && [ -n "$name" ] || continue
    case "$file" in /*|*..*) log_warn "skipping unsafe MCP path: '$file'"; MCP_LEFT=1; continue ;; esac
    if [ "$root" = toml ]; then
      if is_dry; then log_info "[dry] remove Codex MCP block 'mcp-$name'"
      else remove_block "$TARGET_DIR/$file" "mcp-$name" 2>/dev/null || true; log_success "removed Codex MCP '$name'"; fi
    elif [ ! -f "$TARGET_DIR/$file" ]; then
      :                                   # the file is gone, and the entry with it
    elif is_dry; then
      log_info "[dry] remove MCP '$name' from $file"
    elif has_cmd python3 && python3 "$ADK_ROOT/lib/mcp_upsert.py" "$TARGET_DIR/$file" "$root" remove "$name" >/dev/null 2>&1; then
      log_success "removed MCP '$name' from $file"
    else
      log_warn "couldn't remove MCP '$name' from $file (needs python3)"; MCP_LEFT=1
    fi
  done < "$TARGET_DIR/.ai-dev-kit-mcp"
  # The ledger is the only record of which entries are the kit's: keep it until all are gone.
  if is_dry; then :
  elif [ -z "$MCP_LEFT" ]; then rm -f "$TARGET_DIR/.ai-dev-kit-mcp"
  else log_warn "Kept .ai-dev-kit-mcp - re-run update after fixing the above."
  fi
fi

# _retire <rel> : remove a project file this kit no longer ships - while it is exactly
# what a kit wrote (kit_wrote in lib/idempotent.sh). One you edited, or a file of your
# own that happens to have a retired name, is not the kit's to delete.
RECORDED_SUMS="$(grep '^sum ' "$TARGET_DIR/.ai-dev-kit-config" 2>/dev/null || true)"
_retire() {
  local rel="$1"
  [ -f "$TARGET_DIR/$rel" ] || return 0
  LEGACY_FOUND=1
  if ! kit_wrote "$TARGET_DIR/$rel" "$rel" "$RECORDED_SUMS"; then
    log_dim "kept $rel - the kit no longer ships a file of that name, and this one is not as a kit wrote it (yours; delete it if you do not use it)"
  elif is_dry; then
    log_info "[dry] remove legacy $rel"
  elif [ -e "$TARGET_DIR/$rel.adk-bak" ]; then       # that kit had replaced a file of yours
    mv -f "$TARGET_DIR/$rel.adk-bak" "$TARGET_DIR/$rel"; log_success "restored $rel (your file, as it was before ai-dev-kit)"
  else
    rm -f "$TARGET_DIR/$rel"; log_success "removed legacy $rel"
  fi
}

# 4b. Delivery-process command files this kit no longer ships.
for c in $ADK_LEGACY_COMMANDS; do
  _retire ".claude/commands/$c.md"
  _retire ".github/prompts/$c.prompt.md"
  abs="${CODEX_HOME:-$HOME/.codex}/prompts/$c.md"
  if [ -f "$abs" ] && grep -qxF '<!-- ai-dev-kit:command -->' "$abs" 2>/dev/null; then
    LEGACY_FOUND=1
    if is_dry; then log_info "[dry] remove legacy codex prompt $c"
    else rm -f "$abs"; log_success "removed legacy codex prompt $c"; fi
  fi
done

# 4c. Legacy critic subagents + process docs the kit used to scaffold.
for rel in .claude/agents/critic-edge-cases.md .claude/agents/critic-rollback.md \
           .claude/agents/critic-minimalism.md docs/delivery-process.md; do
  _retire "$rel"
done

# 4d. /openspec-* skills an earlier setup installed for every project on this machine.
#     The workflow does not use them. They are yours to remove: other projects may.
if ls -d "$HOME/.agents/skills"/openspec-* >/dev/null 2>&1; then
  LEGACY_FOUND=1
  log_dim "OpenSpec's /openspec-* skills are installed machine-wide (~/.agents/skills/openspec-*,"
  log_dim "linked from ~/.claude/skills/). This workflow does not use them; delete those"
  log_dim "folders and links if no other project of yours does."
fi

# 4e. spec-kit: no longer part of the kit (OpenSpec replaced it). Not uninstalled -
#     it's a global tool you may use elsewhere; the kit just stops managing it.
if has_cmd specify; then
  LEGACY_FOUND=1
  log_dim "spec-kit detected - no longer managed by ai-dev-kit (OpenSpec replaced it)."
  log_dim "Remove it if unused: uv tool uninstall specify-cli"
fi

[ -z "$LEGACY_FOUND" ] && log_dim "Nothing legacy found - already clean."

# 5. Project files, where the kit set the project up: the same scaffolding step setup.sh
#    runs, for the agents the manifest shows, keeping every file that is yours.
MANIFEST="$TARGET_DIR/.ai-dev-kit-manifest"
if [ -f "$MANIFEST" ]; then
  EN_CLAUDE=""; EN_CODEX=""; EN_COPILOT=""
  SETUP_AGENTS="$(_cfg AGENTS)"
  if [ -n "$SETUP_AGENTS" ]; then                 # what setup recorded
    case ",$SETUP_AGENTS," in *,claude,*)  EN_CLAUDE=1 ;; esac
    case ",$SETUP_AGENTS," in *,codex,*)   EN_CODEX=1 ;; esac
    case ",$SETUP_AGENTS," in *,copilot,*) EN_COPILOT=1 ;; esac
  else                                            # an older kit recorded none: read them off its files
    if grep -qE '^(CLAUDE\.md$|\.claude/)' "$MANIFEST"; then EN_CLAUDE=1; fi
    if grep -qx '.codex/config.toml' "$MANIFEST" && [ -f "$TARGET_DIR/.codex/config.toml" ]; then EN_CODEX=1; fi
    if grep -qE '^\.github/(copilot-instructions\.md$|prompts/)' "$MANIFEST"; then EN_COPILOT=1; fi
  fi
  if is_dry; then
    log_step "Project files"
    log_dim "[dry] refresh the kit's own files for:${EN_CLAUDE:+ claude}${EN_CODEX:+ codex}${EN_COPILOT:+ copilot} (yours are kept)"
  else
    # Nothing is asked and no model is named here: models are setup.sh's to set.
    # A kit file you removed stays removed (ADK_KEEP_REMOVED): bringing it back is setup's job.
    ASSUME_YES=1; ON_CONFLICT=skip; CLAUDE_MODEL=""; CODEX_MODEL=""; CODEX_REASONING=""; ADK_KEEP_REMOVED=1
    export TARGET_DIR EN_CLAUDE EN_CODEX EN_COPILOT ASSUME_YES ON_CONFLICT CLAUDE_MODEL CODEX_MODEL CODEX_REASONING ADK_KEEP_REMOVED
    # shellcheck source=/dev/null
    . "$ADK_ROOT/lib/scaffold.sh"
    scaffold_project
  fi
fi

log_step "Update complete"
