# lib/configure_claude.sh - verify the Claude Code CLI, optionally set up Superpowers.
# Assumes the user already has the Claude Code CLI installed.
# shellcheck shell=bash
[ -n "${_ADK_CONFIGURE_CLAUDE_SOURCED:-}" ] && return 0
_ADK_CONFIGURE_CLAUDE_SOURCED=1

configure_claude() {
  log_step "Claude Code (Claude models)"

  if has_cmd claude; then
    local ver; ver="$(claude --version 2>/dev/null | head -n1 || true)"
    log_success "Claude Code CLI detected (${ver})."
  else
    log_warn "Claude Code CLI not found on PATH."
    log_dim  "Install it first, then re-run: https://docs.claude.com/claude-code"
  fi

  local have_superpowers=""
  if [ -n "${WANT_SUPERPOWERS:-}" ]; then
    if has_cmd claude; then
      # Either marketplace counts (official or obra's) - a second copy would double every skill.
      # (Captured first: `list | grep -q` can fail under pipefail when grep exits early.)
      local installed; installed="$(claude plugin list 2>/dev/null || true)"
      if [[ "$installed" == *superpowers@* ]]; then
        log_success "Superpowers already installed for Claude Code."
        have_superpowers=1
      else
        log_info "Installing Superpowers plugin for Claude Code..."
        claude plugin marketplace add "$SUPERPOWERS_MARKETPLACE" </dev/null >/dev/null 2>&1 || true
        if claude plugin install superpowers@superpowers-marketplace </dev/null >/dev/null 2>&1; then
          log_success "Superpowers installed. Run '/reload-plugins' (or restart) to activate."
          have_superpowers=1
        else
          log_warn "Auto-install failed. In a Claude Code session run:"
          log_dim   "/plugin install superpowers@claude-plugins-official"
        fi
      fi
      tool_info superpowers
    else
      log_warn "Skipping Superpowers - Claude Code CLI not available."
    fi
  fi
  # Whatever the reason it is absent, say what that costs.
  if [ -z "$have_superpowers" ]; then
    log_warn "Without Superpowers the medium and large lanes cannot run as CLAUDE.md describes them: their steps are its skills."
  fi
}
