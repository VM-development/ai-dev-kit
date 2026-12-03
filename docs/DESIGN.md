# ai-dev-kit — design

## Goal
One repo, cloned or `curl`-bootstrapped into any project, that wires it for
AI-assisted development across **Claude Code** (Claude), **OpenAI Codex** (GPT),
and the **GitHub Copilot** cloud agent (any model) — from a single set of shared,
committed files.

## Principles
1. **One source of truth.** Instructions live once in `AGENTS.md` and propagate to
   all three agents (see `single-source-of-truth.md`). No manual duplication.
2. **Idempotent + reversible.** Re-running updates only the kit's own files (tracked
   in `.ai-dev-kit-manifest`); a pre-existing user file is handled per `--on-conflict`
   (prompt/backup/skip/overwrite). Managed marker blocks (`ai-dev-kit:<id>`) preserve
   surrounding edits; backups go to `*.adk-bak`; `--dry-run` previews. Files the user is
   expected to edit are never re-rendered: `AGENTS.md` and `copilot-setup-steps.yml` are
   left alone, and in `.claude/settings.json` / `.codex/config.toml` only the model lines
   are refreshed. What a project enabled (graphify, hooks) stays enabled on later runs.
   `uninstall.sh` removes what the kit created and restores backed-up originals; it does
   not take what was there before (OpenSpec skills the project already had, a graph).
3. **Explicit separation.** Shared/committed (repo files) vs. user-owned
   (`AGENTS.md`, incl. its Standards section) vs. generated/gitignored
   (`.ai-dev-kit-manifest`, `.ai-dev-kit-config`, and `graphify-out/` when enabled).
4. **No invented config.** We only write files each tool actually reads. Where a
   tool has no file (e.g. Copilot's model picker), we print guidance instead.

## Pipeline (`setup.sh`)
detect OS/arch/pkg-mgr → choose agents + models → ask about Superpowers, `.gitignore`
mode and extras → verify selected agent CLIs are present (assumed installed) → install
Superpowers (if chosen) and ponytail through each agent's plugin CLI → install the
OpenSpec CLI and run `openspec init --tools <enabled>` with the skills kept in the repo
→ install graphify + build graph (only with `--with-graphify`) → scaffold config + slash
commands + guides → print summary. A tool that fails to install is reported and skipped;
setup always finishes. The step-by-step version is in `setup-from-zero.md`.

## Layout
```
setup.sh / bootstrap.sh        entry points (configure a project)
update.sh                      upgrade the installed tools + clean up legacy kit files
uninstall.sh                   reverse setup for a project (restore/remove)
lib/*.sh                       helpers + per-agent configure modules + scaffolding
  commands.sh                  the shared command list (used by scaffold + uninstall)
  install_openspec.sh          OpenSpec CLI install + project-scope `openspec init` (default)
  install_ponytail.sh          ponytail via the agents' plugin CLIs (default)
  install_graphify.sh          graphify install + graph build (--with-graphify)
  hooks_merge.py               merge Claude guardrail/process hooks into settings.json (opt-in)
  mcp_upsert.py                legacy-only: removes old kit MCP entries on update/uninstall
templates/                     files rendered into the target project
  AGENTS.md.tmpl               the source of truth, incl. Standards + workflow routing
  claude/ codex/ copilot/      per-agent config templates
  claude/hooks/*.py            guardrail + process (OpenSpec approval) hook scripts
  commands/                    reusable command bodies → native slash commands per tool
  docs/guides/                 develop-a-feature / test-a-feature guides
  github/                      openspec-validate.yml CI check
tests/                         lifecycle.sh (setup/update/uninstall, external CLIs stubbed),
                               hooks.sh (the four Claude hooks), drift.sh (template guards)
docs/                          setup-from-zero guide, this design, the SoT matrix, the
                               tool catalog, the manual test plan
examples/filled/               a filled-in AGENTS.md (kept in the template's shape by drift.sh)
```

Optional extras (graphify, Claude guardrail + process hooks) are opt-in via
`--with-*` flags / prompt and reversible via `uninstall.sh`. Project-level choices
land in `.ai-dev-kit-config` (e.g. `GRAPHIFY=1`) so `update.sh`/`uninstall.sh`
know what this project enabled.

## Token conventions in templates
- `@@VAR@@` — substituted by `setup.sh` (model names, reasoning effort, project name, date).
- `{{PLACEHOLDER}}` — left intact for the **user** to fill (standards, formats).

## Requirements coverage
| Req | Where |
|---|---|
| 1. Latest Superpowers | `configure_*.sh` (prompted install); per-agent steps in `docs/setup-from-zero.md` |
| 2. Spec layer + minimal code | `lib/install_openspec.sh`, `lib/install_ponytail.sh` (graphify optional: `lib/install_graphify.sh`) |
| 3. Standards (code/commit/PR/tools/tests/device) | `AGENTS.md` → **Standards** section |
| 4. In-depth testing & repeatable tasks | `/deep-test`, `/repeatable-task` (`templates/commands/`) |
| 5. PR review/re-review/report/fix/description | `/pr-review` (`templates/commands/pr-review.md`) |
| 6. Progress report | `/progress-report` (`templates/commands/progress-report.md`) |

## Facts the kit depends on
The kit drives other tools' CLIs, and those change. What it relies on, as of November 2026:

| Tool | Relied on | Where |
|---|---|---|
| Claude Code | `claude plugin marketplace add`, `plugin install`, `plugin update`, `plugin list` run headlessly | `configure_claude.sh`, `install_ponytail.sh`, `update.sh` |
| OpenSpec 2.1 | `init --tools <ids>` never prompts; `OPENSPEC_SKILLS_SCOPE=project` keeps skills in the repo (the default became machine-wide); `skillsScope: project` in `openspec/config.yaml` stops `update` asking; `openspec install` is the upgrade only for the standalone binary; npm needs Node 22.20+ | `install_openspec.sh`, `update.sh` |
| ponytail 5 | Codex installs with `codex plugin add` | `install_ponytail.sh` |
| graphify | PyPI name `graphifyy`; `graphify update .` is offline and writes no graph for a project without code | `install_graphify.sh` |

`tests/lifecycle.sh` pins the kit's side of each (which command, which flags, no
terminal). When a tool changes its CLI, the fix belongs in the one file named above.

## Known constraints
- macOS + Linux (bash). Windows would need WSL or a Node port of `setup.sh`.
- Codex project config loads only after you "trust" the project.
- Copilot model availability is plan/admin-gated.
- (With `--with-graphify`) the rich graphify build is agent-orchestrated (`/graphify .`); the headless
  `graphify update .` (deterministic AST, no API key) is used for unattended setup.
- Slash commands per tool: Claude `.claude/commands/*.md` (project) and Copilot
  `.github/prompts/*.prompt.md` (project, **IDE chat only** — the Copilot cloud agent
  ignores prompt files and follows `AGENTS.md`). Codex prompts are **user-global**
  (`~/.codex/prompts/`, no project scope), invoked `/prompts:<name>`, and need a
  restart; Codex is migrating prompts → skills.
