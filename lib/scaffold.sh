# lib/scaffold.sh - render templates into the TARGET_DIR project. Idempotent + conflict-aware.
# shellcheck shell=bash
[ -n "${_ADK_SCAFFOLD_SOURCED:-}" ] && return 0
_ADK_SCAFFOLD_SOURCED=1

# Reusable commands list (single source of truth, shared with uninstall.sh).
# shellcheck source=/dev/null
. "$ADK_ROOT/lib/commands.sh"
# shellcheck source=/dev/null
. "$ADK_ROOT/lib/toolinfo.sh"
# shellcheck source=/dev/null
. "$ADK_ROOT/lib/install_openspec.sh"    # the OpenSpec version the CI check is rendered with

# ---- manifest + conflict handling ----------------------------------------
# The manifest (.ai-dev-kit-manifest) lists the project-relative paths the kit created,
# so .gitignore + uninstall.sh act only on real kit files. .ai-dev-kit-config keeps a
# checksum of each as the kit last wrote it ("sum <cksum> <path>"): a file that still
# matches is refreshed on the next run and removed by uninstall, one you changed is kept.
# During scaffolding ADK_MANIFEST points at a temp file; it is moved into place only on
# success (see scaffold_project), so a mid-run abort never leaves a partial manifest.
_manifest() { printf '%s' "${ADK_MANIFEST:-$TARGET_DIR/.ai-dev-kit-manifest}"; }

_PRIOR_MANIFEST=""   # the manifest of the last run
_PRIOR_SUMS=""       # its "sum <cksum> <path>" lines
_WROTE=""            # paths written in this run, one per line
_YOURS=""            # paths the kit created and found changed in this run: kept as yours
_KIT_CLAUDE_MODEL="" # the model the kit pinned in .claude/settings.json, if it pinned one
_PRIOR_CODEX_PROMPTS="" # the commands whose Codex prompts the last run was responsible for
_load_prior_manifest() {
  local m="$TARGET_DIR/.ai-dev-kit-manifest"
  if [ -f "$m" ]; then _PRIOR_MANIFEST="$(cat "$m")"; else _PRIOR_MANIFEST=""; fi
  _PRIOR_SUMS="$(grep '^sum ' "$TARGET_DIR/.ai-dev-kit-config" 2>/dev/null || true)"
  _KIT_CLAUDE_MODEL="$(sed -n 's/^CLAUDE_MODEL=//p' "$TARGET_DIR/.ai-dev-kit-config" 2>/dev/null | head -n1 || true)"
  _PRIOR_CODEX_PROMPTS="$(sed -n 's/^CODEX_PROMPTS=//p' "$TARGET_DIR/.ai-dev-kit-config" 2>/dev/null | head -n1 || true)"
  _WROTE=""; _YOURS=""
}

# _kit_owns <project-relative-path> : true if a PRIOR run created this file.
_kit_owns() {
  [ -n "$_PRIOR_MANIFEST" ] || return 1
  printf '%s\n' "$_PRIOR_MANIFEST" | grep -qxF -- "$1"
}

# _untouched <abs> <rel> : the file is exactly what a kit wrote - this project's last run
# by its recorded checksum, or an older kit version by the published list (kit_wrote in
# lib/idempotent.sh). False when it was changed, and when nobody can tell.
_untouched() {
  kit_wrote "$1" "$2" "$_PRIOR_SUMS"
}

# keep_manifest <rel> : the kit created <rel> on an earlier run and did not rewrite it now.
keep_manifest() {
  grep -qxF -- "$1" "$(_manifest)" 2>/dev/null || printf '%s\n' "$1" >> "$(_manifest)"
}

# record_manifest <rel> : the kit wrote <rel> in this run; its content is the kit's.
record_manifest() {
  keep_manifest "$1"
  _WROTE="$_WROTE"$'\n'"$1"
}

# _keep_as_yours <rel> : a file the kit created is no longer what it wrote. It keeps its
# place in the manifest (the list feeds .gitignore in --gitignore mode) and is remembered
# as changed, so that uninstall keeps it too.
_keep_as_yours() {
  keep_manifest "$1"
  _YOURS="$_YOURS"$'\n'"$1"
}

# _removed_by_you <rel> : update.sh only (ADK_KEEP_REMOVED). The kit created this file on
# an earlier run and it is gone now: you removed it, and an update does not bring it
# back. It keeps its line in the manifest, so the update after this one knows too.
# setup.sh does recreate it - setting a project up is what that is for.
_removed_by_you() {
  [ -n "${ADK_KEEP_REMOVED:-}" ] && _kit_owns "$1" && [ ! -e "$TARGET_DIR/$1" ] || return 1
  keep_manifest "$1"
  log_dim "$1 was removed here - left that way (setup.sh brings it back)."
}

