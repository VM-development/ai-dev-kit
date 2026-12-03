#!/usr/bin/env bash
#
# ai-dev-kit uninstaller — reverse what setup.sh added to a project.
#
#   - Restores any file the kit backed up to *.adk-bak (returns your original).
#   - Removes files the kit created (precisely, from .ai-dev-kit-manifest), except the
#     ones you changed afterwards (a filled-in AGENTS.md, an edited guide): those stay.
#   - Strips legacy kit MCP entries (keeping your own), guardrail-hook entries and the
#     keys the kit merged into .claude/settings.json (your own keys stay).
#   - Removes the kit's managed .gitignore block (leaves your other entries).
#   - Removes only the kit-created global Codex prompts (marker-checked). They are
#     user-global, so other projects set up with the kit lose them too (re-run setup there).
#   - Leaves graphify-out/ alone unless --with-graphify is given (or it is tracked in git).
#   - Removes the /openspec-* skills an older kit version put into the project;
#     openspec/ (YOUR specs) is never touched.
#   - Optionally uninstalls Superpowers and graphify (global tools; off by default).
#
# Usage: ./uninstall.sh [TARGET_DIR] [options]
#
set -euo pipefail

ADK_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export ADK_ROOT

TARGET_DIR="$(pwd)"
ASSUME_YES=""; QUIET=""; DRY_RUN=""
WITH_SUPERPOWERS=""; WITH_GRAPHIFY=""
SUPERPOWERS_MARKETPLACE="obra/superpowers-marketplace"
SUPERPOWERS_PLUGIN="superpowers@superpowers-marketplace"   # installed-plugin id (matches setup)

usage() {
  cat <<'EOF'
ai-dev-kit uninstall — undo what setup.sh added to a project.

Usage: ./uninstall.sh [TARGET_DIR] [options]

  TARGET_DIR            Project to clean up (default: current directory)

Options:
  --with-superpowers    Also uninstall the Superpowers plugin (global, per tool)
  --with-graphify       Also uninstall the graphify CLI + skill (global) and delete
                        this project's graphify-out/ (kept if it is tracked in git)
  -y, --yes             Don't ask for confirmation
  --dry-run             Print what would happen; change nothing
  --quiet               Reduce log output
  -h, --help            Show this help

By default only this project's generated files (+ the kit's global Codex prompts)
are removed. graphify/Superpowers are global tools and are left alone unless asked.
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --with-superpowers) WITH_SUPERPOWERS=1 ;;
    --with-graphify)    WITH_GRAPHIFY=1 ;;
    -y|--yes)           ASSUME_YES=1 ;;
    --dry-run)          DRY_RUN=1 ;;
    --quiet)            QUIET=1 ;;
    -h|--help)          usage; exit 0 ;;
    -*)                 echo "Unknown option: $1" >&2; usage; exit 2 ;;
    *)                  TARGET_DIR="$1" ;;
  esac
  shift
done

for f in log detect prompt idempotent commands; do
  # shellcheck source=/dev/null
  . "$ADK_ROOT/lib/$f.sh"
done
export ASSUME_YES QUIET DRY_RUN

