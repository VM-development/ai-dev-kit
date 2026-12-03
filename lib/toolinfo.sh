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
      _ti "dev methodology - makes the agent brainstorm -> plan -> TDD -> review, not dump code" \
          "per-user Claude plugin (no project files); '/reload-plugins' or restart to activate" \
          "just ask for a feature; it clarifies + plans + writes tests first" ;;
    ponytail)
      _ti "minimal-code skill - laziest solution that works: YAGNI, stdlib/native first" \
          "per-user plugin, installed through each agent's plugin CLI; restart the agent to activate" \
          "automatic on coding tasks; /ponytail-review a diff; /ponytail-audit the repo; /ponytail off" ;;
    openspec)
      _ti "spec layer - change proposals with specs/design/tasks, validated + archived on disk" \
          "openspec/ in the project + skills in .agents/skills/ (Claude links in .claude/skills/)" \
          "/openspec-explore to think it through; /openspec-propose \"<feature>\" -> review -> /openspec-apply-change -> /openspec-archive-change (Codex: \$openspec-...)" ;;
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
          "/verify-feature after coding - /security-audit (no API key) - /pr-review <PR#>; guide: docs/guides/develop-a-feature.md" ;;
    process-hooks)
      _ti "process enforcement (Claude only) - rules, not advice" \
          ".claude/hooks/process-gate.py (PreToolUse: no prod edits while the branch's OpenSpec change lacks APPROVED.md) + process-stop.py (Stop: no ending on a red build)" \
          "automatic on branches with an openspec/changes/<branch>/ folder; inert elsewhere; escape hatch: ADK_PROCESS_OFF=1" ;;
  esac
}
