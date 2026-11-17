# lib/install_openspec.sh - install the OpenSpec CLI and initialize it in the project.
#
# Facts from openspec.dev (2026-11): npm pkg @fission-ai/openspec (Node >= 22.12.0),
# brew formula 'openspec', standalone installer at https://openspec.dev/cli/install.sh.
# `openspec init` is documented idempotent ("Re-running init is safe") and creates
# openspec/{config.yaml,specs/,changes/archive/} + skills in .agents/skills/ with
# per-tool links. Tool ids: claude / codex / github-copilot.
# shellcheck shell=bash
[ -n "${_ADK_INSTALL_OPENSPEC_SOURCED:-}" ] && return 0
_ADK_INSTALL_OPENSPEC_SOURCED=1

ADK_OPENSPEC_DONE=""

_openspec_install_cli() {
  has_cmd openspec && return 0
  if [ "${ADK_PKG:-}" = brew ] && has_cmd brew; then
    log_info "Installing OpenSpec via Homebrew..."
    brew install openspec >/dev/null 2>&1 || true
  fi
  if ! has_cmd openspec && has_cmd npm; then
    log_info "Installing OpenSpec via npm (needs Node >= 22.12)..."
    npm install -g @fission-ai/openspec@latest >/dev/null 2>&1 || true
  fi
  if ! has_cmd openspec; then
    # Standalone installer (works without brew/npm; curl or wget).
    if has_cmd curl; then
      log_info "Installing OpenSpec via the standalone installer (curl)..."
      curl -fsSL https://openspec.dev/cli/install.sh | sh >/dev/null 2>&1 || true
    elif has_cmd wget; then
      log_info "Installing OpenSpec via the standalone installer (wget)..."
      wget -qO- https://openspec.dev/cli/install.sh | sh >/dev/null 2>&1 || true
    fi
    # The installer targets ~/.local/bin by default; make this run see it.
    case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) PATH="$HOME/.local/bin:$PATH"; export PATH ;; esac
  fi
  has_cmd openspec
}

install_openspec() {
  log_step "OpenSpec (spec layer)"
  if ! _openspec_install_cli; then
    log_warn "Could not install the OpenSpec CLI (needs Node >= 22.12, brew, or the standalone installer)."
    log_dim "Later: npm install -g @fission-ai/openspec@latest   then: openspec init"
    return 0
  fi
  log_success "OpenSpec CLI present ($(openspec version 2>/dev/null | head -n1 || echo 'version unknown'))."

  # Map enabled agents to OpenSpec tool ids.
  local tools=""
  [ -n "${EN_CLAUDE:-}" ]  && tools="claude"
  [ -n "${EN_CODEX:-}" ]   && tools="${tools:+$tools,}codex"
  [ -n "${EN_COPILOT:-}" ] && tools="${tools:+$tools,}github-copilot"
  [ -n "$tools" ] || return 0

  log_info "openspec init --tools $tools  (documented as safe to re-run)"
  if ( cd "$TARGET_DIR" && openspec init --tools "$tools" >/dev/null 2>&1 ); then
    ADK_OPENSPEC_DONE=1; export ADK_OPENSPEC_DONE
    log_success "OpenSpec initialized -> openspec/ + .agents/skills/ (restart agents to load the skills)."
  else
    log_warn "openspec init failed - run it yourself in the project: openspec init"
  fi
  tool_info openspec
  return 0
}