# should_write <abs> <rel> : decide whether to (over)write a managed file.
#   - no existing file                       -> write
#   - exactly what a kit wrote (_untouched)  -> write: the normal re-run update. This holds
#     without a manifest too, so an older kit's untouched files are upgraded in any clone.
#   - anything else is yours: a file you already had, or one of ours you changed
#                                            -> apply ON_CONFLICT (prompt|backup|skip|overwrite)
# --yes keeps your file (skip); replacing it takes an explicit --on-conflict.
# Returns 0 to proceed (caller writes + records), 1 to skip.
should_write() {
  local abs="$1" rel="$2" policy="${ON_CONFLICT:-prompt}" whose="yours"
  if [ ! -e "$abs" ]; then
    if _removed_by_you "$rel"; then return 1; fi
    return 0
  fi
  _untouched "$abs" "$rel" && return 0
  if _kit_owns "$rel"; then
    whose="changed since ai-dev-kit wrote it"
    _keep_as_yours "$rel"
    [ "$policy" = prompt ] && policy=skip       # not asked again on every run
  fi
  [ "$policy" = prompt ] && [ -n "${ASSUME_YES:-}" ] && policy=skip
  # A backup is made once and never overwritten: with one in place there is nowhere to
  # put this copy, so it is kept rather than replaced.
  if [ -e "$abs.adk-bak" ] && { [ "$policy" = backup ] || [ "$policy" = prompt ]; }; then
    log_warn "$rel exists ($whose) and $rel.adk-bak already holds an earlier copy - kept. Move that backup away, or use --on-conflict=overwrite."
    return 1
  fi
  case "$policy" in
    overwrite) log_warn "$rel exists ($whose) - overwriting, no backup."; return 0 ;;
    skip)      log_info "$rel exists ($whose) - kept."; return 1 ;;
    backup)    backup_once "$abs"; log_warn "$rel exists ($whose) - backed up to $rel.adk-bak, replacing."; return 0 ;;
    prompt)
      if confirm "$rel already exists and wasn't created by ai-dev-kit. Replace it (your copy is backed up)?" n; then
        backup_once "$abs"; return 0
      fi
      log_info "$rel - kept yours."; return 1 ;;
    *) log_warn "Unknown --on-conflict='$policy' - keeping $rel."; return 1 ;;
  esac
}

# Strip (or unwrap) the graphify-only sections of a template. Sections are wrapped in
#   <!-- adk:graphify -->  ...  <!-- /adk:graphify -->
# With graphify enabled only the marker lines are dropped; disabled drops the section,
# so generated files contain no graphify mention at all.
_filter_graphify() {
  if [ -n "${WANT_GRAPHIFY:-}" ]; then
    sed '/<!-- adk:graphify -->/d; /<!-- \/adk:graphify -->/d'
  else
    sed '/<!-- adk:graphify -->/,/<!-- \/adk:graphify -->/d'
  fi
}

_cmd_desc() {
  case "$1" in
    pr-review)       echo "Review a PR: correctness, security, standards; re-review, report, fix, describe." ;;
    progress-report) echo "Generate a project progress report for a given period." ;;
    deep-test)       echo "Design and run an in-depth testing algorithm for a target." ;;
    repeatable-task) echo "Turn a recurring task into a deterministic, repeatable runbook." ;;
    security-audit)  echo "Security review of a diff/area in this session (no API key)." ;;
    report-html)     echo "Render a report/plan/topic as a styled, self-contained HTML file." ;;
    fill-agents)     echo "Fill AGENTS.md placeholders from repo evidence (code, git history, config)." ;;
    update-tools)    echo "Upgrade ai-dev-kit's installed tools and clean up legacy kit files." ;;
    review-fresh)    echo "Fresh-context verdict review of a diff vs its criteria." ;;
    verify-feature)  echo "Post-code verify: format+lint, parallel review lenses/tests/device/docs, commit msg + PR text." ;;
    *)               echo "ai-dev-kit command." ;;
  esac
}

# Recommended model per command (Claude Code frontmatter; '' = inherit session model).
# Route by task difficulty: retrieval/bookkeeping -> default, long-horizon reasoning -> opus.
_cmd_model() {
  case "$1" in
    review-fresh|verify-feature) echo "opus" ;;
    *)                           echo "" ;;
  esac
}

_cmd_hint() {
  case "$1" in
    pr-review)       echo "PR ref or URL (default: current diff)" ;;
    progress-report) echo "period, e.g. 'this week'" ;;
    deep-test)       echo "file / module / feature to test" ;;
    repeatable-task) echo "task to codify" ;;
    security-audit)  echo "PR ref / path (default: current diff)" ;;
    report-html)     echo "topic, file, or report to render (default: ask)" ;;
    fill-agents)     echo "path to the repo (default: current directory)" ;;
    update-tools)    echo "path to the repo (default: current directory)" ;;
    review-fresh)    echo "branch / diff ref / openspec change id (default: current branch)" ;;
    verify-feature)  echo "branch or openspec change id (default: current branch)" ;;
    *)               echo "argument" ;;
  esac
}

# Claude Code: .claude/commands/<name>.md  (argument via $ARGUMENTS)
_write_command_claude() {
  local name="$1" body="$2" rel=".claude/commands/$1.md" dest="$TARGET_DIR/.claude/commands/$1.md" tmp model
  should_write "$dest" "$rel" || return 0
  mkdir -p "$TARGET_DIR/.claude/commands"; tmp="$(mktemp)"
  model="$(_cmd_model "$name")"
  {
    printf -- '---\n'
    printf 'description: %s\n' "$(_cmd_desc "$name")"
    printf 'argument-hint: "%s"\n' "$(_cmd_hint "$name")"
    [ -n "$model" ] && printf 'model: %s\n' "$model"
    printf -- '---\n\n'
    sed 's/__ARG__/$ARGUMENTS/g' "$body" | _filter_graphify
  } > "$tmp"
  put_file "$tmp" "$dest"
  record_manifest "$rel"
}

