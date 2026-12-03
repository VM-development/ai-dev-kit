# ai-dev-kit

One command sets a project up for AI-assisted development with **Claude Code** (Claude),
**OpenAI Codex** (GPT) and the **GitHub Copilot** cloud agent: one `AGENTS.md` that all
three read, native slash commands, and a workflow in which every tool has one job and
work is routed into four lanes.

| Job | Tool |
|---|---|
| The main spec (what the system does today) and a record of each large change | [OpenSpec](https://github.com/Fission-AI/OpenSpec): `openspec/specs/`, `openspec/changes/<id>/`, the `openspec` CLI |
| Design, plan, implementation and code review of a task | [Superpowers](https://github.com/obra/superpowers) skills |
| Over-engineering review | [ponytail](https://github.com/DietrichGebert/ponytail), as a review only: `/ponytail-review` |
| Security review | `/security-review`, built into Claude Code (`/security-audit` for the other agents) |
| Code search (optional extra) | [graphify](https://github.com/Graphify-Labs/graphify) |

The agent CLIs you use are assumed already installed (the script verifies them); the kit
installs the tools above.

**[Set up from zero](docs/setup-from-zero.md)** has the whole path for a new project and
for a codebase that already exists: prerequisites, what each step does, how to check
each tool, and the working process with the commands for every lane.

## Install

Run **inside the project you want to configure**:

```bash
# Default — Superpowers, ponytail, OpenSpec; asks which agents to enable
curl -fsSL https://raw.githubusercontent.com/sirinsoftware/ai-dev-kit/main/bootstrap.sh | bash

# The same plus graphify
curl -fsSL https://raw.githubusercontent.com/sirinsoftware/ai-dev-kit/main/bootstrap.sh \
  | bash -s -- --with-graphify

# Both optional extras: graphify + the Claude guardrail hooks
curl -fsSL https://raw.githubusercontent.com/sirinsoftware/ai-dev-kit/main/bootstrap.sh \
  | bash -s -- --with-all-extras
```

No curl? Use `wget -qO-` in place of `curl -fsSL`. Non-interactive: add
`--yes --agents=claude,codex,copilot` after `bash -s --`. All flags: `./setup.sh --help`.

Then restart your agent, run `/fill-agents`, and ask for work as usual.

## How work is done: four lanes

The agent picks a lane before starting, says so in one line ("Lane: small, because ...")
and proceeds without asking. Name the lane in the request to choose it yourself.

| Lane | Use for | What happens |
|---|---|---|
| Small | A bug fix, a UI or copy change, a small refactor, a dependency bump: one area, about three files | Plain agent work: read the code, failing test first where the logic is testable, change, tests and lint, re-read the diff |
| Medium | A contained behaviour change in one area that follows existing patterns | A short design in chat, test-driven work in one session, checks, a code review, `/ponytail-review` |
| Large | A new capability, a roadmap feature, or a change to a contract you list in `AGENTS.md` | The full pipeline: design and spec delta in `openspec/changes/<id>/`, your approval, a plan, implementation by subagents, three reviews, archive before the PR |
| Experiment | Only when asked: "experiment", "spike", "try both", "compare" | Throwaway `exp/<topic>` branches that are never merged; the outcome is one row in the decision log |

A request, and what comes back first:

```text
You:    The Save button stays disabled after I rename a project. Fix it.
Claude: Lane: small, because it is one bug in one component.

You:    Build shared project access with Owner, Editor and Viewer roles (roadmap #12).
Claude: Lane: large, because it is a new capability and changes the auth model.
```

The large lane, as commands (the agent runs them; you approve the design and the delta):

```bash
git switch -c feat/shared-access
openspec new change shared-access            # openspec/changes/shared-access/
#   superpowers:brainstorming  -> design.md + specs/<capability>/spec.md (the delta)
openspec validate shared-access --strict     # then you approve design and delta
#   superpowers:writing-plans  -> tasks.md
#   superpowers:subagent-driven-development, then /ponytail-review, /security-review
openspec archive shared-access --yes         # on the branch, before the PR
openspec validate --all --strict             # the check CI runs
```

Where this is written down in your project:

| File | Holds |
|---|---|
| `CLAUDE.md` | The full workflow for Claude Code, with the Superpowers skill for each step |
| `AGENTS.md` → Development workflow | The same four lanes in plain steps, for Codex and Copilot, which cannot run those plugins; plus your contracts, risk areas and hardware-safety rules |
| `docs/guides/develop-a-feature.md`, `test-a-feature.md` | The version for people: example requests, each lane step by step, checks and reviews per lane |
| `docs/roadmap.md`, `docs/decisions/DECISIONS.md` | Planned features and their status; why things are the way they are |
| `.github/pull_request_template.md` | Summary, Lane, Testing, and the checklist |
| `.github/workflows/openspec-validate.yml` | `openspec validate --all --strict` on every change to `openspec/` |

No `/openspec-*` skill is part of the workflow, and none is installed: Superpowers writes
the design and the plan, OpenSpec stores them and keeps the main spec. `/verify-feature`
is an optional deeper pass that no lane requires.

## Edit after install

Everything you customize lives in **one file — `AGENTS.md`**. Fill in every `{{…}}` — or run
**`/fill-agents`** to have your agent infer them from the repo's code, git history, and config
(best-guess; review the `git diff` after). All three agents read it:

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
| **Hardware safety**: what to confirm before touching a device or a live environment ("N/A" without one) | Standards → Hardware safety | `{{HARDWARE_SAFETY}}` |
| **Contracts**: a change to one makes the work large | Development workflow → Contracts | `{{LARGE_CHANGE_CONTRACTS}}` |
| **Risk areas**: always get a code review and a security review | Development workflow → Risk areas | `{{RISK_AREAS}}` |
| Extra guardrails                        | Guardrails                  | `{{EXTRA_GUARDRAILS}}` |

A filled-in example: [examples/filled/AGENTS.md](examples/filled/AGENTS.md).

The workflow text in `CLAUDE.md` is the same in every project and points at those three
lists, so the project-specific part of the process is yours to write in `AGENTS.md`.

**Only edit one other file — and only if you use the Copilot *cloud* agent:**
`.github/workflows/copilot-setup-steps.yml` — replace the TODO with your real toolchain +
the lint/test installs, then commit it to the **default branch**.

## What a run writes, and what it leaves alone

| File | In a new project | When it is already there |
|---|---|---|
| `AGENTS.md`, `docs/roadmap.md`, `docs/decisions/DECISIONS.md`, `openspec/config.yaml` | Created | Never touched |
| `CLAUDE.md` | `@AGENTS.md`, the workflow block, the notes block | Your text stays; the import and the two blocks are merged in. A file that already describes its own lanes gets no second workflow |
| `.claude/settings.json` | `env.PONYTAIL_DEFAULT_MODE: "off"` | That one key is added if absent; every other key stays. A file that has it is not rewritten |
| Guides, PR template, CI check, slash commands, `.github/copilot-instructions.md` | Created | Kept with `--yes`; without it you are asked, default no. `--on-conflict=backup` or `overwrite` replaces it without asking |
| `.gitignore` | The kit's block of local files | The block is added or refreshed; your lines stay |

- **A second run changes nothing.** The kit records what it wrote (a manifest and a
  checksum per file, both gitignored). A file that still matches is refreshed when the
  kit's template changes; one you edited is yours from then on and is kept.
- **A teammate** who clones a project that has these files committed runs the same
  bootstrap command with no extra flag. It installs the per-machine tools and changes no
  tracked file. Once the kit itself has moved on, a run refreshes what the kit wrote and
  nobody edited: all of it on the machine that set the project up, which holds the
  record of what the kit wrote; in another clone the kit's blocks in `CLAUDE.md` and the
  files it can still tell are untouched. Commit that refresh once and everyone has it.
  The scaffolded `docs/guides/develop-a-feature.md` carries the exact command.
- **A project set up by an older kit version** gets the new guides, commands, CI check
  and workflow on the next setup run, loses the retired process hooks, and keeps whatever
  was edited. The kit knows what every published version wrote, so a setup run does this
  in any clone, with or without that version's manifest; `update.sh` does it where the
  manifest is. Its `AGENTS.md` is not rewritten: `/fill-agents` adds the three new
  sections.

**Share vs. local — `.gitignore`.** Your agent config (`AGENTS.md`, `CLAUDE.md`, `.claude/`,
`.codex/`, `.github/`, `openspec/`, `docs/`) is committed by default, so the whole team
shares one setup. (Codex has no project scope for prompts, so its copies of the slash
commands live in `~/.codex/prompts/`, per user. A prompt there is the kit's while it
carries the line `<!-- ai-dev-kit:command -->`, and is rewritten on every run; delete
that line and the prompt is yours.) `*.local.*`, `.claude/settings.local.json`,
`*.adk-bak`, `.ai-dev-kit-manifest` and `.ai-dev-kit-config` are ignored — those are
personal. With graphify, the graph is ignored too. `--gitignore` keeps the generated files
out of git altogether, and stays on for later runs.

## Then
1. **Claude Code:** restart running sessions (or `/reload-plugins`) so the plugins load.
2. **Codex:** open the project once and **trust** it (so `.codex/config.toml` loads); install Superpowers from `/plugins`; trust ponytail's hooks in `/hooks`; restart to load the `/prompts:*` commands.
3. **Copilot:** pick the model in the task model-picker.

## Optional extras

Opt-in flags (`--with-all-extras` enables both; interactive setup asks, defaulting to no):

| Extra | Does | Cost / notes | Flag |
|---|---|---|---|
| [graphify](https://github.com/Graphify-Labs/graphify) | Queryable code knowledge graph: `graphify query "how does auth work"`, `path`, `explain` | Python/uv dependency; rebuild after code changes (`graphify update .`); graph is gitignored | `--with-graphify` |
| [Claude guardrail hooks](templates/claude/hooks/) | Deny reading or editing secret files with the file tools (`.env`, keys, credentials) and dangerous shell commands (`rm -rf /`, `curl … \| sh`, force-push to main) — deterministic, Claude only | A secret read through the shell (`cat .env`) is outside the path guard. Later runs and `update.sh` keep the two scripts current without the flag; a hook of your own, also one in `.claude/hooks/`, is never touched | `--with-hooks` |

Extras stick: once a project has graphify or the hooks, a later run keeps them without the
flag (a teammate's clone included), and `--no-graphify` turns graphify off again.

The process hooks of earlier versions (an approval-file gate and a red-build stop hook) are
retired: the workflow is enforced by `CLAUDE.md` and the CI check. `--with-process-hooks`
is accepted and ignored, and a project that has those hooks loses them on its next run.

## Good to know

- **One OpenSpec version.** The kit installs the version it pins (2.1.0, in
  `lib/install_openspec.sh`) and writes the same number into the CI check, so a spec
  cannot pass on your machine and fail in CI. `--openspec-version=X` (or
  `ADK_OPENSPEC_VERSION`) changes both, and the project then keeps that version: later
  runs, `update.sh` and teammates follow the number in the CI check. Two files are not
  rewritten for you - a CI check you edited, and `copilot-setup-steps.yml`, which is
  written once: a run names either one when it still installs another version. It arrives as
  OpenSpec's standalone binary in `~/.local/bin`, which needs no Node; the npm package
  is the fallback and needs Node 22.20 or newer. If a copy from another installer comes
  first on your PATH, setup and `update.sh` say so and leave it alone.
- **No model is pinned** unless you pass `--claude-model=NAME`.
- **ponytail in subagents.** `PONYTAIL_DEFAULT_MODE=off` is read when a session starts.
  ponytail before 4.10.3 kept the resulting mode in one file for the whole machine, so a
  subagent could still run with the mode another project left on. From 4.10.3 the mode is
  kept per project. Setup updates an installed ponytail and warns if it is still older.
- **`/openspec-*` skills from an earlier setup** stay where OpenSpec put them
  (`~/.agents/skills/`, linked from `~/.claude/skills/`), visible in every project and
  unused here. `update.sh` names them; delete them if no other project of yours uses them.

## Reference
- **Slash commands** (where enabled): `/fill-agents` (fill `AGENTS.md` from the repo), `/pr-review`, `/deep-test`, `/security-audit` (no API key), `/progress-report`, `/repeatable-task`, `/report-html`, `/update-tools`, `/review-fresh`, `/verify-feature` (optional deeper pass). Codex uses `/prompts:<name>`.
- **HTML reports/plans:** ask any report/plan command for HTML — or run `/report-html <topic|file>` — for a styled, self-contained `.html` (Catppuccin Mocha) under `docs/reports/`. The house style lives in `AGENTS.md` → Output formats.
- **Options & conflict handling:** `./setup.sh --help`. A file of your own that collides with a kit file is asked about (`--on-conflict=prompt|backup|skip|overwrite`); `--yes` keeps it. `backup` copies yours to `*.adk-bak` first, once: with a backup already in place the file is kept.
- **Update:** `~/.ai-dev-kit/update.sh .` (or `/update-tools`) — moves the OpenSpec CLI to the project's pinned version, updates the Superpowers and ponytail plugins in Claude Code, upgrades graphify and rebuilds the graph where enabled, cleans up what an older kit version left (a retired file goes only while it is as the kit wrote it), and — where the project has the kit's manifest, on the machine that set it up — refreshes the kit's own files. Yours are kept, and a kit file you removed stays removed. Add `--dry-run` to preview.
- **Uninstall:** `~/.ai-dev-kit/uninstall.sh .` (add `--dry-run` to preview) — removes the files the kit created and you did not change, puts back what it backed up, strips its blocks from `CLAUDE.md` and `.gitignore` and its keys from `.claude/settings.json`. A file you edited after the kit wrote it (a filled-in `AGENTS.md`, a roadmap with rows) stays, and so does everything under `openspec/`. `graphify-out/` stays unless you pass `--with-graphify`. It also removes the kit's Codex prompts from `~/.codex/prompts/`, which other projects share.
- **Check the kit itself:** `for t in tests/*.sh; do bash "$t" || break; done` — about 400 checks, no network, every external CLI stubbed and `HOME` redirected (nothing real is installed or upgraded). Manual QA with real agents: [docs/test-plan.html](docs/test-plan.html).
- **Docs:** [set up from zero, new project or existing, and the process lane by lane](docs/setup-from-zero.md) · [how each agent reads its config](docs/single-source-of-truth.md) · [design](docs/DESIGN.md) · [tool catalog](docs/related-tools.md) · [test plan](docs/test-plan.html).
