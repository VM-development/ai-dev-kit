# lib/install_openspec.sh - install the OpenSpec CLI at the pinned version and create
# the project's openspec/ folder.
#
# Facts checked against OpenSpec 2.1.0 and its installer (2026-12) - re-check when the
# pin moves:
#   - One version everywhere. ADK_OPENSPEC_VERSION is what this machine gets and what the
#     project's CI check installs (templates/github/openspec-validate.yml.tmpl), so a spec
#     cannot pass locally and fail in CI. A project keeps the version its CI check
#     already names; --openspec-version=X or the variable sets another.
#   - The standalone installer (https://openspec.dev/cli/install.sh) takes
#     OPENSPEC_VERSION, verifies a checksum and puts one file in ~/.local/bin: no Node.
#     The npm package @fission-ai/openspec@X is the fallback; 2.1.0 needs Node >= 22.20.
#     Homebrew is not used: its formula cannot be pinned.
#   - `openspec init --tools none` creates openspec/ (config.yaml, specs/,
#     changes/archive/) and installs no skill. The workflow uses the CLI only - Superpowers
#     writes the design and the plan - so the /openspec-* skills are not wanted (2.1 would
#     install them for every project on the machine).
#   - With --tools, init never prompts; it is safe to re-run and keeps what is there.
# shellcheck shell=bash
[ -n "${_ADK_INSTALL_OPENSPEC_SOURCED:-}" ] && return 0
_ADK_INSTALL_OPENSPEC_SOURCED=1

ADK_OPENSPEC_EXPLICIT="${ADK_OPENSPEC_VERSION:+1}"   # you named a version (variable or flag)
: "${ADK_OPENSPEC_VERSION:=2.1.0}"                    # the one place the default is set
export ADK_OPENSPEC_VERSION ADK_OPENSPEC_EXPLICIT

ADK_OPENSPEC_DONE=""     # init succeeded in this run (-> scaffold the CI check)
ADK_OPENSPEC_FRESH=""    # ...and it created openspec/config.yaml (-> the kit writes its own)

# A project that already has the CI check keeps the version it names there, unless you
# named one yourself: neither the kit's default nor a teammate's run may move it.
openspec_use_project_version() {
  [ -z "${ADK_OPENSPEC_EXPLICIT:-}" ] || return 0
  local pin
  pin="$(sed -n 's/.*@fission-ai\/openspec@\([0-9][0-9A-Za-z.+-]*\).*/\1/p' \
           "$TARGET_DIR/.github/workflows/openspec-validate.yml" 2>/dev/null | head -n1 || true)"
  if [ -n "$pin" ] && [ "$pin" != "$ADK_OPENSPEC_VERSION" ]; then
    log_dim "OpenSpec $pin is what this project's CI check pins - using it (the kit's default is $ADK_OPENSPEC_VERSION)."
    ADK_OPENSPEC_VERSION="$pin"; export ADK_OPENSPEC_VERSION
  fi
  return 0
}

# True when `node` is new enough for the npm package (>= 22.20).
_openspec_node_ok() {
  local v maj min
  has_cmd node || return 1
  v="$(node --version 2>/dev/null)" || return 1
  v="${v#v}"; maj="${v%%.*}"; v="${v#*.}"; min="${v%%.*}"
  case "$maj$min" in ''|*[!0-9]*) return 1 ;; esac
  [ "$maj" -gt 22 ] || { [ "$maj" -eq 22 ] && [ "$min" -ge 20 ]; }
}

# _openspec_version [binary] : the version that copy reports ("" when it is not there).
_openspec_version() {
  local bin="${1:-openspec}"
  has_cmd "$bin" || return 0
  "$bin" --version 2>/dev/null | head -n1 | tr -d '[:space:]' || true
}

# Make sure the pinned version is installed, and that this run uses it. Returns 1 only
# when no copy at all can run.
#   The copy your shell runs is judged on your own PATH (ADK_USER_PATH, when a caller has
#   extended PATH for itself). A copy from another installer is left where it is; the
#   standalone file in ~/.local/bin - and, on the npm route, the global npm copy - is
#   replaced by the pinned version.
_openspec_install_cli() {
  local want="$ADK_OPENSPEC_VERSION" standalone="$HOME/.local/bin/openspec" first have
  first="$(PATH="${ADK_USER_PATH:-$PATH}"; command -v openspec 2>/dev/null || true)"
  if [ -n "$first" ] && [ "$(_openspec_version "$first")" = "$want" ]; then return 0; fi

  if [ "$(_openspec_version "$standalone")" != "$want" ] && { has_cmd curl || has_cmd wget; }; then
    log_info "Installing OpenSpec $want (standalone binary, no Node needed)..."
    if has_cmd curl; then
      curl -fsSL https://openspec.dev/cli/install.sh | OPENSPEC_VERSION="$want" sh >/dev/null 2>&1 || true
    else
      wget -qO- https://openspec.dev/cli/install.sh | OPENSPEC_VERSION="$want" sh >/dev/null 2>&1 || true
    fi
  fi
  if [ "$(_openspec_version "$standalone")" = "$want" ]; then
    # The installer never edits shell profiles; say so if your shell would run another copy.
    if [ -z "$first" ]; then
      log_warn "OpenSpec $want is in ~/.local/bin, which is not on your PATH - add it to your shell profile so your agents can run 'openspec'."
    elif [ "$first" != "$standalone" ]; then
      log_warn "OpenSpec $want is in ~/.local/bin, but $first ($(_openspec_version "$first")) comes first on your PATH. Put ~/.local/bin first, or remove that copy, so local checks match CI."
    fi
    PATH="$HOME/.local/bin:$PATH"; export PATH      # this run uses the pinned copy
    return 0
  fi

  if has_cmd npm && _openspec_node_ok; then
    log_info "Installing OpenSpec $want via npm..."
    npm install -g "@fission-ai/openspec@$want" >/dev/null 2>&1 || true
  fi
  have="$(_openspec_version)"
  [ "$have" = "$want" ] && return 0
  [ -n "$have" ] || return 1
  log_warn "Could not install OpenSpec $want; using $have ($(command -v openspec)). The CI check runs $want."
  return 0
}

install_openspec() {
  openspec_use_project_version
  log_step "OpenSpec $ADK_OPENSPEC_VERSION (the main spec + a record of each large change)"
  if ! _openspec_install_cli; then
    log_warn "Could not install the OpenSpec CLI (tried the standalone installer, then npm with Node >= 22.20)."
    log_dim "Later: curl -fsSL https://openspec.dev/cli/install.sh | OPENSPEC_VERSION=$ADK_OPENSPEC_VERSION sh   then re-run this setup."
    return 0
  fi
  log_success "OpenSpec CLI present ($(_openspec_version))."

  local fresh=""
  [ -f "$TARGET_DIR/openspec/config.yaml" ] || fresh=1
  log_info "openspec init --tools none  (the openspec/ folder only; no /openspec-* skill is installed)"
  if ( cd "$TARGET_DIR" && openspec init --tools none </dev/null >/dev/null 2>&1 ); then
    ADK_OPENSPEC_DONE=1; ADK_OPENSPEC_FRESH="$fresh"; export ADK_OPENSPEC_DONE ADK_OPENSPEC_FRESH
    log_success "OpenSpec ready -> openspec/ (specs/ is the main spec, changes/ the large changes)."
  else
    log_warn "openspec init failed - run it yourself in the project: openspec init --tools none"
  fi
  tool_info openspec
  return 0
}