# Codex CLI: $CODEX_HOME/prompts/<name>.md (USER-GLOBAL; argument via $ARGUMENTS). Invoke /prompts:<name>
# Global (outside the project), so it is not in the project manifest; uninstall handles it by name.
_write_command_codex() {
  local name="$1" body="$2" dir dest tmp
  dir="${CODEX_HOME:-$HOME/.codex}/prompts"; dest="$dir/$1.md"
  mkdir -p "$dir"; tmp="$(mktemp)"
  {
    printf -- '---\n'
    printf 'description: %s\n' "$(_cmd_desc "$name")"
    printf 'argument-hint: "%s"\n' "$(_cmd_hint "$name")"
    printf -- '---\n\n'
    sed 's/__ARG__/$ARGUMENTS/g' "$body" | _filter_graphify
    printf '\n<!-- ai-dev-kit:command -->\n'   # ownership marker (global dir, not in manifest)
  } > "$tmp"
  # A prompt of that name that the kit did not write is yours, like a project file:
  # kept, unless --on-conflict asks for a replacement (backup keeps a copy first). The
  # exact marker line decides, so a prompt that only mentions the string stays yours.
  if [ -f "$dest" ] && ! grep -qxF '<!-- ai-dev-kit:command -->' "$dest" 2>/dev/null; then
    case "${ON_CONFLICT:-prompt}" in
      overwrite) ;;
      backup)    if [ -e "$dest.adk-bak" ]; then      # a backup is made once, never overwritten
                   log_warn "${dest/#$HOME/~} exists (yours) and its .adk-bak already holds an earlier copy - kept."
                   rm -f "$tmp"; return 0
                 fi
                 backup_once "$dest" ;;
      *)         log_info "${dest/#$HOME/~} exists (yours) - kept."; rm -f "$tmp"; return 0 ;;
    esac
  elif [ ! -e "$dest" ] && [ -n "${ADK_KEEP_REMOVED:-}" ]; then
    # update.sh: a prompt this project already had is gone because you removed it, and
    # stays removed; one for a command the kit added since (not on record) is written.
    case " $_PRIOR_CODEX_PROMPTS " in
      *" $name "*) log_dim "${dest/#$HOME/~} was removed - left that way (setup.sh brings it back)."
                   rm -f "$tmp"; return 0 ;;
    esac
  fi
  put_file "$tmp" "$dest"
}

# Copilot: .github/prompts/<name>.prompt.md (IDE chat only; argument via ${input:arg})
_write_command_copilot() {
  local name="$1" body="$2" rel=".github/prompts/$1.prompt.md" dest="$TARGET_DIR/.github/prompts/$1.prompt.md" tmp
  should_write "$dest" "$rel" || return 0
  mkdir -p "$TARGET_DIR/.github/prompts"; tmp="$(mktemp)"
  {
    printf -- '---\n'
    printf 'description: %s\n' "$(_cmd_desc "$name")"
    printf 'mode: agent\n'
    printf -- '---\n\n'
    sed 's/__ARG__/${input:arg}/g' "$body" | _filter_graphify
  } > "$tmp"
  put_file "$tmp" "$dest"
  record_manifest "$rel"
}

scaffold_commands() {
  local KIT="$ADK_ROOT" name body
  for name in $ADK_COMMANDS; do
    body="$KIT/templates/commands/$name.md"
    [ -f "$body" ] || continue
    [ -n "${EN_CLAUDE:-}" ]  && _write_command_claude  "$name" "$body"
    [ -n "${EN_CODEX:-}" ]   && _write_command_codex   "$name" "$body"
    [ -n "${EN_COPILOT:-}" ] && _write_command_copilot "$name" "$body"
  done
  if [ -n "${EN_CLAUDE:-}" ];  then log_success "Claude commands -> .claude/commands/*.md (invoke: /pr-review …)"; fi
  if [ -n "${EN_COPILOT:-}" ]; then log_success "Copilot prompts -> .github/prompts/*.prompt.md (IDE chat: /pr-review …)"; fi
  if [ -n "${EN_CODEX:-}" ]; then
    log_success "Codex prompts -> ${CODEX_HOME:-$HOME/.codex}/prompts/*.md (USER-GLOBAL; invoke: /prompts:pr-review …)"
    log_dim "Codex prompts are global (no per-project scope) and need a Codex restart to appear."
  fi
  tool_info commands
  return 0
}

# Decide graphify before anything is installed or rendered. A project that enabled it
# earlier keeps it, flag or no flag: its config says so, it already has a graph, or - in
# a teammate's fresh clone, where neither exists - the committed kit block in .gitignore
# ignores graphify-out/. --no-graphify (NO_GRAPHIFY) turns it off explicitly.
resolve_graphify() {
  [ -z "${WANT_GRAPHIFY:-}" ] || return 0
  [ -z "${NO_GRAPHIFY:-}" ] || return 0
  if grep -qx 'GRAPHIFY=1' "$TARGET_DIR/.ai-dev-kit-config" 2>/dev/null \
     || [ -f "$TARGET_DIR/graphify-out/graph.json" ] \
     || awk '/^# >>> ai-dev-kit:gitignore >>>/{b=1; next} /^# <<< ai-dev-kit:gitignore <<</{b=0}
             b && $0=="graphify-out/"{found=1} END{exit !found}' "$TARGET_DIR/.gitignore" 2>/dev/null; then
    WANT_GRAPHIFY=1; export WANT_GRAPHIFY
    log_dim "graphify is already enabled for this project - keeping it (--no-graphify turns it off)."
  fi
  return 0
}

