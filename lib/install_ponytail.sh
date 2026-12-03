# lib/install_ponytail.sh - install the ponytail plugin for every enabled agent, no prompts.
# The workflow uses it as a review (/ponytail-review); its always-on mode is switched off
# per project in .claude/settings.json (lib/settings_merge.py).
#
# Claude Code: `claude plugin marketplace add` + `claude plugin install` - the supported,
# headless path. If that install fails (offline, or plugins are restricted on this
# machine) we stop and print the manual steps; we do not work around a refusal.
# Only where there is no plugin CLI at all - `claude` not on PATH, or a CLI from before
# `plugin install` existed - do we write what /plugin install writes: the plugin store is
# plain files (known_marketplaces.json, installed_plugins.json, a cache copy,
# enabledPlugins in settings.json). That path is guarded: registry format checked
# (version 2), every file parsed before any is written, JSONs backed up once, additive
# edits only, verified with `claude plugin details` when the CLI is there.
# Codex and the Copilot CLI have their own plugin CLIs.
# shellcheck shell=bash
[ -n "${_ADK_INSTALL_PONYTAIL_SOURCED:-}" ] && return 0
_ADK_INSTALL_PONYTAIL_SOURCED=1

PONYTAIL_REPO="${ADK_PONYTAIL_REPO:-https://github.com/DietrichGebert/ponytail}"
PONYTAIL_SRC="${PONYTAIL_REPO#https://github.com/}"   # owner/repo shorthand the plugin CLIs take
# Before this version ponytail kept its on/off mode in one file for the whole machine, so
# a subagent could run with the mode another project left on, whatever this project's
# settings.json says. From it on, the mode is kept per project (ponytail release notes).
PONYTAIL_PER_PROJECT_MODE="4.10.3"

# The installed version, from Claude Code's plugin registry ("" when it cannot be read).
_ponytail_version() {
  has_cmd python3 || return 0
  python3 -c 'import json, sys
print(json.load(open(sys.argv[1]))["plugins"]["ponytail@ponytail"][0].get("version", ""))' \
    "$1/installed_plugins.json" 2>/dev/null || true
}

# _version_lt <a> <b> : true when dotted version a is older than b.
_version_lt() {
  [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -t. -k1,1n -k2,2n -k3,3n | head -n1)" = "$1" ]
}

_ponytail_manual_note() {
  log_dim "Install it yourself, then restart Claude Code:"
  log_dim "  claude plugin marketplace add $PONYTAIL_SRC && claude plugin install ponytail@ponytail"
  log_dim "  (inside a session, as two separate prompts: /plugin marketplace add $PONYTAIL_SRC"
  log_dim "   then /plugin install ponytail@ponytail)"
}

# Is ponytail in Claude Code's plugin registry? The cache folder alone proves nothing:
# an interrupted install or an uninstall can leave one behind.
_ponytail_registered() {
  grep -q '"ponytail@ponytail"' "$1/installed_plugins.json" 2>/dev/null
}

# Claude Code's own plugin CLI.
#   0  installed
#   1  the CLI can install plugins, but this install failed
#   2  no usable plugin CLI (not on PATH, or too old to have `plugin install`)
_ponytail_claude_cli() {
  has_cmd claude || return 2
  claude plugin install --help </dev/null >/dev/null 2>&1 || return 2
  claude plugin marketplace add "$PONYTAIL_SRC" </dev/null >/dev/null 2>&1 || true
  claude plugin install ponytail@ponytail </dev/null >/dev/null 2>&1 || return 1
  return 0
}

