#!/usr/bin/env bash
#
# ai-dev-kit update - upgrade the tools ai-dev-kit installs, refresh OpenSpec's
# project files, and clean up anything a previous kit version left behind.
#
#   ~/.ai-dev-kit/update.sh [TARGET_DIR]
#
# Only upgrades what's actually installed (detected on PATH). Agent plugins
# (Superpowers, ponytail) can't be driven from a shell - it prints the commands
# to run inside your agent instead. This does NOT touch the kit's own scaffolded
# files or re-run setup - use setup.sh for that.
#
set -euo pipefail

ADK_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export ADK_ROOT

TARGET_DIR="$(pwd)"
DRY_RUN=""; ASSUME_YES=""

usage() {
  cat <<'EOF'
ai-dev-kit update - upgrade installed tools + refresh OpenSpec + legacy cleanup

Usage: ~/.ai-dev-kit/update.sh [TARGET_DIR] [options]

  TARGET_DIR        Project to refresh (default: current dir)

Options:
  --dry-run         Print what would be upgraded; change nothing
  -y, --yes         Non-interactive
  -h, --help        Show this help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run)  DRY_RUN=1 ;;
    -y|--yes)   ASSUME_YES=1 ;;
    -h|--help)  usage; exit 0 ;;
    -*)         echo "Unknown option: $1" >&2; usage; exit 2 ;;
    *)          TARGET_DIR="$1" ;;
  esac
  shift
done
export DRY_RUN ASSUME_YES

# shellcheck source=/dev/null
for f in log detect prompt idempotent commands; do . "$ADK_ROOT/lib/$f.sh"; done
detect_os; detect_arch; detect_pkg_mgr

# uv/standalone tool binaries live in ~/.local/bin by default; make sure this run sees them.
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

# 1. OpenSpec: upgrade the CLI, then refresh this project's instruction files/skills.
if has_cmd openspec; then
  run "OpenSpec CLI -> latest" openspec install >/dev/null 2>&1 \
    || { has_cmd npm && run "OpenSpec CLI -> latest (npm)" npm install -g @fission-ai/openspec@latest >/dev/null 2>&1; } \
    || log_warn "OpenSpec CLI upgrade failed - try: npm install -g @fission-ai/openspec@latest"
  if [ -d "$TARGET_DIR/openspec" ]; then
    if is_dry; then log_dim "[dry] (cd \"$TARGET_DIR\" && openspec update)"
    else ( cd "$TARGET_DIR" && openspec update >/dev/null 2>&1 ) \
           && log_success "openspec update - project skills/instructions refreshed." \
           || log_warn "openspec update failed - run it in the project yourself."
    fi
  fi
else
  log_dim "OpenSpec not on PATH - skipping (install: npm install -g @fission-ai/openspec@latest)."
fi

# 2. graphify: only when this project enabled it (.ai-dev-kit-config GRAPHIFY=1, or an
#    existing graph from an older kit version - treat that as enabled, don't strand it).
GRAPHIFY_ON="$(_cfg GRAPHIFY)"
if [ -z "$GRAPHIFY_ON" ] && [ -f "$TARGET_DIR/graphify-out/graph.json" ]; then
  GRAPHIFY_ON=1
  if ! is_dry && [ -f "$TARGET_DIR/.ai-dev-kit-config" ]; then
    printf 'GRAPHIFY=1\n' >> "$TARGET_DIR/.ai-dev-kit-config"
  fi
fi
if [ -n "$GRAPHIFY_ON" ]; then
  if has_cmd uv && has_cmd graphify; then
    run "graphify -> latest" uv tool upgrade graphifyy || log_warn "graphify upgrade failed."
  elif has_cmd graphify; then
    log_warn "graphify is installed but 'uv' is not on PATH - can't upgrade it."
  fi
  if has_cmd graphify && [ -f "$TARGET_DIR/graphify-out/graph.json" ]; then
    log_info "rebuild code graph (graphify update .)"
    if is_dry; then
      log_dim "[dry] (cd \"$TARGET_DIR\" && graphify update .)"
    else
      ( cd "$TARGET_DIR" && graphify update . ) || log_warn "graph rebuild failed - run 'graphify update .' manually."
    fi
  fi
fi

# 3. Agent plugins - a shell can't drive /plugin; upgrade them inside each agent.
log_step "Agent plugins - upgrade inside each agent (a shell can't do this)"
log_info "In Claude Code: run /plugin, choose Manage, and update: superpowers, ponytail"

# 4. Legacy cleanup - things previous kit versions installed and this one no longer ships:
#    spec-kit docs/upgrades, the Grep + private-journal MCP entries, delivery-process commands.
log_step "Legacy cleanup (previous kit versions)"
LEGACY_FOUND=""

# 4a. Kit-added MCP servers (ledger-driven; keys only - user servers untouched).
if [ -f "$TARGET_DIR/.ai-dev-kit-mcp" ]; then
  LEGACY_FOUND=1
  while IFS='|' read -r file root name; do
    [ -n "$file" ] && [ -n "$name" ] || continue
    case "$file" in /*|*..*) log_warn "skipping unsafe MCP path: '$file'"; continue ;; esac
    if [ "$root" = toml ]; then
      if is_dry; then log_info "[dry] remove Codex MCP block 'mcp-$name'"
      else remove_block "$TARGET_DIR/$file" "mcp-$name" 2>/dev/null || true; log_success "removed Codex MCP '$name'"; fi
    elif [ -f "$TARGET_DIR/$file" ] && has_cmd python3; then
      if is_dry; then log_info "[dry] remove MCP '$name' from $file"
      else python3 "$ADK_ROOT/lib/mcp_upsert.py" "$TARGET_DIR/$file" "$root" remove "$name" >/dev/null 2>&1 \
             && log_success "removed MCP '$name' from $file" || log_warn "couldn't edit $file"
      fi
    fi
  done < "$TARGET_DIR/.ai-dev-kit-mcp"
  is_dry || rm -f "$TARGET_DIR/.ai-dev-kit-mcp"
fi

# 4b. Delivery-process command files this kit no longer ships.
for c in $ADK_LEGACY_COMMANDS; do
  for rel in ".claude/commands/$c.md" ".github/prompts/$c.prompt.md"; do
    if [ -f "$TARGET_DIR/$rel" ]; then
      LEGACY_FOUND=1
      if is_dry; then log_info "[dry] remove legacy command $rel"
      else rm -f "$TARGET_DIR/$rel"; log_success "removed legacy command $rel"; fi
    fi
  done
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
  if [ -f "$TARGET_DIR/$rel" ]; then
    LEGACY_FOUND=1
    if is_dry; then log_info "[dry] remove legacy $rel"
    else rm -f "$TARGET_DIR/$rel"; log_success "removed legacy $rel"; fi
  fi
done

# 4d. spec-kit: no longer part of the kit (OpenSpec replaced it). Not uninstalled -
#     it's a global tool you may use elsewhere; the kit just stops managing it.
if has_cmd specify; then
  LEGACY_FOUND=1
  log_dim "spec-kit detected - no longer managed by ai-dev-kit (OpenSpec replaced it)."
  log_dim "Remove it if unused: uv tool uninstall specify-cli"
fi

[ -z "$LEGACY_FOUND" ] && log_dim "Nothing legacy found - already clean."

log_step "Update complete"