# --gitignore ("local mode") sticks, like graphify: a project whose kit block already
# ignores the generated files keeps ignoring them on a run without the flag - otherwise
# they would all turn up as untracked. --no-gitignore (NO_GITIGNORE) turns it off.
resolve_local_mode() {
  [ -z "${GITIGNORE_GENERATED:-}" ] || return 0
  [ -z "${NO_GITIGNORE:-}" ] || return 0
  if awk '/^# >>> ai-dev-kit:gitignore >>>/{b=1; next} /^# <<< ai-dev-kit:gitignore <<</{b=0}
          b && /^\//{found=1} END{exit !found}' "$TARGET_DIR/.gitignore" 2>/dev/null; then
    GITIGNORE_GENERATED=1; export GITIGNORE_GENERATED
    log_dim "Generated files are already ignored here (--gitignore) - keeping that (--no-gitignore turns it off)."
  fi
  return 0
}

# Record what later runs and scripts need (project-local, gitignored).
#   GRAPHIFY=1  graphify is enabled here (update.sh upgrades it and rebuilds the graph).
#   OPENSPEC=1  an older kit version put the /openspec-* skills into this project, so
#               uninstall removes them. This version installs no skills and never sets
#               it; it only carries the line forward.
#   AGENTS=...  the agents this project was set up for (update.sh scaffolds for the same).
#   CLAUDE_MODEL=...  the model the kit pinned in .claude/settings.json, if any: the one
#               uninstall takes out. A model you set yourself is not recorded and stays.
#   CODEX_PROMPTS=...  the commands whose prompts this run kept in ~/.codex/prompts/.
#               That folder is outside the project and has no manifest; this line is how
#               update.sh tells a prompt you removed from one the kit has added since.
#   sum <cksum> <path>  a file in the manifest, as the kit last wrote it. One written in
#               this run gets a fresh checksum; one that was kept - or is not there at
#               the moment - carries its old line, so a file you changed keeps counting
#               as changed and one that comes back unchanged is still the kit's. A file
#               from an older kit that was found changed has no line to carry and is
#               marked "edited", which no checksum equals - so uninstall keeps it too.
config_step() {
  local cfg="$TARGET_DIR/.ai-dev-kit-config" rel owned=""
  if grep -qx 'OPENSPEC=1' "$cfg" 2>/dev/null; then owned=1; fi
  {
    echo "GRAPHIFY=${WANT_GRAPHIFY:+1}"
    echo "OPENSPEC=${owned:+1}"
    echo "AGENTS=${ADK_AGENTS:-}"
    echo "CLAUDE_MODEL=$_KIT_CLAUDE_MODEL"
    echo "CODEX_PROMPTS=${EN_CODEX:+$ADK_COMMANDS}"
    while IFS= read -r rel; do
      # (A file that is absent for now - update.sh on another branch - keeps its line.)
      case $'\n'"$_WROTE"$'\n' in
        *$'\n'"$rel"$'\n'*)
          if [ -f "$TARGET_DIR/$rel" ]; then echo "sum $(file_sum "$TARGET_DIR/$rel") $rel"; continue; fi ;;
      esac
      case $'\n'"$_PRIOR_SUMS"$'\n' in
        *" $rel"$'\n'*) printf '%s\n' "$_PRIOR_SUMS" | awk -v p="$rel" '$3 == p { print; exit }'; continue ;;
      esac
      case $'\n'"$_YOURS"$'\n' in
        *$'\n'"$rel"$'\n'*) echo "sum edited $rel" ;;
      esac
    done < "$(_manifest)"
  } > "$cfg"
  return 0
}

# Write the kit's .gitignore entries as one managed block (so uninstall removes
# exactly our lines). Always ignores generated/local artifacts; in --gitignore mode
# it also ignores the generated project files from the manifest.
gitignore_step() {
  local gi="$TARGET_DIR/.gitignore" line
  {
    [ -n "${WANT_GRAPHIFY:-}" ] && echo "graphify-out/"
    echo "*.local.*"
    echo ".claude/settings.local.json"
    echo "*.adk-bak"
    echo ".ai-dev-kit-manifest"
    echo ".ai-dev-kit-config"
    if [ -n "${GITIGNORE_GENERATED:-}" ]; then
      while IFS= read -r line; do
        [ -n "$line" ] && echo "/$line"
      done < "$(_manifest)"
    fi
  } | upsert_block "$gi" "gitignore"
  if [ -n "${GITIGNORE_GENERATED:-}" ]; then log_info "Local mode: generated files added to .gitignore."; fi
  return 0
}

# Claude-only guardrail hooks. --with-hooks installs the two scripts and wires them:
# hooks_merge.py is declarative and rewrites exactly the kit's entries in settings.json
# (user hooks untouched). Without the flag, a script an earlier run installed is still
# brought up to date, like every other kit file; the wiring is left as you have it.
scaffold_hooks() {
  local f rel
  if ! has_cmd python3; then
    [ -z "${WANT_HOOKS:-}" ] || log_warn "python3 not found - skipping Claude hooks."
    return 0
  fi
  for f in guard-bash.py guard-paths.py; do
    rel=".claude/hooks/$f"
    if _removed_by_you "$rel"; then continue; fi
    if [ -z "${WANT_HOOKS:-}" ] && ! { _kit_owns "$rel" && [ -f "$TARGET_DIR/$rel" ]; }; then continue; fi
    should_write "$TARGET_DIR/$rel" "$rel" || continue   # yours once edited
    mkdir -p "$TARGET_DIR/.claude/hooks"
    cp "$ADK_ROOT/templates/claude/hooks/$f" "$TARGET_DIR/$rel"
    chmod +x "$TARGET_DIR/$rel" 2>/dev/null || true
    record_manifest "$rel"
  done
  [ -n "${WANT_HOOKS:-}" ] || return 0
  if python3 "$ADK_ROOT/lib/hooks_merge.py" "$TARGET_DIR/.claude/settings.json"; then
    log_success "Claude guardrail hooks -> .claude/hooks/ + settings.json (deny secrets / dangerous cmds)"
    tool_info hooks
  else
    log_warn "Could not merge hooks into .claude/settings.json."
  fi
}

