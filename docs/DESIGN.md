# ai-dev-kit — design

## Goal
One repo, cloned or `curl`-bootstrapped into any project, that wires it for
AI-assisted development across **Claude Code** (Claude), **OpenAI Codex** (GPT),
and the **GitHub Copilot** cloud agent (any model) — from a single set of shared,
committed files — and gives it one working process: four lanes, one job per tool.

## Principles
1. **One source of truth.** Project rules live once in `AGENTS.md` and reach all three
   agents (see `single-source-of-truth.md`). The working process is written once too:
   in full in `CLAUDE.md`, which names Claude Code plugins, and in plain steps in
   `AGENTS.md` for agents that cannot run them.
2. **Each tool has one job.** OpenSpec keeps the main spec and stores each large change.
   Superpowers designs, plans, implements and reviews. ponytail reviews for
   over-engineering and is otherwise off. `/security-review` reviews security. graphify,
   when enabled, is for code search. No tool does another's job: OpenSpec writes no
   design, Superpowers keeps no documents outside the change folder.
3. **Route by size and risk.** Small work is plain agent work; medium adds a short design
   and reviews; large runs the full pipeline; an experiment never merges. Risk adds
   reviews, not process. The agent names the lane in one line and proceeds.
4. **A run on a project that has it changes nothing.** The workflow text is identical in
   every project, the managed blocks are byte-stable, and a file the kit did not write
   — or wrote and you then edited — is kept. See "Ownership" below.
5. **Idempotent + reversible.** Managed marker blocks (`ai-dev-kit:<id>`) preserve
   surrounding edits; `--on-conflict=backup` copies a replaced file to `*.adk-bak`;
   `--dry-run` previews. What a project enabled (graphify, hooks, `--gitignore`) stays
   enabled on later runs. `uninstall.sh` removes what the kit created and you left alone,
   restores backed-up originals and leaves everything else.
6. **Deterministic checks over instructions.** The workflow is enforced by `CLAUDE.md`
   plus one CI job (`openspec validate --all --strict`); there are no process hooks.
