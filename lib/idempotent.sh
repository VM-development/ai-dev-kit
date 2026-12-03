# lib/idempotent.sh - safe, re-runnable file operations.
# shellcheck shell=bash
[ -n "${_ADK_IDEMP_SOURCED:-}" ] && return 0
_ADK_IDEMP_SOURCED=1

# put_file <tmp> <dest> : give <dest> the content of <tmp>, then drop <tmp>.
#   Written through the destination rather than moved over it: `mktemp` files are 0600,
#   and a plain mv would leave your .gitignore or CLAUDE.md readable by you alone. A file
#   that already exists keeps its permissions; a new one gets the usual umask default.
put_file() {
  cat "$1" > "$2" && rm -f "$1"
}

# file_sum <file> : checksum of a file's content ("<crc>:<size>"), as recorded in
#   .ai-dev-kit-config. It tells a file the kit wrote from one changed since.
file_sum() {
  cksum < "$1" | tr ' ' :
}

# kit_wrote <file> <rel> [recorded] : is <file> exactly what a kit run wrote there?
#   <recorded> holds this project's "sum <cksum> <path>" lines (.ai-dev-kit-config).
#   0  yes     - it matches its recorded checksum or, with none recorded, one that a
#                published kit version wrote (lib/legacy-sums.txt)
#   1  no      - a checksum is known for this path and the file does not match: it was
#                changed, or it was never the kit's
#   2  unknown - nothing is known for this path: an older kit rendered it with the
#                project's own values (AGENTS.md, config.toml), so nobody can tell
#   Callers refresh or remove a file only on 0. (Kit paths contain no spaces.)
kit_wrote() {
  local mine known
  mine="sum $(file_sum "$1") $2"
  for known in "${3:-}" "$(grep '^sum ' "$ADK_ROOT/lib/legacy-sums.txt" 2>/dev/null || true)"; do
    case $'\n'"$known"$'\n' in
      *$'\n'"$mine"$'\n'*) return 0 ;;
      *" $2"$'\n'*) return 1 ;;
    esac
  done
  return 2
}

# backup_once <file> : copy <file> to <file>.adk-bak the first time we touch it.
backup_once() {
  local f="$1"
  [ -f "$f" ] || return 0
  [ -f "$f.adk-bak" ] && return 0
  cp "$f" "$f.adk-bak"
}

# ensure_line_in_file <file> <line> : append <line> unless an exact match exists.
ensure_line_in_file() {
  local file="$1" line="$2"
  mkdir -p "$(dirname "$file")"
  touch "$file"
  grep -qxF -- "$line" "$file" 2>/dev/null && return 0
  printf '%s\n' "$line" >> "$file"
}

# render_template <src> <dest>
#   Copies <src> to <dest>, substituting @@VAR@@ tokens from a fixed allow-list of
#   environment variables. User-facing {{PLACEHOLDERS}} are deliberately left intact.
#   Existing <dest> is overwritten (callers gate writes + handle conflict backups).
render_template() {
  local src="$1" dest="$2" tmp v val esc
  [ -f "$src" ] || { log_warn "template missing: $src"; return 1; }
  tmp="$(mktemp)"
  trap 'rm -f "$tmp" "$tmp.new"' RETURN
  cp "$src" "$tmp"
  for v in PROJECT_NAME CODEX_MODEL CODEX_REASONING ADK_DATE \
           ADK_OPENSPEC_VERSION ADK_DEFAULT_BRANCH ADK_AGENTS; do
    val="${!v:-}"
    # Escape chars that are special on the replacement side of sed s|...|...|
    esc="$(printf '%s' "$val" | sed -e 's/[\\&|]/\\&/g')"
    sed "s|@@${v}@@|${esc}|g" "$tmp" > "$tmp.new" && mv "$tmp.new" "$tmp"
  done
  mkdir -p "$(dirname "$dest")"
  put_file "$tmp" "$dest"
  trap - RETURN
}

# upsert_block <file> <id> [open_comment] [close_comment]   (block body read from stdin)
#   Inserts or replaces a marker-delimited block so re-runs only touch our content
#   and leave the user's surrounding edits alone.
#   Defaults to shell-style markers (open="#", no close). For Markdown pass "<!--" "-->".
upsert_block() {
  local file="$1" id="$2" open="${3:-#}" close="${4:-}"
  local cfile tmp begin end
  cfile="$(mktemp)"; cat > "$cfile"
  trap 'rm -f "$cfile" "${tmp:-}"' RETURN
  if [ -n "$close" ]; then
    begin="$open >>> ai-dev-kit:$id >>> $close"
    end="$open <<< ai-dev-kit:$id <<< $close"
  else
    begin="$open >>> ai-dev-kit:$id >>>"
    end="$open <<< ai-dev-kit:$id <<<"
  fi
  mkdir -p "$(dirname "$file")"; touch "$file"
  tmp="$(mktemp)"
  if grep -qF -- "$begin" "$file"; then
    awk -v b="$begin" -v e="$end" -v cf="$cfile" '
      { if ($0==b) { print; while ((getline l < cf) > 0) print l; close(cf); inb=1; next }
        if ($0==e) { inb=0; print; next }
        if (!inb) print }
    ' "$file" > "$tmp"
  else
    cat "$file" > "$tmp"
    [ -s "$tmp" ] && [ -n "$(tail -c1 "$tmp")" ] && printf '\n' >> "$tmp"
    printf '%s\n' "$begin" >> "$tmp"
    cat "$cfile" >> "$tmp"
    printf '%s\n' "$end" >> "$tmp"
  fi
  put_file "$tmp" "$file"
  rm -f "$cfile"
  trap - RETURN
}

# remove_block <file> <id> [open_comment] [close_comment]
#   Delete a marker-delimited block (and its markers) written by upsert_block.
#   No-op if the file or block is absent.
remove_block() {
  local file="$1" id="$2" open="${3:-#}" close="${4:-}" begin end tmp
  [ -f "$file" ] || return 0
  if [ -n "$close" ]; then
    begin="$open >>> ai-dev-kit:$id >>> $close"
    end="$open <<< ai-dev-kit:$id <<< $close"
  else
    begin="$open >>> ai-dev-kit:$id >>>"
    end="$open <<< ai-dev-kit:$id <<<"
  fi
  grep -qF -- "$begin" "$file" || return 0
  tmp="$(mktemp)"
  awk -v b="$begin" -v e="$end" '
    $0==b {inb=1; next}
    $0==e {inb=0; next}
    !inb {print}
  ' "$file" > "$tmp"
  put_file "$tmp" "$file"
}