# Retired: the OpenSpec approval gate and the red-build stop hook (the workflow has no
# approval file and is enforced by CLAUDE.md plus the CI check). A project that an older
# kit version set up loses the two scripts and their settings.json entries; the guardrail
# hooks and your own hooks stay.
_retire_process_hooks() {
  local f rel s="$TARGET_DIR/.claude/settings.json"
  for f in process-gate.py process-stop.py; do
    rel=".claude/hooks/$f"
    [ -f "$TARGET_DIR/$rel" ] || continue
    if _untouched "$TARGET_DIR/$rel" "$rel"; then      # an older kit's script, as it wrote it
      rm -f "$TARGET_DIR/$rel"
      log_info "$rel removed - the process hooks are retired."
    elif _kit_owns "$rel"; then
      _keep_as_yours "$rel"
      log_warn "$rel is retired and no longer wired. You changed it, so the file is kept."
    fi
  done
  if grep -qE 'hooks/process-(gate|stop)\.py' "$s" 2>/dev/null; then
    if has_cmd python3 && python3 "$ADK_ROOT/lib/hooks_merge.py" --retire "$s"; then
      log_info "Retired process hooks unwired from .claude/settings.json."
    else
      log_warn "Remove the process-gate.py / process-stop.py entries from .claude/settings.json by hand (needs python3)."
    fi
  fi
  return 0
}

scaffold_extras() {
  _retire_process_hooks
  if [ -n "${EN_CLAUDE:-}" ]; then scaffold_hooks; fi
  return 0
}

# _render <template> <dest> : @@TOKENS@@ filled in; graphify-only sections kept or dropped.
_render() {
  local tmp
  render_template "$1" "$2" || return 1
  tmp="$(mktemp)"
  _filter_graphify < "$2" > "$tmp" && put_file "$tmp" "$2"
}

# What the workflow refers to, beside the code: the two guides for people, a PR template
# with the lane and the checklist, and the skeletons of the roadmap and the decision log.
scaffold_docs() {
  local rel
  for rel in docs/guides/develop-a-feature.md docs/guides/test-a-feature.md; do
    should_write "$TARGET_DIR/$rel" "$rel" || continue
    _render "$ADK_ROOT/templates/$rel" "$TARGET_DIR/$rel"
    record_manifest "$rel"
  done

  # GitHub reads a PR template under several names, in three folders: one is enough.
  rel=".github/pull_request_template.md"
  if [ ! -e "$TARGET_DIR/$rel" ] && [ -n "$(find "$TARGET_DIR" "$TARGET_DIR/.github" "$TARGET_DIR/docs" \
        -maxdepth 1 -iname 'pull_request_template*' 2>/dev/null | head -n1)" ]; then
    log_info "A pull request template is already there - kept."
  elif should_write "$TARGET_DIR/$rel" "$rel"; then
    mkdir -p "$TARGET_DIR/.github"
    cp "$ADK_ROOT/templates/github/pull_request_template.md" "$TARGET_DIR/$rel"
    record_manifest "$rel"
  fi

  # The roadmap and the decision log hold the project's history: written when absent,
  # and never again.
  for rel in docs/roadmap.md docs/decisions/DECISIONS.md; do
    if [ -e "$TARGET_DIR/$rel" ]; then
      _kit_owns "$rel" && keep_manifest "$rel"     # same manifest position on every run
      continue
    fi
    if _removed_by_you "$rel"; then continue; fi
    render_template "$ADK_ROOT/templates/$rel.tmpl" "$TARGET_DIR/$rel"
    record_manifest "$rel"
  done
  log_success "In place: the guides (docs/guides/), a PR template, docs/roadmap.md and docs/decisions/DECISIONS.md"
  return 0
}

# The branch a push-triggered check belongs on: the repository's default branch, never
# the one that happens to be checked out (setup is often run on a feature branch).
#   1. the branch the CI check already names - so a later run cannot move it
#   2. the remote's default branch, when git knows it (origin/HEAD)
#   3. main or master, if the repository has one
#   4. the branch a repository without commits starts on, or the only branch it has
#   5. main - when nothing above tells, a wrong guess must at least be a stable one
_default_branch() {
  local b wf="$TARGET_DIR/.github/workflows/openspec-validate.yml"
  # (An older kit's check is no witness: that kit wrote "main" into every project.)
  if [ -f "$wf" ] && ! grep -qxF "sum $(file_sum "$wf") .github/workflows/openspec-validate.yml" \
       "$ADK_ROOT/lib/legacy-sums.txt" 2>/dev/null; then
    b="$(sed -n 's/^ *branches: *\["\{0,1\}\([^]"]*\)"\{0,1\}\].*/\1/p' "$wf" 2>/dev/null | head -n1 || true)"
    if [ -n "$b" ]; then echo "$b"; return 0; fi
  fi
  if b="$(git -C "$TARGET_DIR" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null)"; then
    echo "${b#origin/}"; return 0
  fi
  for b in main master; do
    if git -C "$TARGET_DIR" show-ref --verify --quiet "refs/heads/$b" 2>/dev/null \
       || git -C "$TARGET_DIR" show-ref --verify --quiet "refs/remotes/origin/$b" 2>/dev/null; then
      echo "$b"; return 0
    fi
  done
  if ! git -C "$TARGET_DIR" rev-parse --verify --quiet HEAD >/dev/null 2>&1; then    # no commit yet
    git -C "$TARGET_DIR" symbolic-ref --quiet --short HEAD 2>/dev/null || echo main
    return 0
  fi
  b="$(git -C "$TARGET_DIR" for-each-ref --format='%(refname:short)' refs/heads 2>/dev/null || true)"
  case "$b" in ""|*$'\n'*) echo main ;; *) echo "$b" ;; esac
}