# File-level install: <plugins dir> <settings.json>. Never returns non-zero.
_ponytail_file_install() {
  local pdir="$1" settings="$2" mdir="$1/marketplaces/ponytail" version="" sha="" cdir
  if ! has_cmd git || ! has_cmd python3; then
    log_warn "ponytail file-level install needs git + python3 - skipping."
    _ponytail_manual_note
    return 0
  fi
  if [ -f "$pdir/installed_plugins.json" ] && \
     ! python3 -c "import json,sys; sys.exit(0 if json.load(open(sys.argv[1])).get('version')==2 else 1)" "$pdir/installed_plugins.json" 2>/dev/null; then
    log_warn "Unrecognized plugin-registry format - not touching it."
    _ponytail_manual_note
    return 0
  fi
  log_info "No plugin CLI here - installing ponytail at file level (marketplace + cache + registry)..."
  mkdir -p "$pdir/marketplaces" "$pdir/cache"
  if [ ! -d "$mdir/.claude-plugin" ]; then
    rm -rf "$mdir"
    git clone --depth 1 "$PONYTAIL_REPO" "$mdir" >/dev/null 2>&1 || true
  fi
  if [ -f "$mdir/.claude-plugin/plugin.json" ]; then
    version="$(python3 -c "import json,sys;print(json.load(open(sys.argv[1])).get('version',''))" "$mdir/.claude-plugin/plugin.json" 2>/dev/null || true)"
    sha="$(git -C "$mdir" rev-parse HEAD 2>/dev/null || true)"
  fi
  # The version comes from a fetched file and becomes a directory name below.
  case "$version" in .*|*/*|*..*|*[!0-9A-Za-z._+-]*) version="" ;; esac
  if [ -z "$version" ]; then
    log_warn "Could not fetch/parse the ponytail plugin - skipping."
    _ponytail_manual_note
    return 0
  fi
  cdir="$pdir/cache/ponytail/ponytail/$version"
  mkdir -p "$cdir"
  # Cache copy has no .git (matches what /plugin install produces).
  if ! ( cd "$mdir" && tar -cf - --exclude .git . ) | ( cd "$cdir" && tar -xf - ); then
    rm -rf "$cdir"
    log_warn "Could not copy the ponytail plugin into the cache - skipping."
    _ponytail_manual_note
    return 0
  fi
  if ADK_PJSON_DIR="$pdir" ADK_PJSON_SETTINGS="$settings" ADK_PJSON_VERSION="$version" \
     ADK_PJSON_SHA="$sha" ADK_PJSON_CACHE="$cdir" ADK_PJSON_MDIR="$mdir" python3 - <<'PY'
import json, os, shutil, sys
from datetime import datetime, timezone

pdir = os.environ["ADK_PJSON_DIR"]
now = datetime.now(timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")

def load(path, default):
    """A missing file starts from the default; one that exists must be a JSON object."""
    if not os.path.exists(path):
        return default
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    if not isinstance(data, dict):
        raise ValueError("not a JSON object: " + path)
    return data

def save(path, data):
    if os.path.exists(path) and not os.path.exists(path + ".adk-bak"):
        try: shutil.copy2(path, path + ".adk-bak")
        except OSError: pass
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)
        f.write("\n")

km_path = os.path.join(pdir, "known_marketplaces.json")
ip_path = os.path.join(pdir, "installed_plugins.json")
s_path = os.environ["ADK_PJSON_SETTINGS"]
try:
    # Read all three before writing any: a file we can't parse is yours, not ours to replace.
    km = load(km_path, {})
    ip = load(ip_path, {"version": 2, "plugins": {}})
    s = load(s_path, {})
except (OSError, ValueError) as e:
    sys.exit("ponytail: left your plugin files untouched (%s)" % e)

km.setdefault("ponytail", {
    "source": {"source": "github", "repo": "DietrichGebert/ponytail"},
    "installLocation": os.environ["ADK_PJSON_MDIR"],
    "lastUpdated": now,
})
ip.setdefault("version", 2)
entry = {
    "scope": "user",
    "installPath": os.environ["ADK_PJSON_CACHE"],
    "version": os.environ["ADK_PJSON_VERSION"],
    "installedAt": now,
    "lastUpdated": now,
}
if os.environ.get("ADK_PJSON_SHA"):
    entry["gitCommitSha"] = os.environ["ADK_PJSON_SHA"]
ip.setdefault("plugins", {}).setdefault("ponytail@ponytail", [entry])
s.setdefault("enabledPlugins", {})["ponytail@ponytail"] = True

save(km_path, km)
save(ip_path, ip)
save(s_path, s)
PY
  then
    # Verify with the real CLI when available (read-only).
    if has_cmd claude && ! claude plugin details ponytail@ponytail >/dev/null 2>&1; then
      log_warn "Installed, but 'claude plugin details ponytail@ponytail' can't see it yet - restart Claude Code; if still missing, use the manual /plugin install."
    else
      log_success "ponytail $version installed for Claude Code (restart sessions to load it)."
    fi
  else
    rm -rf "$cdir"      # not registered: don't leave a cache copy that looks like an install
    log_warn "ponytail was not installed - the plugin registry could not be updated."
    _ponytail_manual_note
  fi
  return 0
}

install_ponytail() {
  log_step "ponytail (over-engineering review, plugin)"
  local cdir_root="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
  local pdir="${ADK_CLAUDE_PLUGINS_DIR:-$cdir_root/plugins}"
  local settings="${ADK_CLAUDE_SETTINGS:-$cdir_root/settings.json}"
  local rc=0 ver

  # --- Claude Code ---
  if [ -n "${EN_CLAUDE:-}" ]; then
    if _ponytail_registered "$pdir"; then
      # An installed copy is brought up to date: the review skills improve, and so did
      # where the mode is kept (see PONYTAIL_PER_PROJECT_MODE).
      if has_cmd claude; then
        claude plugin marketplace update ponytail </dev/null >/dev/null 2>&1 || true
        claude plugin update ponytail@ponytail </dev/null >/dev/null 2>&1 || true
      fi
      ver="$(_ponytail_version "$pdir")"
      log_success "ponytail is installed for Claude Code${ver:+ ($ver)}."
      if [ -n "$ver" ] && _version_lt "$ver" "$PONYTAIL_PER_PROJECT_MODE"; then
        log_warn "ponytail $ver keeps its mode in one file for the whole machine: a subagent here can still run with ponytail on if another project left it on. From $PONYTAIL_PER_PROJECT_MODE the mode is kept per project - update: claude plugin update ponytail@ponytail"
      fi
    else
      _ponytail_claude_cli || rc=$?
      case "$rc" in
        0) log_success "ponytail installed for Claude Code (restart sessions to load it)." ;;
        1) log_warn "'claude plugin install ponytail@ponytail' failed (offline, or plugins are restricted here) - not working around it."
           _ponytail_manual_note ;;
        *) _ponytail_file_install "$pdir" "$settings" ;;
      esac
    fi
  fi

  # --- Codex: its plugin CLI installs; trusting the plugin's hooks is done in-session ---
  if [ -n "${EN_CODEX:-}" ] && has_cmd codex && codex --version >/dev/null 2>&1; then
    codex plugin marketplace add "$PONYTAIL_SRC" >/dev/null 2>&1 || true   # non-zero when already added
    if codex plugin add ponytail@ponytail >/dev/null 2>&1; then
      log_success "ponytail installed for Codex - run 'codex', open /hooks, trust its two hooks, start a new thread."
    else
      log_dim "Codex: codex plugin marketplace add $PONYTAIL_SRC && codex plugin add ponytail@ponytail  (then /hooks)"
    fi
  fi

  # --- Copilot CLI (the IDE and cloud agent can't run plugins: AGENTS.md carries the rules) ---
  if [ -n "${EN_COPILOT:-}" ] && has_cmd copilot; then
    copilot plugin marketplace add "$PONYTAIL_SRC" >/dev/null 2>&1 || true
    if copilot plugin install ponytail@ponytail >/dev/null 2>&1; then
      log_success "ponytail installed for the Copilot CLI."
    else
      log_dim "Copilot CLI: copilot plugin marketplace add $PONYTAIL_SRC && copilot plugin install ponytail@ponytail"
    fi
  fi
  tool_info ponytail
  return 0
}
