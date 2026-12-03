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
One question decides it, for setup, update and uninstall alike — `kit_wrote` in
`lib/idempotent.sh`: **is this file exactly what a kit run wrote?**

| Answer | When | On a run | On uninstall |
|---|---|---|---|
| yes | The file matches the checksum recorded for it (`sum` lines in `.ai-dev-kit-config`), or — with none recorded — one of the checksums in `lib/legacy-sums.txt` | refreshed | removed, or replaced by its `*.adk-bak` |
| no | A checksum is known for that path and the file does not match: you changed it, or it was never the kit's | yours: kept | kept |
| unknown | Nothing is known for that path: an older kit rendered it with the project's own values (`AGENTS.md`, `config.toml`) | yours: kept | kept, with a note |

`lib/legacy-sums.txt` lists every file that every published commit up to `895176b`
wrote — 128 checksums for 55 paths — so a project from an older kit, which has no
recorded checksums, is upgraded correctly: its untouched files are recognised (with or
without that kit's manifest, in any clone) and its edited ones are kept. The list is
closed; later versions record checksums per project.

The manifest (`.ai-dev-kit-manifest`) lists the paths the kit created. It is what
uninstall walks and what `--gitignore` mode ignores; a file you changed keeps its line
and its place. "Yours" on a run means the conflict policy applies: `--yes` keeps the
file, an interactive run asks about a file the kit never wrote, and
`--on-conflict=backup` or `overwrite` replaces it. A backup is made once and never
overwritten: with one in place the file is kept. Both files are gitignored.

`update.sh` runs the same scaffolding step with one difference: a path the manifest lists
that is gone was removed by you, and stays removed. `setup.sh` recreates it. The file's
checksum line is carried along, so a file that is only absent for now (another branch is
checked out) is still the kit's when it is back. What the kit has retired — old
commands, the critic agents, `docs/delivery-process.md` — goes through the same gate:
removed while it is exactly what a kit wrote (a backup of yours beside it comes back in
its place), kept once you edited it or when it is a file of your own under that name.

Five kinds of file never go through that gate:

- **Merge targets** — `CLAUDE.md` (the `@AGENTS.md` line and two managed blocks),
  `.gitignore` (one block), `.claude/settings.json` (one key, and a model only with
  `--claude-model`, via `lib/settings_merge.py`). The kit adds its part and leaves yours;
  uninstall takes its part out again. The workflow block is added unless `CLAUDE.md`
  already has a heading of its own about lanes; once added it is refreshed in place.
- **Written once** — `AGENTS.md`, `docs/roadmap.md`, `docs/decisions/DECISIONS.md`,
  `copilot-setup-steps.yml`: created when absent, never rewritten.
- **`openspec/`** — yours. The kit writes `config.yaml` only into a folder `openspec init`
  has just created, and records nothing under `openspec/` in the manifest.
- **`.codex/config.toml`** — only its two model lines are refreshed, and only by
  `setup.sh`.
- **`~/.codex/prompts/*.md`** — outside the project and shared by every project, so
  there is no manifest and no checksum for them. A prompt is the kit's while it carries
  the line `<!-- ai-dev-kit:command -->`: rewritten on every run, removed by uninstall.
  Without that line it is yours: kept, replaced only on `--on-conflict` (`backup` keeps
  one copy, once), and uninstall puts no backup over it. `CODEX_PROMPTS=` in
  `.ai-dev-kit-config` names the commands the last run handled, so `update.sh` leaves a
  prompt you deleted deleted and still writes the prompt of a command added since.

The guardrail hooks are two things. The two scripts are ordinary kit files: once
`--with-hooks` has installed them they go through the gate above on every run and on
`update.sh`, flag or no flag. Their entries in `.claude/settings.json` are written only
with the flag and are recognised by the names of the kit's four scripts (two guards,
two retired), so a hook of your own - also one kept in `.claude/hooks/` - is never
taken for the kit's.

Two values in the CI check are the project's and stick across runs: the OpenSpec version
(a run without `--openspec-version` follows the one the check names) and the push branch
(the one the check names, else `origin/HEAD`, else `main`/`master`, else the only branch
there is; never the branch that happens to be checked out). An older kit's untouched
check is not asked for the branch: that kit wrote `main` into every project. A run warns
when the CI check or `copilot-setup-steps.yml` installs another OpenSpec version than
the project's: the kit rewrites neither once it is yours.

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
  legacy-sums.txt              checksums of every file a published kit version wrote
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
                               fixtures/ (a project as an older kit left it)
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
- The default branch is guessed when git does not know it (no `origin/HEAD`, no `main` or
  `master`, several branches): the CI check then names `main`, and you correct the file.
- The lists in `lib/legacy-sums.txt` cover what published commits wrote. A project set up
  from an unpublished kit commit is treated as edited throughout: nothing is replaced.
- Codex project config loads only after you "trust" the project.
- Copilot model availability is plan/admin-gated.
- (With `--with-graphify`) the rich graphify build is agent-orchestrated (`/graphify .`); the headless
  `graphify update .` (deterministic AST, no API key) is used for unattended setup.
- Slash commands per tool: Claude `.claude/commands/*.md` (project) and Copilot
  `.github/prompts/*.prompt.md` (project, **IDE chat only** — the Copilot cloud agent
  ignores prompt files and follows `AGENTS.md`). Codex prompts are **user-global**
  (`~/.codex/prompts/`, no project scope), invoked `/prompts:<name>`, and need a
  restart; Codex is migrating prompts → skills.