# OpenSpec, when the kit initialised it in this run (or already owns the check):
#   - openspec/config.yaml: the workflow's rules, written over the default of a folder
#     `openspec init` just created. A config.yaml that was already there is the project's
#     and is never touched - nor is this one on a later run. It is not recorded in the
#     manifest: openspec/ holds your specs, and uninstall leaves all of it.
#   - the CI check: `openspec validate --all --strict` at the pinned version, whenever
#     openspec/ or the workflow file changes.
scaffold_openspec() {
  if [ -n "${ADK_OPENSPEC_FRESH:-}" ]; then
    cp "$ADK_ROOT/templates/openspec/config.yaml" "$TARGET_DIR/openspec/config.yaml"
    log_success "OpenSpec rules -> openspec/config.yaml (specs say what works today; no proposal.md)"
  fi
  local rel=".github/workflows/openspec-validate.yml"
  if [ -z "${ADK_OPENSPEC_DONE:-}" ] && ! _kit_owns "$rel"; then return 0; fi
  should_write "$TARGET_DIR/$rel" "$rel" || return 0
  render_template "$ADK_ROOT/templates/github/openspec-validate.yml.tmpl" "$TARGET_DIR/$rel"
  record_manifest "$rel"
  log_success "OpenSpec CI check -> $rel (openspec@${ADK_OPENSPEC_VERSION:-?} validate --all --strict)"
  return 0
}

# One OpenSpec version everywhere is the point of the pin. Two files install it outside
# this machine, and the kit rewrites neither once it is yours (the CI check you edited,
# the Copilot setup steps always): say so when one names another version, rather than
# let the difference show up as a spec that passes here and fails there.
_check_openspec_pins() {
  local f v
  for f in .github/workflows/openspec-validate.yml .github/workflows/copilot-setup-steps.yml; do
    v="$(sed -n -e 's/.*@fission-ai\/openspec@\([0-9][0-9A-Za-z.+-]*\).*/\1/p' \
                -e 's/.*OPENSPEC_VERSION=\([0-9][0-9A-Za-z.+-]*\).*/\1/p' "$TARGET_DIR/$f" 2>/dev/null | head -n1 || true)"
    if [ -n "$v" ] && [ "$v" != "$ADK_OPENSPEC_VERSION" ]; then
      log_warn "$f installs OpenSpec $v, not $ADK_OPENSPEC_VERSION - change the version in that file by hand (the kit does not rewrite it)."
    fi
  done
  return 0
}

# .claude/settings.json is a merge target, like CLAUDE.md: it may be yours, with your own
# keys. The kit adds env.PONYTAIL_DEFAULT_MODE=off (ponytail is a review, not an
# always-on mode) and, only with --claude-model, the model - and leaves the rest alone.
# A file that already has them keeps its bytes. $2 is set when the kit created the file.
_merge_claude_settings() {
  local f="$1" owned="$2"
  if ! has_cmd python3; then
    grep -q '"PONYTAIL_DEFAULT_MODE"' "$f" 2>/dev/null \
      || log_warn "python3 not found - add \"env\": {\"PONYTAIL_DEFAULT_MODE\": \"off\"} to .claude/settings.json yourself."
    return 0
  fi
  # shellcheck disable=SC2086  # the two optional arguments are deliberate word splits
  python3 "$ADK_ROOT/lib/settings_merge.py" add "$f" ${owned:+--owned} ${CLAUDE_MODEL:+--model "$CLAUDE_MODEL"} \
    || log_warn "Could not update .claude/settings.json."
  return 0
}

# .claude/settings.json: created when it is not there, merged into when it is - the
# kit's own from an earlier run, or yours. Never replaced.
scaffold_claude_settings() {
  local cs=".claude/settings.json" owned=""
  if _removed_by_you "$cs"; then return 0; fi
  if [ ! -e "$TARGET_DIR/$cs" ]; then
    render_template "$ADK_ROOT/templates/claude/settings.json.tmpl" "$TARGET_DIR/$cs"
    record_manifest "$cs"; owned=1
  elif _kit_owns "$cs"; then
    keep_manifest "$cs"; owned=1
  fi
  # Which model is the kit's, so that uninstall takes out that one and no other: the one
  # --claude-model names now, else the one recorded earlier, else - in a file that an
  # older kit created, which always pinned one - the one the file holds.
  if [ -n "${CLAUDE_MODEL:-}" ]; then
    _KIT_CLAUDE_MODEL="$CLAUDE_MODEL"
  elif [ -z "$_KIT_CLAUDE_MODEL" ] && _kit_owns "$cs" && has_cmd python3 \
       && ! grep -q '^AGENTS=' "$TARGET_DIR/.ai-dev-kit-config" 2>/dev/null; then
    _KIT_CLAUDE_MODEL="$(python3 -c 'import json, sys
print(json.load(open(sys.argv[1])).get("model") or "")' "$TARGET_DIR/$cs" 2>/dev/null || true)"
  fi
  _merge_claude_settings "$TARGET_DIR/$cs" "$owned"
}

