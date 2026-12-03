# ai-dev-kit

One `AGENTS.md` configures **Claude Code** (Claude), **OpenAI Codex** (GPT), and the
**GitHub Copilot** cloud agent for a project — shared standards, native slash commands,
and three default methodology tools: **Superpowers** (workflow), **ponytail** (minimal
code), **OpenSpec** (spec layer). **graphify** (code knowledge graph) is an optional
extra. The agent CLIs you use are assumed already installed (the script verifies them);
it installs the methodology tools.

**Starting a new project?** Follow **[Set up a new project from zero](docs/setup-from-zero.md)**:
prerequisites, what each step does, how to check each tool, and how each tool is used.

## Install

Run **inside the project you want to configure**:

```bash
# Default — Superpowers, ponytail, OpenSpec; prompts you through which agents to enable
curl -fsSL https://raw.githubusercontent.com/sirinsoftware/ai-dev-kit/main/bootstrap.sh | bash

# The same plus graphify (all four tools)
curl -fsSL https://raw.githubusercontent.com/sirinsoftware/ai-dev-kit/main/bootstrap.sh \
  | bash -s -- --with-graphify

# Everything: graphify + Claude guardrail hooks + process hooks
curl -fsSL https://raw.githubusercontent.com/sirinsoftware/ai-dev-kit/main/bootstrap.sh \
  | bash -s -- --with-all-extras
```

No curl? Use `wget -qO-` in place of `curl -fsSL`. Non-interactive: add
`--yes --agents=claude,codex,copilot` after `bash -s --`. All flags: `./setup.sh --help`.

## Edit after install

Everything you customize lives in **one file — `AGENTS.md`**. Fill in every `{{…}}` — or run
**`/fill-agents`** to have your agent infer them from the repo's code, git history, and config
(best-guess; review the `git diff` after). All three agents read it. This is where your code
standards, check tools, and PR/commit formats go:

| What you set | Section in `AGENTS.md` | Placeholder(s) |
|---|---|---|
| Project overview / tech stack          | top                         | `{{PROJECT_OVERVIEW}}`, `{{TECH_STACK}}` |
| **Code standards** + formatter         | Standards → Code            | `{{CODE_STANDARDS}}`, `{{FORMAT_COMMAND}}` |
| **Commit message format**              | Standards → Commit messages | `{{COMMIT_STANDARDS}}` |
| **PR rules + description format**       | Standards → Pull requests   | `{{PR_STANDARDS}}`, `{{PR_DESCRIPTION_FORMAT}}` |
| **Code-review rubric** (priorities, severity, merge gates) | Standards → Code review | `{{REVIEW_STANDARDS}}`, `{{REVIEW_MERGE_GATES}}` |
| **Code-check tools** (lint/type/security) | Standards → Static analysis | `{{LINT_COMMAND}}`, `{{TYPECHECK_COMMAND}}`, `{{SECURITY_SCAN_COMMAND}}` |
| **Test command** + coverage target     | Standards → Tests           | `{{TEST_COMMAND}}`, `{{COVERAGE_TARGET}}` |
| Real device / environment              | Standards → Real device     | `{{REAL_DEVICE_NOTES}}`, `{{REAL_DEVICE_TEST_SCRIPT}}`, `{{REAL_DEVICE_PREREQS}}` |
| Extra guardrails                        | Guardrails                  | `{{EXTRA_GUARDRAILS}}` |

A filled-in example: [examples/filled/AGENTS.md](examples/filled/AGENTS.md).

**Only edit one other file — and only if you use the Copilot *cloud* agent:**
`.github/workflows/copilot-setup-steps.yml` — replace the TODO with your real toolchain +
the lint/test installs, then commit it to the **default branch**.

**Share vs. local — `.gitignore`.** Your agent config (`AGENTS.md`, `.claude/`, `.codex/`,
`.github/`, `.agents/skills/`, `openspec/`) is committed by default, so the whole team shares
one setup — including the OpenSpec skills, which the kit keeps in the repo rather than
machine-wide. (Codex has no project scope for prompts, so its copies of the slash commands
live in `~/.codex/prompts/`, per user.) Keep `*.local.*`, `.claude/settings.local.json`, `*.adk-bak`,
`.ai-dev-kit-manifest`, and `.ai-dev-kit-config` ignored — those are personal/local. (With
graphify enabled, the graph is ignored too; to share it instead, remove its line from the
managed block and `git add -f graphify-out/` — tracked files override `.gitignore` and
survive re-runs.)

Everything else is generated and managed for you: `CLAUDE.md`,
`.github/copilot-instructions.md`, the slash-command files, the guides, and the `openspec-*`
skill folders are regenerated, so leave them alone. In `.claude/settings.json` and
`.codex/config.toml` the kit owns only the model lines — add your own permissions, hooks or
MCP servers there and a re-run keeps them.

## Then
1. **Claude Code:** restart running sessions (or `/reload-plugins`) so the plugins and OpenSpec skills load.
2. **Codex:** open the project once and **trust** it (so `.codex/config.toml` loads); install Superpowers from `/plugins`; trust ponytail's hooks in `/hooks`; restart to load the `/prompts:*` commands.
3. **Copilot:** pick the model in the task model-picker.

A teammate joining a project that already has these files committed runs the bootstrap
with `--on-conflict=skip` and no other flag: it installs the per-machine tools, leaves the
committed files alone, and picks graphify up from the project if it is enabled there.

## The tools at a glance

