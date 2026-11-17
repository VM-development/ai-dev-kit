# lib/install_ponytail.sh - headless best-effort install of the ponytail plugin.
#
# `claude` has no plugin-install CLI (only /plugin prompts in-session), but the plugin
# store is plain files: known_marketplaces.json + installed_plugins.json + a cache copy
# + enabledPlugins in settings.json. We replicate exactly what /plugin install writes,
# guarded: registry format checked (version 2), JSONs backed up once, additive edits
# only, verified afterwards with `claude plugin details`. If anything looks unexpected
# we skip and print the two manual /plugin prompts instead. Codex gets its real CLI.
# shellcheck shell=bash
[ -n "${_ADK_INSTALL_PONYTAIL_SOURCED:-}" ] && return 0
_ADK_INSTALL_PONYTAIL_SOURCED=1

PONYTAIL_REPO="${ADK_PONYTAIL_REPO:-https://github.com/DietrichGebert/ponytail}"

_ponytail_manual_note() {
  log_dim "Manual install (two separate prompts in Claude Code, then restart):"
  log_dim "  /plugin marketplace add DietrichGebert/ponytail"
  log_dim "  /plugin install ponytail@ponytail"
}

install_ponytail() {
  log_step "ponytail (minimal-code skill, plugin)"
  local pdir="${ADK_CLAUDE_PLUGINS_DIR:-$HOME/.claude/plugins}"
  local settings="${ADK_CLAUDE_SETTINGS:-$HOME/.claude/settings.json}"

  # --- Claude Code (headless replication of /plugin install) ---
  if [ -n "${EN_CLAUDE:-}" ]; then
    if [ -d "$pdir/cache/ponytail/ponytail" ]; then
      log_success "ponytail already installed for Claude Code."
    elif ! has_cmd git || ! has_cmd python3; then
      log_warn "ponytail headless install needs git + python3 - skipping."
      _ponytail_manual_note
    elif [ -f "$pdir/installed_plugins.json" ] && \
         ! python3 -c "import json,sys; sys.exit(0 if json.load(open(sys.argv[1])).get('version')==2 else 1)" "$pdir/installed_plugins.json" 2>/dev/null; then
      log_warn "Unrecognized plugin-registry format - not touching it."
      _ponytail_manual_note
    else
      log_info "Installing ponytail plugin headlessly (marketplace + cache + registry)..."
      local mdir="$pdir/marketplaces/ponytail" tmpfail=""
      mkdir -p "$pdir/marketplaces" "$pdir/cache"
      if [ ! -d "$mdir/.claude-plugin" ]; then
        rm -rf "$mdir"
        git clone --depth 1 "$PONYTAIL_REPO" "$mdir" >/dev/null 2>&1 || tmpfail=1
      fi
      local version sha
      if [ -z "$tmpfail" ] && [ -f "$mdir/.claude-plugin/plugin.json" ]; then
        version="$(python3 -c "import json,sys;print(json.load(open(sys.argv[1])).get('version',''))" "$mdir/.claude-plugin/plugin.json" 2>/dev/null)"
        sha="$(git -C "$mdir" rev-parse HEAD 2>/dev/null || true)"
      fi
      if [ -n "$tmpfail" ] || [ -z "${version:-}" ]; then
        log_warn "Could not fetch/parse the ponytail plugin - skipping."
        _ponytail_manual_note
      else
        local cdir="$pdir/cache/ponytail/ponytail/$version"
        mkdir -p "$cdir"
        # Cache copy has no .git (matches what /plugin install produces).
        ( cd "$mdir" && tar -cf - --exclude .git . ) | ( cd "$cdir" && tar -xf - )
        if ADK_PJSON_DIR="$pdir" ADK_PJSON_SETTINGS="$settings" ADK_PJSON_VERSION="$version" \
           ADK_PJSON_SHA="$sha" ADK_PJSON_CACHE="$cdir" ADK_PJSON_MDIR="$mdir" python3 - <<'PY'
import json, os, shutil
from datetime import datetime, timezone

pdir = os.environ["ADK_PJSON_DIR"]
now = datetime.now(timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")

def load(path, default):
    try:
        with open(path, encoding="utf-8") as f:
            d = json.load(f)
        return d if isinstance(d, dict) else default
    except (OSError, ValueError):
        return default

def save(path, data):
    if os.path.exists(path) and not os.path.exists(path + ".adk-bak"):
        try: shutil.copy2(path, path + ".adk-bak")
        except OSError: pass
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)
        f.write("\n")

km_path = os.path.join(pdir, "known_marketplaces.json")
km = load(km_path, {})
km.setdefault("ponytail", {
    "source": {"source": "github", "repo": "DietrichGebert/ponytail"},
    "installLocation": os.environ["ADK_PJSON_MDIR"],
    "lastUpdated": now,
})
save(km_path, km)

ip_path = os.path.join(pdir, "installed_plugins.json")
ip = load(ip_path, {"version": 2, "plugins": {}})
ip.setdefault("version", 2)
plugins = ip.setdefault("plugins", {})
entry = {
    "scope": "user",
    "installPath": os.environ["ADK_PJSON_CACHE"],
    "version": os.environ["ADK_PJSON_VERSION"],
    "installedAt": now,
    "lastUpdated": now,
}
if os.environ.get("ADK_PJSON_SHA"):
    entry["gitCommitSha"] = os.environ["ADK_PJSON_SHA"]
plugins.setdefault("ponytail@ponytail", [entry])
save(ip_path, ip)

s_path = os.environ["ADK_PJSON_SETTINGS"]
s = load(s_path, {})
s.setdefault("enabledPlugins", {})["ponytail@ponytail"] = True
save(s_path, s)
print("registered")
PY
        then
          # Verify with the real CLI when available (headless, read-only).
          if has_cmd claude && ! claude plugin details ponytail@ponytail >/dev/null 2>&1; then
            log_warn "Installed, but 'claude plugin details ponytail@ponytail' can't see it yet - restart Claude Code; if still missing, use the manual /plugin install."
          else
            log_success "ponytail $version installed for Claude Code (restart sessions to load it)."
          fi
        else
          log_warn "Registry update failed - ponytail not installed."
          _ponytail_manual_note
        fi
      fi
    fi
  fi

  # --- Codex (real headless CLI exists) ---
  if [ -n "${EN_CODEX:-}" ] && has_cmd codex && codex --version >/dev/null 2>&1; then
    codex plugin marketplace add DietrichGebert/ponytail >/dev/null 2>&1 \
      && codex plugin install ponytail@ponytail >/dev/null 2>&1 \
      && log_success "ponytail installed for Codex (restart codex)." \
      || log_dim "Codex ponytail install skipped (run: codex plugin marketplace add DietrichGebert/ponytail && codex plugin install ponytail@ponytail)"
  fi
  tool_info ponytail
  return 0
}