# Refresh only the two values the kit manages in a config.toml it created on an earlier
# run; MCP servers and anything else added since are kept.
_refresh_codex_model() {
  local f="$1" tmp m r
  [ -n "${CODEX_MODEL:-}" ] || return 0        # nothing was asked for (update.sh)
  m="$(printf '%s' "$CODEX_MODEL" | sed -e 's/[\\&|]/\\&/g')"
  r="$(printf '%s' "${CODEX_REASONING:-}" | sed -e 's/[\\&|]/\\&/g')"
  tmp="$(mktemp)"
  if sed -e "s|^\\(model = \\)\"[^\"]*\"|\\1\"$m\"|" \
         -e "s|^\\(model_reasoning_effort = \\)\"[^\"]*\"|\\1\"$r\"|" "$f" > "$tmp"; then
    put_file "$tmp" "$f"
  else
    rm -f "$tmp"
  fi
  return 0
}

# _refresh_owned <rel> <function> : run an in-place refresh on a file the kit created.
# If you had not changed the file, what the refresh leaves is still the kit's content.
_refresh_owned() {
  local rel="$1" pristine=""
  if _untouched "$TARGET_DIR/$rel" "$rel"; then pristine=1; fi
  "$2" "$TARGET_DIR/$rel"
  if [ -n "$pristine" ]; then record_manifest "$rel"; else keep_manifest "$rel"; fi
}

# True when CLAUDE.md, outside the kit's own blocks, has a heading about lanes: the
# project wrote its workflow itself, and a second one would only contradict it.
_has_own_workflow() {
  awk '
    /^<!-- >>> ai-dev-kit:[a-z-]+ >>> -->$/ { kit = 1; next }
    /^<!-- <<< ai-dev-kit:[a-z-]+ <<< -->$/ { kit = 0; next }
    /^[ ]?[ ]?[ ]?(```|~~~)/ {                          # a "# comment" in a code block is no heading
      m = substr($0, match($0, /[`~]/), 3)              # only the marker that opened a block closes it
      if (fence == "") fence = m; else if (fence == m) fence = ""
      next
    }
    !kit && fence == "" && /^#+ / && tolower($0) ~ /(^|[^a-z])lanes?([^a-z]|$)/ { found = 1 }
    END { exit !found }
  ' "$1"
}

# Ensure CLAUDE.md has `@AGENTS.md` as its first line, then the workflow, then the notes -
# two managed blocks. Merge (non-destructive): a pre-existing user file is backed up
# once, the import is prepended, and the blocks are upserted below what is there.
ensure_claude_md() {
  local f="$1"
  # A symlink to AGENTS.md is the documented alternative to the import. Writing our
  # block "into CLAUDE.md" would then land in AGENTS.md itself, so leave it be.
  if [ -L "$f" ]; then
    log_info "CLAUDE.md is a symlink - left as it is."
    return 0
  fi
  # Snapshot a genuine pre-existing (non-kit) CLAUDE.md once — even if it already
  # starts with @AGENTS.md — so uninstall restores it instead of deleting it.
  if [ -f "$f" ] && ! _kit_owns "CLAUDE.md"; then backup_once "$f"; fi
  if _removed_by_you "CLAUDE.md"; then return 0; fi
  if [ ! -f "$f" ]; then
    printf '@AGENTS.md\n' > "$f"
  elif ! head -n1 "$f" | grep -qxF '@AGENTS.md'; then
    local tmp; tmp="$(mktemp)"
    printf '@AGENTS.md\n\n' > "$tmp"
    cat "$f" >> "$tmp"
    put_file "$tmp" "$f"
  fi
  # The workflow: how work is done here, lane by lane. The kit's block is refreshed where
  # it already is. Where it is not, a CLAUDE.md that describes its own lanes keeps them
  # and gets no second workflow; to use your own instead of the kit's, delete the block.
  if ! grep -qF 'ai-dev-kit:claude-workflow' "$f" && _has_own_workflow "$f"; then
    log_info "CLAUDE.md describes its own lanes - the kit's workflow is not added."
  else
    # The first time, lift the notes block so that the workflow lands above it.
    grep -qF 'ai-dev-kit:claude-workflow' "$f" || remove_block "$f" "claude-notes" "<!--" "-->"
    _filter_graphify < "$ADK_ROOT/templates/claude/CLAUDE.workflow.md.tmpl" \
      | upsert_block "$f" "claude-workflow" "<!--" "-->"
    if ! grep -q '^### Risk areas' "$TARGET_DIR/AGENTS.md" 2>/dev/null; then
      log_warn "AGENTS.md has no \"Contracts\", \"Risk areas\" and \"Hardware safety\" sections, which the workflow in CLAUDE.md refers to. Run /fill-agents: it adds them."
    fi
  fi
  _filter_graphify < "$ADK_ROOT/templates/claude/CLAUDE.notes.md.tmpl" \
    | upsert_block "$f" "claude-notes" "<!--" "-->"
  record_manifest "CLAUDE.md"
}

