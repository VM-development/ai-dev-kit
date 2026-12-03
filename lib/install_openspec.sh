# lib/install_openspec.sh - install the OpenSpec CLI and initialize it in the project.
#
# Facts from the OpenSpec docs (v2.1, checked 2026-11 - re-check on a major upgrade):
#   - CLI: Homebrew formula 'openspec' (brings its own Node); the standalone installer
#     https://openspec.dev/cli/install.sh (one file in ~/.local/bin, no Node needed);
#     or the npm package @fission-ai/openspec, which needs Node >= 22.20.0.
#   - `openspec init --tools <ids>` never prompts and is safe to re-run. Tool ids:
#     claude / codex / github-copilot.
#   - Since 2.1 init installs the skills machine-wide by default. The kit wants them in
#     the repo (.agents/skills/ + links in .claude/skills/): committed for the team,
#     readable by the Copilot cloud agent, removable by uninstall.sh. That is what
#     OPENSPEC_SKILLS_SCOPE=project selects (older CLIs ignore it and already do this).
#   - `skillsScope: project` in openspec/config.yaml records that choice, so a later
#     `openspec update` run from a terminal does not stop to ask where the skills live.
# shellcheck shell=bash
[ -n "${_ADK_INSTALL_OPENSPEC_SOURCED:-}" ] && return 0
_ADK_INSTALL_OPENSPEC_SOURCED=1

ADK_OPENSPEC_DONE=""     # init succeeded in this run (-> scaffold the CI check)
ADK_OPENSPEC_OWNED=""    # ...and it created the skills (-> uninstall may remove them)

# True when `node` is new enough for the npm package (>= 22.20).
_openspec_node_ok() {
  local v maj min
  has_cmd node || return 1
  v="$(node --version 2>/dev/null)" || return 1
  v="${v#v}"; maj="${v%%.*}"; v="${v#*.}"; min="${v%%.*}"
  case "$maj$min" in ''|*[!0-9]*) return 1 ;; esac
  [ "$maj" -gt 22 ] || { [ "$maj" -eq 22 ] && [ "$min" -ge 20 ]; }
}

_openspec_install_cli() {
  has_cmd openspec && return 0
  if [ "${ADK_PKG:-}" = brew ] && has_cmd brew; then
    log_info "Installing OpenSpec via Homebrew..."
    brew install openspec >/dev/null 2>&1 || true
  fi
  if ! has_cmd openspec && { has_cmd curl || has_cmd wget; }; then
    log_info "Installing OpenSpec via its standalone installer (no Node needed)..."
    if has_cmd curl; then
      curl -fsSL https://openspec.dev/cli/install.sh | sh >/dev/null 2>&1 || true
    else
      wget -qO- https://openspec.dev/cli/install.sh | sh >/dev/null 2>&1 || true
    fi
    # The installer targets ~/.local/bin and never edits shell profiles.
    if [ -x "$HOME/.local/bin/openspec" ]; then
      case ":$PATH:" in
        *":$HOME/.local/bin:"*) ;;
        *) PATH="$HOME/.local/bin:$PATH"; export PATH
           log_warn "OpenSpec is in ~/.local/bin, which is not on your PATH - add it to your shell profile so your agents can run 'openspec'." ;;
      esac
    fi
  fi
  if ! has_cmd openspec && has_cmd npm && _openspec_node_ok; then
    log_info "Installing OpenSpec via npm..."
    npm install -g @fission-ai/openspec@latest >/dev/null 2>&1 || true
  fi
  has_cmd openspec
}

# Record that this project keeps its skills in the repo (only when it actually does).
_openspec_keep_project_scope() {
  local cfg="$TARGET_DIR/openspec/config.yaml"
  [ -f "$cfg" ] || return 0
  ls -d "$TARGET_DIR/.agents/skills"/openspec-* >/dev/null 2>&1 || return 0
  if grep -q '^skillsScope:' "$cfg"; then return 0; fi
  if [ -s "$cfg" ] && [ -n "$(tail -c1 "$cfg")" ]; then printf '\n' >> "$cfg"; fi
  printf 'skillsScope: project\n' >> "$cfg"
}

install_openspec() {
  log_step "OpenSpec (spec layer)"
  if ! _openspec_install_cli; then
    log_warn "Could not install the OpenSpec CLI (tried Homebrew, the standalone installer, and npm with Node >= 22.20)."
    log_dim "Later: curl -fsSL https://openspec.dev/cli/install.sh | sh   then re-run this setup."
    return 0
  fi
  log_success "OpenSpec CLI present ($(openspec --version 2>/dev/null | head -n1 || echo 'version unknown'))."

  # Map enabled agents to OpenSpec tool ids.
  local tools=""
  [ -n "${EN_CLAUDE:-}" ]  && tools="claude"
  [ -n "${EN_CODEX:-}" ]   && tools="${tools:+$tools,}codex"
  [ -n "${EN_COPILOT:-}" ] && tools="${tools:+$tools,}github-copilot"
  [ -n "$tools" ] || return 0

  # Skills already here are not ours: the project used OpenSpec before, or this is a
  # teammate's clone of committed ones. init only refreshes those.
  local had_skills=""
  if ls -d "$TARGET_DIR/.agents/skills"/openspec-* >/dev/null 2>&1; then had_skills=1; fi

  log_info "openspec init --tools $tools  (skills kept in this repo; needs git + access to GitHub)"
  if ( cd "$TARGET_DIR" && OPENSPEC_SKILLS_SCOPE=project openspec init --tools "$tools" </dev/null >/dev/null 2>&1 ); then
    ADK_OPENSPEC_DONE=1; export ADK_OPENSPEC_DONE
    if [ -z "$had_skills" ]; then ADK_OPENSPEC_OWNED=1; export ADK_OPENSPEC_OWNED; fi
    _openspec_keep_project_scope
    log_success "OpenSpec initialized -> openspec/ + .agents/skills/ (restart agents to load the skills)."
  else
    log_warn "openspec init failed - run it yourself in the project: OPENSPEC_SKILLS_SCOPE=project openspec init --tools $tools"
  fi
  tool_info openspec
  return 0
}
