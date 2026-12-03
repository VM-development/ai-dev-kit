# lib/toolinfo.sh - short "what / config / use" blurbs printed as each tool is set up,
# so the setup output documents what you just enabled. Respects --quiet (log_dim).
# shellcheck shell=bash
[ -n "${_ADK_TOOLINFO_SOURCED:-}" ] && return 0
_ADK_TOOLINFO_SOURCED=1

_ti() {  # <what> <config/data> <common use>
  log_dim "what:   $1"
  log_dim "config: $2"
  log_dim "use:    $3"
}

# tool_info <key> : print the blurb for a tool (no-op for unknown keys).
tool_info() {
  case "$1" in
    superpowers)
      _ti "design, plan, implementation and code review - the steps of the medium and large lanes" \
          "per-user Claude plugin (no project files); '/reload-plugins' or restart to activate" \
          "nothing to type: CLAUDE.md names the skill for each step of a lane" ;;
    ponytail)
      _ti "over-engineering review - what in a diff can be deleted or made simpler" \
          "per-user plugin; its always-on mode is off here (env.PONYTAIL_DEFAULT_MODE in .claude/settings.json)" \
          "/ponytail-review on a diff - /ponytail-audit for the whole repo - /ponytail to turn the mode on for yourself" ;;
    openspec)
      _ti "the main spec (what the system does today) + a record of each large change" \
          "openspec/specs/ + openspec/changes/<id>/ in the project; the CLI only, at the version the CI check pins" \
          "openspec new change <id> -> design.md, spec delta, tasks.md -> openspec validate <id> --strict -> openspec archive <id> --yes" ;;
    graphify)
      _ti "code knowledge graph - semantic recall over THIS repo (query / path / explain)" \
          "graph in graphify-out/ (gitignored); rebuild after edits: 'graphify update .'" \
          "graphify query \"how does X work\"  - orient before editing, cheaper than grep" ;;
    hooks)
      _ti "deterministic guardrails (Claude only) - block secret-file reads / dangerous shell commands" \
          ".claude/hooks/*.py + a PreToolUse 'hooks' block in .claude/settings.json" \
          "automatic - e.g. reading .env or 'rm -rf /' is denied with a message" ;;
    commands)
      _ti "reusable slash commands - reviews, tests, reports, AGENTS.md upkeep" \
          ".claude/commands/ (Claude) - ~/.codex/prompts/ (Codex, /prompts:NAME) - .github/prompts/ (Copilot IDE chat)" \
          "/fill-agents first - /pr-review <PR#> - /security-audit - /verify-feature as an optional deeper pass; guide: docs/guides/develop-a-feature.md" ;;
  esac
}