scaffold_project() {
  log_step "Scaffolding shared files into $TARGET_DIR"
  local KIT="$ADK_ROOT"
  : "${PROJECT_NAME:=$(basename "$TARGET_DIR")}"
  : "${ADK_DATE:=$(date +%Y-%m-%d)}"
  : "${ON_CONFLICT:=prompt}"
  : "${ADK_DEFAULT_BRANCH:=$(_default_branch)}"
  ADK_AGENTS="${EN_CLAUDE:+claude,}${EN_CODEX:+codex,}${EN_COPILOT:+copilot,}"; ADK_AGENTS="${ADK_AGENTS%,}"
  export PROJECT_NAME ADK_DATE ON_CONFLICT ADK_DEFAULT_BRANCH ADK_AGENTS

  _load_prior_manifest
  resolve_graphify
  resolve_local_mode
  openspec_use_project_version      # before the CI check is rendered (also without an OpenSpec step)
  # Build the manifest in a temp file; it's moved into place only after a clean run
  # (step 7), so a mid-run abort leaves no partial manifest for uninstall to trust.
  # No EXIT trap cleans it up: with one set, bash 3.2 (macOS /bin/bash) exits 0 from an
  # unbound-variable abort, and a run that died half-way must not look like a success.
  ADK_MANIFEST="$(mktemp)"; export ADK_MANIFEST

  # 1. AGENTS.md - single source of truth (incl. Standards). Never clobber an existing one.
  if _removed_by_you "AGENTS.md"; then
    :
  elif [ ! -f "$TARGET_DIR/AGENTS.md" ]; then
    _render "$KIT/templates/AGENTS.md.tmpl" "$TARGET_DIR/AGENTS.md"
    record_manifest "AGENTS.md"
    log_success "AGENTS.md created - fill in the {{...}} placeholders (/fill-agents does it from the code)."
  else
    log_info "AGENTS.md already exists - left untouched (it is your source of truth)."
    _kit_owns "AGENTS.md" && keep_manifest "AGENTS.md"     # same manifest position on every run
  fi

  # 2. Claude Code. settings.json is never replaced: a new one is created, an existing
  #    one - the kit's from an earlier run, or yours - gets the kit's keys merged in.
  if [ -n "${EN_CLAUDE:-}" ]; then
    scaffold_claude_settings
    ensure_claude_md "$TARGET_DIR/CLAUDE.md"
    log_success "Claude Code -> CLAUDE.md (@AGENTS.md import) + .claude/settings.json (ponytail off by default${CLAUDE_MODEL:+; model=$CLAUDE_MODEL})"
  fi

  # 3. Codex
  if [ -n "${EN_CODEX:-}" ]; then
    local cc=".codex/config.toml"
    if [ -f "$TARGET_DIR/$cc" ] && _kit_owns "$cc"; then
      _refresh_owned "$cc" _refresh_codex_model
    elif _removed_by_you "$cc"; then
      :
    elif [ -z "${CODEX_MODEL:-}" ]; then
      :     # update.sh names no model: a config.toml that is not there is setup.sh's to write
    elif should_write "$TARGET_DIR/$cc" "$cc"; then
      render_template "$KIT/templates/codex/config.toml.tmpl" "$TARGET_DIR/$cc"
      record_manifest "$cc"
    fi
    log_success "Codex -> .codex/config.toml${CODEX_MODEL:+ (model=$CODEX_MODEL)}. Reads AGENTS.md natively."
  fi

  # 4. Copilot
  if [ -n "${EN_COPILOT:-}" ]; then
    if should_write "$TARGET_DIR/.github/copilot-instructions.md" ".github/copilot-instructions.md"; then
      render_template "$KIT/templates/copilot/copilot-instructions.md.tmpl" "$TARGET_DIR/.github/copilot-instructions.md"
      record_manifest ".github/copilot-instructions.md"
    fi
    # The setup-steps workflow is yours to edit (its TODO is your toolchain), so one
    # from an earlier run is never re-rendered.
    local css=".github/workflows/copilot-setup-steps.yml"
    if [ -f "$TARGET_DIR/$css" ] && _kit_owns "$css"; then
      keep_manifest "$css"
    elif should_write "$TARGET_DIR/$css" "$css"; then
      render_template "$KIT/templates/copilot/copilot-setup-steps.yml.tmpl" "$TARGET_DIR/$css"
      record_manifest "$css"
    fi
    log_success "Copilot -> .github/copilot-instructions.md + workflows/copilot-setup-steps.yml"
  fi

  # 5. Reusable commands (native slash commands per enabled tool) + guides
  scaffold_commands
  scaffold_docs
  # 5b. OpenSpec rules + CI check (when the kit initialized OpenSpec here)
  scaffold_openspec
  _check_openspec_pins

  # 6. Optional Claude hooks, gated by WANT_* flags
  scaffold_extras

  # 6b. Keep ownership of files an earlier run created and this run didn't rewrite (an
  #     extra that wasn't re-requested, an agent that was dropped, an `openspec init`
  #     that failed this time) - otherwise uninstall could no longer find them.
  local prior_rel
  while IFS= read -r prior_rel; do
    if [ -n "$prior_rel" ] && [ -e "$TARGET_DIR/$prior_rel" ]; then keep_manifest "$prior_rel"; fi
  done <<< "$_PRIOR_MANIFEST"

  # 7. .gitignore (managed block; honors --gitignore local mode) + kit config
  config_step
  gitignore_step
  # Atomically publish the manifest now that scaffolding fully succeeded.
  mv -f "$ADK_MANIFEST" "$TARGET_DIR/.ai-dev-kit-manifest"; ADK_MANIFEST=""
  return 0
}