# restore-or-remove a project-relative file from the manifest. The kit's copy goes only
# while it is still exactly what a kit wrote (kit_wrote in lib/idempotent.sh): then a
# backup of yours comes back in its place, or the file is removed. A copy you changed
# after the kit wrote it is yours and stays - beside its backup, if there is one - and
# so does a file nobody can tell about (an older kit's AGENTS.md).
remove_managed() {
  local rel="$1" abs bak wrote=0
  case "$rel" in ""|/*|*..*) log_warn "skipping unsafe manifest path: '$rel'"; return 0 ;; esac
  if [ "$rel" = "CLAUDE.md" ]; then remove_claude_md; return 0; fi
  if [ "$rel" = ".claude/settings.json" ] && has_cmd python3; then return 0; fi   # remove_claude_settings did it
  abs="$TARGET_DIR/$rel"; bak="$TARGET_DIR/$rel.adk-bak"
  if [ -e "$abs" ]; then kit_wrote "$abs" "$rel" "$RECORDED_SUMS" || wrote=$?; fi
  if [ -e "$bak" ]; then
    if [ "$wrote" -eq 1 ]; then
      log_warn "kept $rel as it is (changed after ai-dev-kit replaced your file); your original is still in $rel.adk-bak"
    elif [ "$wrote" -ne 0 ]; then
      log_warn "kept $rel as it is (ai-dev-kit cannot tell whether you changed it since it replaced your file); your original is still in $rel.adk-bak"
    elif is_dry; then
      log_info "[dry] restore $rel (from .adk-bak)"
    else
      mv -f "$bak" "$abs"; log_success "restored $rel"
    fi
    return 0
  fi
  [ -e "$abs" ] || return 0
  case "$wrote" in
    0) if is_dry; then log_info "[dry] remove $rel"; return 0; fi
       rm -f "$abs"; log_success "removed $rel" ;;
    1) log_info "kept $rel (you changed it after ai-dev-kit wrote it)" ;;
    *) log_info "kept $rel (ai-dev-kit cannot tell whether you changed it; delete it if you did not)" ;;
  esac
}

# Only restore a file from its backup; never DELETE one we can't confirm we created.
# Used in no-manifest mode for files a user might have authored themselves.
_restore_only() {
  local rel="$1" abs="$TARGET_DIR/$1" bak="$TARGET_DIR/$1.adk-bak"
  if [ -e "$bak" ]; then
    remove_managed "$rel"
  elif [ -e "$abs" ]; then
    log_warn "Left $rel (no manifest, no backup — can't confirm ai-dev-kit created it)."
  fi
}

# CLAUDE.md is a merge target (we prepend @AGENTS.md + two managed blocks: the workflow and
# the notes). Reverse it surgically - strip our blocks + the prepended import - so
# post-install user edits survive, instead of mv-restoring a stale backup snapshotted at
# first install.
remove_claude_md() {
  local f="$TARGET_DIR/CLAUDE.md" tmp
  local bak="$f.adk-bak"
  # You removed the merged file: your original comes back (as it does for settings.json).
  [ -f "$f" ] || { if [ -e "$bak" ] && ! is_dry; then mv -f "$bak" "$f"; log_success "restored CLAUDE.md"; fi; return 0; }
  if is_dry; then log_info "[dry] strip ai-dev-kit from CLAUDE.md (preserve your edits)"; return 0; fi
  remove_block "$f" "claude-workflow" "<!--" "-->"
  remove_block "$f" "claude-notes" "<!--" "-->"
  # Strip a leading @AGENTS.md import only if WE prepended it. If a genuine backup
  # exists whose own first line is @AGENTS.md, the import was the user's — leave it.
  local user_import=""
  if [ -f "$bak" ] && head -n1 "$bak" 2>/dev/null | grep -qxF '@AGENTS.md'; then user_import=1; fi
  if [ -z "$user_import" ] && head -n1 "$f" | grep -qxF '@AGENTS.md'; then
    tmp="$(mktemp)"
    awk 'NR==1 && $0=="@AGENTS.md"{drop=1; next} drop==1 && $0==""{drop=0; next} {drop=0; print}' "$f" > "$tmp" && put_file "$tmp" "$f"
  fi
  if grep -q '[^[:space:]]' "$f" 2>/dev/null; then
    log_success "stripped ai-dev-kit from CLAUDE.md (your content kept)"
  else
    rm -f "$f"; log_success "removed CLAUDE.md"
  fi
  rm -f "$bak" 2>/dev/null || true
}

remove_project_files() {
  local manifest="$TARGET_DIR/.ai-dev-kit-manifest" rel c
  if [ -f "$manifest" ]; then
    log_info "Using manifest: $manifest"
    while IFS= read -r rel; do
      [ -n "$rel" ] && remove_managed "$rel"
    done < "$manifest"
    is_dry || { rm -f "$manifest"; log_success "removed .ai-dev-kit-manifest"; }
  else
    log_warn "No .ai-dev-kit-manifest — conservative cleanup."
    log_dim "Removing only kit-named command/prompt files; other files restored only if backed up."
    # No manifest = can't prove ownership. Only restore from backups; never blind-delete
    # a file the user may have authored (even kit-named command files can collide).
    local c
    for c in $ADK_COMMANDS $ADK_LEGACY_COMMANDS; do
      _restore_only ".claude/commands/$c.md"
      _restore_only ".github/prompts/$c.prompt.md"
    done
    remove_claude_md
    for rel in AGENTS.md .claude/settings.json .codex/config.toml \
               .github/copilot-instructions.md .github/workflows/copilot-setup-steps.yml; do
      _restore_only "$rel"
    done
  fi
}

# The graph may be one you built or chose to share, so it goes only when you ask for
# graphify itself to go - and never when it is tracked in git.
remove_graphify_out() {
  local d="$TARGET_DIR/graphify-out"
  [ -d "$d" ] || return 0
  if [ -z "$WITH_GRAPHIFY" ]; then
    log_dim "Left graphify-out/ (delete it yourself, or pass --with-graphify)."
    return 0
  fi
  if git -C "$TARGET_DIR" ls-files --error-unmatch graphify-out >/dev/null 2>&1; then
    log_warn "Left graphify-out/ - it is tracked in git."
    return 0
  fi
  if is_dry; then log_info "[dry] remove graphify-out/"; return 0; fi
  rm -rf "$d"; log_success "removed graphify-out/"
}

# Global ~/.codex/prompts/ is shared across projects, so be ownership-precise: restore a
# backed-up user original, remove only files carrying our 'ai-dev-kit:command' marker, and
# never touch a same-named prompt the user authored themselves. Gated on Codex-was-here.
remove_codex_prompts() {
  local dir="${CODEX_HOME:-$HOME/.codex}/prompts" c abs bak
  [ -d "$dir" ] || return 0
  for c in $ADK_COMMANDS $ADK_LEGACY_COMMANDS; do
    abs="$dir/$c.md"; bak="$dir/$c.md.adk-bak"
    if [ -e "$bak" ]; then
      # (The backup goes back only over the kit's own prompt - never over one you wrote since.)
      if [ -e "$abs" ] && ! grep -qxF '<!-- ai-dev-kit:command -->' "$abs" 2>/dev/null; then
        log_warn "kept ~/.codex/prompts/$c.md as it is (yours); your earlier copy is still in $c.md.adk-bak"; continue
      fi
      if is_dry; then log_info "[dry] restore codex prompt $c"; continue; fi
      mv -f "$bak" "$abs"; log_success "restored ~/.codex/prompts/$c.md"
    elif [ -f "$abs" ] && grep -qxF '<!-- ai-dev-kit:command -->' "$abs" 2>/dev/null; then
      if is_dry; then log_info "[dry] remove codex prompt $c"; continue; fi
      rm -f "$abs"; log_success "removed ~/.codex/prompts/$c.md"
    elif [ -e "$abs" ]; then
      log_dim "left ~/.codex/prompts/$c.md (not created by ai-dev-kit)"
    fi
  done
}

# Strip the kit's PreToolUse guard hooks from .claude/settings.json so uninstall never
# leaves hooks pointing at deleted scripts (which would error on every tool call).
remove_hooks() {
  local s="$TARGET_DIR/.claude/settings.json"
  [ -f "$s" ] || return 0
  if ! has_cmd python3; then
    if grep -qF '.claude/hooks' "$s" 2>/dev/null; then
      log_warn "python3 missing - couldn't strip kit hooks from .claude/settings.json; remove the PreToolUse guard-* entries by hand."
    fi
    return 0
  fi
  if is_dry; then log_info "[dry] strip ai-dev-kit hooks from .claude/settings.json"; return 0; fi
  python3 "$ADK_ROOT/lib/hooks_merge.py" --remove "$s" \
    && log_success "stripped ai-dev-kit hooks from settings.json" || true
}

# .claude/settings.json is a merge target too: the kit added env.PONYTAIL_DEFAULT_MODE
# (and a model, on request) to a file that may hold your own keys. Take those out again
# and keep everything else; a file that then equals its backup gets the backup's bytes.
remove_claude_settings() {
  local rel=".claude/settings.json" cfg="$TARGET_DIR/.ai-dev-kit-config" owned="" kit_model result
  [ -e "$TARGET_DIR/$rel" ] || [ -e "$TARGET_DIR/$rel.adk-bak" ] || return 0
  has_cmd python3 || return 0            # without it, the manifest rule in remove_managed applies
  if grep -qxF "$rel" "$TARGET_DIR/.ai-dev-kit-manifest" 2>/dev/null; then owned=1; fi
  if [ -z "$owned" ] && [ ! -e "$TARGET_DIR/$rel.adk-bak" ]; then return 0; fi   # never changed by the kit
  if is_dry; then log_info "[dry] take ai-dev-kit's keys out of $rel"; return 0; fi
  # Which model is the kit's: the one setup recorded. A project that only an older kit
  # touched has no record (no AGENTS= line either): that kit always pinned one.
  kit_model="$(sed -n 's/^CLAUDE_MODEL=//p' "$cfg" 2>/dev/null | head -n1 || true)"
  set -- remove "$TARGET_DIR/$rel"
  [ -n "$owned" ] && set -- "$@" --owned
  if [ -n "$kit_model" ]; then set -- "$@" --model "$kit_model"
  elif ! grep -q '^AGENTS=' "$cfg" 2>/dev/null; then set -- "$@" --any-model
  fi
  result="$(python3 "$ADK_ROOT/lib/settings_merge.py" "$@" || true)"
  case "$result" in
    restored)   log_success "restored $rel (your file, as it was before ai-dev-kit)" ;;
    removed)    log_success "removed $rel" ;;
    kept)       log_success "took ai-dev-kit's keys out of $rel (yours kept)" ;;
    kept-both)  log_warn "took ai-dev-kit's keys out of $rel and kept what you added since; your original is still in $rel.adk-bak" ;;
    unparsable) log_warn "$rel is not valid JSON - left as it is, with any backup beside it" ;;
  esac
}

# Remove the MCP server entries the kit added, from .ai-dev-kit-mcp ledger:
#   JSON files (.mcp.json / .vscode/mcp.json): remove just our server key (keep user's).
#   Codex config.toml: remove our managed [mcp_servers.<name>] block.
remove_mcp() {
  local sc="$TARGET_DIR/.ai-dev-kit-mcp" file root name failed=""
  [ -f "$sc" ] || return 0
  while IFS='|' read -r file root name; do
    [ -n "$file" ] && [ -n "$name" ] || continue
    case "$file" in /*|*..*) log_warn "skipping unsafe MCP path: '$file'"; failed=1; continue ;; esac
    if [ "$root" = toml ]; then
      if is_dry; then log_info "[dry] remove Codex MCP block 'mcp-$name'"
      else remove_block "$TARGET_DIR/$file" "mcp-$name"; log_success "removed Codex MCP '$name'"; fi
    else
      if is_dry; then log_info "[dry] remove MCP '$name' from $file"; continue; fi
      [ -f "$TARGET_DIR/$file" ] || continue
      if ! has_cmd python3; then log_warn "python3 missing — left MCP '$name' in $file"; failed=1; continue; fi
      if python3 "$ADK_ROOT/lib/mcp_upsert.py" "$TARGET_DIR/$file" "$root" remove "$name"; then
        log_success "removed MCP '$name' from $file"
        # Delete the file only if the kit's root key is the SOLE top-level key and is
        # now empty. Any other top-level key (even a falsy one like VS Code's
        # "inputs": []) means the file holds user content, so we keep it.
        if python3 -c "import json,sys; d=json.load(open(sys.argv[1])); r=sys.argv[2]; sys.exit(0 if (isinstance(d,dict) and not [k for k in d if k!=r] and not (d.get(r) or {})) else 1)" "$TARGET_DIR/$file" "$root" 2>/dev/null; then
          rm -f "$TARGET_DIR/$file"; log_dim "  ($file had nothing left — removed)"
        fi
      else
        log_warn "couldn't edit $file"; failed=1
      fi
    fi
  done < "$sc"
  if is_dry; then return 0; fi
  if [ -n "$failed" ]; then
    log_warn "Kept .ai-dev-kit-mcp (some MCP entries couldn't be removed) — re-run uninstall after fixing."
  else
    rm -f "$sc"
  fi
}

clean_gitignore() {
  local gi="$TARGET_DIR/.gitignore"
  [ -f "$gi" ] || return 0
  if is_dry; then log_info "[dry] remove ai-dev-kit block from .gitignore"; return 0; fi
  remove_block "$gi" "gitignore"
  # Leave the .gitignore file in place even if now empty — it may be the user's.
  log_success "cleaned .gitignore (removed ai-dev-kit block)"
}

cleanup_empty_dirs() {
  is_dry && return 0
  local d
  for d in .claude/commands .claude/hooks .claude/agents .claude/skills .claude .codex \
           .github/prompts .github/workflows .github docs/guides docs/decisions docs \
           .agents/skills .agents; do
    rmdir "$TARGET_DIR/$d" 2>/dev/null || true
  done
}

# Remove the /openspec-* skills an older kit version installed into the project (recorded
# as OPENSPEC=1 in .ai-dev-kit-config; this version installs none). openspec/ itself
# holds YOUR specs and changes - never touched.
remove_openspec_skills() {
  grep -qx 'OPENSPEC=1' "$TARGET_DIR/.ai-dev-kit-config" 2>/dev/null || return 0
  local removed="" d
  for d in "$TARGET_DIR/.agents/skills"/openspec-* "$TARGET_DIR/.claude/skills"/openspec-*; do
    [ -e "$d" ] || [ -L "$d" ] || continue      # the .claude/skills entries are links
    if is_dry; then log_info "[dry] remove ${d#"$TARGET_DIR"/}"; removed=1; continue; fi
    rm -rf "$d"; removed=1
  done
  if [ -f "$TARGET_DIR/.agents/skills/.openspec-target" ]; then
    if is_dry; then log_info "[dry] remove .agents/skills/.openspec-target"
    else rm -f "$TARGET_DIR/.agents/skills/.openspec-target"; fi
    removed=1
  fi
  [ -n "$removed" ] && ! is_dry && log_success "removed the /openspec-* skills an older kit installed (openspec/ kept - it holds your specs)"
  return 0
}

remove_superpowers() {
  log_step "Superpowers (global plugin)"
  if has_cmd claude; then
    if is_dry; then log_info "[dry] claude plugin uninstall $SUPERPOWERS_PLUGIN"
    else claude plugin uninstall "$SUPERPOWERS_PLUGIN" >/dev/null 2>&1 \
           && log_success "Claude: Superpowers uninstalled." \
           || log_warn "Claude: couldn't auto-uninstall Superpowers (try /plugin)."; fi
  fi
  if has_cmd copilot; then
    if is_dry; then log_info "[dry] copilot plugin uninstall $SUPERPOWERS_PLUGIN"
    else copilot plugin uninstall "$SUPERPOWERS_PLUGIN" >/dev/null 2>&1 \
           && log_success "Copilot CLI: Superpowers uninstalled." \
           || log_warn "Copilot CLI: couldn't auto-uninstall Superpowers."; fi
  fi
  log_dim "Codex: remove Superpowers interactively via 'codex' → /plugins if you installed it there."
}

remove_graphify_tool() {
  log_step "graphify (global tool)"
  if has_cmd graphify; then
    if is_dry; then log_info "[dry] graphify uninstall (remove skill from assistants)"
    else graphify uninstall >/dev/null 2>&1 || log_warn "graphify uninstall returned non-zero."; fi
  fi
  if has_cmd uv; then
    if is_dry; then log_info "[dry] uv tool uninstall graphifyy"
    else uv tool uninstall graphifyy >/dev/null 2>&1 \
           && log_success "graphify CLI uninstalled." \
           || log_warn "uv tool uninstall graphifyy returned non-zero."; fi
  fi
}

main() {
  [ -d "$TARGET_DIR" ] || die "Target directory not found: $TARGET_DIR"
  TARGET_DIR="$(cd "$TARGET_DIR" && pwd)"; export TARGET_DIR
  HAVE_MANIFEST=""; [ -f "$TARGET_DIR/.ai-dev-kit-manifest" ] && HAVE_MANIFEST=1
  RECORDED_SUMS="$(grep '^sum ' "$TARGET_DIR/.ai-dev-kit-config" 2>/dev/null || true)"   # what setup wrote, by checksum
  HAD_CODEX="";     [ -f "$TARGET_DIR/.codex/config.toml" ] && HAD_CODEX=1

  log_step "ai-dev-kit uninstall → $TARGET_DIR"
  is_dry && log_warn "DRY RUN — nothing will be changed."
  [ -f "$TARGET_DIR/.ai-dev-kit-manifest" ] || log_warn "No manifest here — will do a best-effort cleanup."
  [ -n "$WITH_SUPERPOWERS" ] && log_info "Will also uninstall the Superpowers plugin (global)."
  [ -n "$WITH_GRAPHIFY" ]    && log_info "Will also uninstall graphify (global tool)."

  if [ -z "$ASSUME_YES" ] && ! is_dry; then
    confirm "Remove ai-dev-kit's files from this project?" n || die "Aborted."
  fi

  remove_hooks
  remove_claude_settings
  remove_mcp                 # legacy: kit versions before OpenSpec added MCP servers
  remove_openspec_skills
  remove_project_files
  [ -n "$HAD_CODEX" ] && remove_codex_prompts || true
  remove_graphify_out
  clean_gitignore
  is_dry || rm -f "$TARGET_DIR/.ai-dev-kit-config"
  cleanup_empty_dirs
  [ -n "$WITH_SUPERPOWERS" ] && remove_superpowers
  [ -n "$WITH_GRAPHIFY" ]    && remove_graphify_tool

  log_step "Done"
  if is_dry; then log_info "(dry run — re-run without --dry-run to apply)"; fi
}

main