| Tool | Owns | Example |
|---|---|---|
| [OpenSpec](https://github.com/Fission-AI/OpenSpec) | **What to build** — proposal, specs, design, tasks; validated + archived on disk | `/openspec-propose "reset password"` → review → `APPROVED.md` |
| [Superpowers](https://github.com/obra/superpowers) | **How it gets built** — clarify → plan → failing test first → review | *"Add feature X"* → it asks, plans, and writes tests first |
| [ponytail](https://github.com/DietrichGebert/ponytail) | **How little gets built** — YAGNI, stdlib/native first, shortest diff | *"Add a date picker"* → `<input type="date">` |
| [graphify](https://github.com/Graphify-Labs/graphify) *(optional)* | **Where things are** — a code graph to query instead of grepping | `graphify query "how does auth work"` |

**Routing (baked into `AGENTS.md`):** work touching 3+ files, a schema, or a shared API gets
an OpenSpec change; smaller work uses Superpowers alone. OpenSpec owns proposal/design/archive
(no duplicate design docs or task lists), Superpowers owns execution (worktree per change,
TDD), ponytail rules apply throughout. Archive the change last. `openspec validate` runs as a
CI check on spec changes.

```text
/openspec-propose "user can reset password by email"    # spec: proposal + design + tasks
# review it, then create openspec/changes/<id>/APPROVED.md
/openspec-apply-change                                  # TDD implementation from tasks.md
/verify-feature <id>                                    # reviews ∥ tests ∥ device ∥ docs
/openspec-archive-change                                # fold the change into the specs
```

(Codex invokes OpenSpec skills as `$openspec-propose` etc.; Claude/Copilot use `/openspec-…`.)

How each tool behaves, per agent, with a worked feature and a copy-paste prompt:
[docs/setup-from-zero.md](docs/setup-from-zero.md#how-each-tool-is-used). Guides scaffolded
into your project: `docs/guides/develop-a-feature.md` · `docs/guides/test-a-feature.md`.

## Optional extras

Opt-in flags (`--with-all-extras` enables all three; interactive setup asks, defaulting to no):

| Extra | Does | Cost / notes | Flag |
|---|---|---|---|
| [graphify](https://github.com/Graphify-Labs/graphify) | Queryable code knowledge graph: `graphify query "how does auth work"`, `path`, `explain` | Python/uv dependency; rebuild after code changes (`graphify update .`); graph is gitignored | `--with-graphify` |
| [Claude guardrail hooks](templates/claude/hooks/) | Deny reading or editing secret files with the file tools (`.env`, keys, credentials) and dangerous shell commands (`rm -rf /`, `curl … \| sh`, force-push to main) — deterministic, Claude only | A secret read through the shell (`cat .env`) is outside the path guard | `--with-hooks` |
| Process hooks | Block production edits while the branch's OpenSpec change lacks `APPROVED.md`; refuse to stop on a red build (`ADK_PROCESS_OFF=1` bypass) | Claude only | `--with-process-hooks` |

Extras stick: once a project has graphify or the hooks, a later run keeps them without the
flag (a teammate's clone included), and `--no-graphify` turns graphify off again. A project
bootstrapped by an older kit version with graphify keeps it the same way.

## Reference
- **Slash commands** (where enabled): `/pr-review`, `/deep-test`, `/security-audit` (no API key), `/progress-report`, `/repeatable-task`, `/report-html`, `/fill-agents` (fill `AGENTS.md` from the repo), `/update-tools`, `/review-fresh`, `/verify-feature`. Codex uses `/prompts:<name>`.
- **HTML reports/plans:** ask any report/plan command for HTML — or run `/report-html <topic|file>` — for a styled, self-contained `.html` (Catppuccin Mocha) under `docs/reports/`. The house style lives in `AGENTS.md` → Output formats.
- **Options & conflict handling:** `./setup.sh --help`. Re-running is safe (idempotent; tracked in `.ai-dev-kit-manifest`): `AGENTS.md` and an edited `copilot-setup-steps.yml` are never overwritten, and a file of your own that collides with a kit file is asked about (`--on-conflict=prompt|backup|skip|overwrite`; `--yes` backs it up to `*.adk-bak` and replaces it).
- **Update tools:** `~/.ai-dev-kit/update.sh .` (or `/update-tools`) — upgrades the OpenSpec CLI the way it was installed and refreshes the project's skills, updates the Superpowers and ponytail plugins in Claude Code, upgrades graphify/rebuilds the graph where enabled, and cleans up anything an older kit version left (retired commands, old MCP entries). Add `--dry-run` to preview.
- **Uninstall:** `~/.ai-dev-kit/uninstall.sh .` (add `--dry-run` to preview) — restores backups, removes the files the kit created, strips its `.gitignore`/hook entries. Your `openspec/` specs are never touched; OpenSpec skills go only if the kit installed them; `graphify-out/` stays unless you pass `--with-graphify`. It also removes the kit's Codex prompts from `~/.codex/prompts/`, which other projects share.
- **Check the kit itself:** `for t in tests/*.sh; do bash "$t" || break; done` — about 170 checks, no network, every external CLI stubbed and `HOME` redirected (nothing real is installed or upgraded). Manual QA with real agents: [docs/test-plan.html](docs/test-plan.html).
- **Docs:** [set up from zero + how each tool is used](docs/setup-from-zero.md) · [how each agent reads its config](docs/single-source-of-truth.md) · [design](docs/DESIGN.md) · [tool catalog](docs/related-tools.md) · [test plan](docs/test-plan.html).