7. **No invented config.** We only write files each tool actually reads. Where a
   tool has no file (e.g. Copilot's model picker), we print guidance instead.

## Pipeline (`setup.sh`)
detect OS/arch/pkg-mgr → choose agents → ask about `.gitignore` mode and extras → verify
selected agent CLIs are present (assumed installed) → install Superpowers and ponytail
through each agent's plugin CLI (an installed ponytail is updated) → install the OpenSpec
CLI at the pinned version and run `openspec init --tools none` → install graphify + build
graph (only with `--with-graphify`) → scaffold → print summary. A tool that fails to
install is reported and skipped; setup always finishes. The step-by-step version is in
`setup-from-zero.md`.

`update.sh` brings the installed tools up to date (OpenSpec to the pinned version, never
"latest"), cleans up what older kit versions left, and — in a project that has a manifest
— runs the same scaffolding step for the agents the manifest shows.

## Ownership: what the kit may rewrite
The manifest (`.ai-dev-kit-manifest`) lists the paths the kit created.
`.ai-dev-kit-config` keeps a checksum of each as the kit last wrote it. Both are
gitignored. `should_write` in `lib/scaffold.sh` is the one gate:

| The file | On a run | On uninstall |
|---|---|---|
| does not exist | written, recorded | — |
| is in the manifest and still matches its checksum | refreshed | removed |
| is in the manifest, changed since | yours: kept (replace with `--on-conflict`) | kept |
| is not in the manifest | yours: `--yes` keeps it; interactive asks; `--on-conflict=backup\|overwrite` replaces it | untouched, or restored from `*.adk-bak` |

A project set up before checksums existed has none. For the paths this version replaces
or retires (the two guides, the CI check, the process hooks) `lib/legacy-sums.txt` lists
the checksum of every version ever published, so an untouched file is recognised and an
edited one is kept. For other paths such a file counts as untouched, as it always did.

Four kinds of file never go through that gate:

- **Merge targets** — `CLAUDE.md` (the `@AGENTS.md` line and two managed blocks),
  `.gitignore` (one block), `.claude/settings.json` (one key, via
  `lib/settings_merge.py`). The kit adds its part and leaves yours; uninstall takes its
  part out again. A `CLAUDE.md` with its own heading about lanes gets no workflow block.
- **Written once** — `AGENTS.md`, `docs/roadmap.md`, `docs/decisions/DECISIONS.md`,
  `copilot-setup-steps.yml`: created when absent, never rewritten.
- **`openspec/`** — yours. The kit writes `config.yaml` only into a folder `openspec init`
  has just created, and records nothing under `openspec/` in the manifest.
- **`.codex/config.toml`** — only its two model lines are refreshed.

## Layout
```
setup.sh / bootstrap.sh        entry points (configure a project)
update.sh                      update the installed tools, refresh the kit's files, clean up
uninstall.sh                   reverse setup for a project (restore/remove)
lib/*.sh                       helpers + per-agent configure modules + scaffolding
  commands.sh                  the shared command list (used by scaffold + uninstall)
  install_openspec.sh          the pinned OpenSpec version; CLI install; `openspec init`
  install_ponytail.sh          ponytail via the agents' plugin CLIs (default)
  install_graphify.sh          graphify install + graph build (--with-graphify)
  scaffold.sh                  everything written into the project; ownership rules
  settings_merge.py            add/remove the kit's keys in .claude/settings.json
  hooks_merge.py               merge the Claude guardrail hooks into settings.json (opt-in)
  legacy-sums.txt              checksums of files older kit versions wrote
  mcp_upsert.py                legacy-only: removes old kit MCP entries on update/uninstall
templates/                     files rendered into the target project
  AGENTS.md.tmpl               the source of truth: Standards, the lanes in short, placeholders
  claude/CLAUDE.workflow.md.tmpl   the full workflow (a managed block in CLAUDE.md)
  claude/ codex/ copilot/      per-agent config templates
  claude/hooks/*.py            guardrail hook scripts
  commands/                    reusable command bodies → native slash commands per tool
  docs/                        the two guides, the roadmap and decision-log skeletons
  github/                      the OpenSpec CI check, the PR template
  openspec/config.yaml         the workflow's rules for OpenSpec
tests/                         lifecycle.sh (setup/update/uninstall, external CLIs stubbed),
                               hooks.sh (the guardrail hooks), drift.sh (template guards),
                               fixtures/ (files as an older kit wrote them)
docs/                          setup-from-zero guide, this design, the SoT matrix, the
                               tool catalog, the manual test plan
examples/filled/               a filled-in AGENTS.md (kept in the template's shape by drift.sh)
```

Optional extras (graphify, Claude guardrail hooks) are opt-in via `--with-*` flags /
prompt and reversible via `uninstall.sh`. Project-level choices land in
`.ai-dev-kit-config` (e.g. `GRAPHIFY=1`) so `update.sh`/`uninstall.sh` know what this
project enabled.

## Token conventions in templates
- `@@VAR@@` — substituted by `setup.sh` (project name, date, the OpenSpec version, the
  default branch, the enabled agents, Codex model and reasoning effort).
- `{{PLACEHOLDER}}` — left intact for the **user** to fill (standards, formats, contracts,
  risk areas, hardware safety).
- `<!-- adk:graphify -->` … `<!-- /adk:graphify -->` — lines kept only with graphify.

## Requirements coverage
| Req | Where |
|---|---|
| 1. A workflow every session follows | `templates/claude/CLAUDE.workflow.md.tmpl` (full), `templates/AGENTS.md.tmpl` → Development workflow (plain steps) |
| 2. Main spec + a record of large changes | `lib/install_openspec.sh`, `templates/openspec/config.yaml`, the CI check |
| 3. Design, plan, implementation, review | Superpowers, installed by `configure_*.sh` |
| 4. Over-engineering and security reviews | ponytail (`lib/install_ponytail.sh`, off by default in `.claude/settings.json`); `/security-review`, `/security-audit` |
| 5. Standards (code/commit/PR/tools/tests/device) | `AGENTS.md` → **Standards** section |
| 6. In-depth testing & repeatable tasks | `/deep-test`, `/repeatable-task` (`templates/commands/`) |
| 7. PR review/re-review/report/fix/description | `/pr-review` (`templates/commands/pr-review.md`) |
| 8. Progress report | `/progress-report` (`templates/commands/progress-report.md`) |

## Facts the kit depends on
The kit drives other tools' CLIs, and those change. What it relies on, as of December 2026:

| Tool | Relied on | Where |
|---|---|---|
| Claude Code | `claude plugin marketplace add`, `plugin install`, `plugin update`, `plugin list` run headlessly. `env` in a project's `.claude/settings.json` is passed to plugin hooks: no script can check that, only a restarted session (no "PONYTAIL MODE ACTIVE" banner) | `configure_claude.sh`, `install_ponytail.sh`, `update.sh`, `settings_merge.py` |
| OpenSpec 2.1.0 | `init --tools none` creates `openspec/` only, never prompts, and keeps an existing `config.yaml`; a change with `design.md`, a delta and `tasks.md` (no `proposal.md`) validates with `--strict` and archives; a delta that creates a capability needs a `## Purpose` of 50+ characters or the archived spec fails `--strict`; the standalone installer takes `OPENSPEC_VERSION`; the npm package needs Node 22.20+ | `install_openspec.sh`, `templates/claude/CLAUDE.workflow.md.tmpl`, `templates/github/openspec-validate.yml.tmpl` |
| ponytail | Its session-start hook reads `PONYTAIL_DEFAULT_MODE`; with `off` it prints no banner and clears the mode (run directly against 5.3.3). From 4.10.3 the mode is kept per project. Codex installs with `codex plugin add` | `templates/claude/settings.json.tmpl`, `install_ponytail.sh` |
| Superpowers | The skill names the workflow uses: `brainstorming`, `writing-plans`, `test-driven-development`, `subagent-driven-development`, `verification-before-completion`, `requesting-code-review`, `finishing-a-development-branch` | `templates/claude/CLAUDE.workflow.md.tmpl` |
| graphify | PyPI name `graphifyy`; `graphify update .` is offline and writes no graph for a project without code | `install_graphify.sh` |

`tests/lifecycle.sh` pins the kit's side of each (which command, which flags, no
terminal). When a tool changes its CLI, the fix belongs in the one file named above.

## Known constraints
- macOS + Linux (bash). Windows would need WSL or a Node port of `setup.sh`.
- The lanes are instructions, not enforcement: an agent that ignores `CLAUDE.md` is not
  stopped by anything but the CI check on `openspec/`.
- The full workflow names Claude Code plugins. Codex and Copilot get the same lanes in
  plain steps and no plugin-backed reviews (`/security-audit` stands in for
  `/security-review`).
- One OpenSpec version per kit: a project whose CI check pins another version needs
  `--openspec-version=` on every run, or a bump of its pin.
- Codex project config loads only after you "trust" the project.
- Copilot model availability is plan/admin-gated.
- (With `--with-graphify`) the rich graphify build is agent-orchestrated (`/graphify .`); the headless
  `graphify update .` (deterministic AST, no API key) is used for unattended setup.
- Slash commands per tool: Claude `.claude/commands/*.md` (project) and Copilot
  `.github/prompts/*.prompt.md` (project, **IDE chat only** — the Copilot cloud agent
  ignores prompt files and follows `AGENTS.md`). Codex prompts are **user-global**
  (`~/.codex/prompts/`, no project scope), invoked `/prompts:<name>`, and need a
  restart; Codex is migrating prompts → skills.
