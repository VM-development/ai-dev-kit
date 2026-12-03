# Set up a project, and work in it

One command sets a project up for AI-assisted development with **OpenSpec**,
**Superpowers**, **ponytail**, Claude Code's **`/security-review`** and, optionally,
**graphify** — across Claude Code, OpenAI Codex and GitHub Copilot. This guide has three
parts:

1. [A new project, from an empty folder](#part-1--a-new-project-from-an-empty-folder)
2. [A project that already exists](#part-2--a-project-that-already-exists)
3. [The development process, lane by lane](#part-3--the-development-process-lane-by-lane),
   with the commands and an example for each

Install facts below were checked against each tool in December 2026 (Superpowers 7,
ponytail 5, OpenSpec 2.1.0, graphify 0.9). They move fast; when a command here disagrees
with a tool's README, the README wins.

## What you end up with

| Tool | Its one job | Where it lives | How you reach it |
|---|---|---|---|
| [OpenSpec](https://github.com/Fission-AI/OpenSpec) | The **main spec** (what the system does today) and a **record of each large change** | The `openspec` CLI on your machine; `openspec/` in the repo | `openspec new change`, `validate`, `archive`, `list`, `show` |
| [Superpowers](https://github.com/obra/superpowers) | **Design, plan, implementation, code review** | Per-user agent plugin; nothing in the repo | Its skills start by themselves in the medium and large lanes |
| [ponytail](https://github.com/DietrichGebert/ponytail) | **Over-engineering review** | Per-user agent plugin; its always-on mode is switched off in `.claude/settings.json` | `/ponytail-review` |
| `/security-review` | **Security review** of a diff | Built into Claude Code | `/security-review` (the kit's `/security-audit` in Codex and Copilot) |
| [graphify](https://github.com/Graphify-Labs/graphify) (optional) | **Code search**: a graph to query instead of grepping | The `graphify` CLI on your machine; `graphify-out/` in the repo (gitignored) | `graphify query`, `path`, `explain`, `update .` |

Around them the kit writes the workflow itself and the files it refers to:

| File | What it is |
|---|---|
| `AGENTS.md` | The one file you own: project rules, commands, and three lists the workflow points at (contracts, risk areas, hardware safety). All agents read it |
| `CLAUDE.md` | `@AGENTS.md`, then the workflow for Claude Code: the tool table, "Pick a lane first", the four lanes, the rules, "Before the PR" |
| `.claude/settings.json` | `env.PONYTAIL_DEFAULT_MODE: "off"` |
| `openspec/` | `config.yaml` with the workflow's rules, an empty `specs/`, `changes/archive/` |
| `.github/workflows/openspec-validate.yml` | The CI check: `openspec validate --all --strict` at a pinned OpenSpec version |
| `.github/pull_request_template.md` | Summary, Lane, Testing, checklist |
| `docs/guides/develop-a-feature.md`, `test-a-feature.md` | The process for people |
| `docs/roadmap.md`, `docs/decisions/DECISIONS.md` | Skeletons: planned features and their status; why things are the way they are |
| `.claude/commands/` (and the Codex / Copilot equivalents) | Ten slash commands: `/fill-agents`, `/pr-review`, `/verify-feature`, ... |

## Before you start

| You need | Why | Check | If it is missing |
|---|---|---|---|
| macOS or Linux with bash | The kit is bash scripts | `bash --version` | On Windows use WSL |
| git | The bootstrap clones the kit; the workflow is branches and pull requests | `git --version` | Install git |
| curl or wget | The one-line bootstrap, and OpenSpec's installer | `curl --version` | Or clone the kit and run `./setup.sh` |
| At least one agent | The kit configures agents, it does not install them | `claude --version`, `codex --version` | [Claude Code](https://docs.claude.com/claude-code), [Codex](https://github.com/openai/codex); the Copilot cloud agent needs nothing local |
| python3 | The kit edits JSON with it (`.claude/settings.json`); the guardrail hooks are Python | `python3 --version` | Install Python 3 |
| Node on your PATH | ponytail's hooks are Node scripts | `node --version` | `/ponytail-review` still works |
| uv | Only for graphify, which is a Python tool | `uv --version` | Setup offers to install it |

OpenSpec brings no runtime requirement of its own: setup installs its standalone binary
(one file in `~/.local/bin`, no Node), pinned to the version the kit names. Its npm package
is the fallback and needs Node 22.20 or newer.

The full workflow is written for Claude Code, because Superpowers, ponytail and
`/security-review` are Claude Code features. Codex and Copilot get the same four lanes in
plain steps in `AGENTS.md`.

---

## Part 1 — A new project, from an empty folder

### Step 1 — Create the project

```bash
mkdir my-project && cd my-project && git init
```

Start from a git repository: the setup is meant to be committed and shared, and the
workflow is made of branches (`feat/<id>`, `exp/<topic>`) and pull requests.

### Step 2 — Run the bootstrap

Inside the project, for Claude Code with graphify:

```bash
curl -fsSL https://raw.githubusercontent.com/sirinsoftware/ai-dev-kit/main/bootstrap.sh | bash -s -- --yes --agents=claude --with-graphify
```

Variants of the same command:

```bash
# Asks which agents to enable; no graphify
curl -fsSL https://raw.githubusercontent.com/sirinsoftware/ai-dev-kit/main/bootstrap.sh | bash

# All three agents, graphify and the Claude guardrail hooks, no questions
curl -fsSL https://raw.githubusercontent.com/sirinsoftware/ai-dev-kit/main/bootstrap.sh | bash -s -- --yes --agents=claude,codex,copilot --with-all-extras
```

No curl? Use `wget -qO-` in place of `curl -fsSL`.

Without `--yes` the script asks a few questions (it reads the terminal even when piped).
Defaults are safe:

| Question | Default | What "yes" does |
|---|---|---|
| Enable Claude Code / Codex / Copilot? | yes, each | Writes that agent's config and slash commands |
| Add the generated files to `.gitignore`? | no | Keeps the files the kit generates out of git. It stays that way on later runs; `--no-gitignore` turns it off |
| Set up optional extras? | no | Offers graphify and the Claude guardrail hooks (skipped when you passed a `--with-*` flag) |
| Install uv? / Build the code graph now? | yes | graphify only |
| `<file>` already exists ... Replace it? | no | Only when a file you already had collides with one the kit writes. "Yes" backs yours up to `<file>.adk-bak` first. With `--yes` your file is kept. The same holds for a Codex prompt of your own in `~/.codex/prompts/` |

Superpowers, ponytail and OpenSpec are installed without a question. Their opt-outs are
`--no-superpowers` (setup then says that the medium and large lanes cannot run),
`--no-ponytail` and `--no-openspec`.

What it then does, in order:

| # | Step | Command it runs | Result |
|---|---|---|---|
| 1 | Fetch the kit | `git clone` into `~/.ai-dev-kit` | `setup.sh`, `update.sh`, `uninstall.sh` live there |
| 2 | Check agents | `claude --version`, `codex --version` | A warning for any CLI it cannot find |
| 3 | Superpowers | `claude plugin marketplace add obra/superpowers-marketplace`, then `claude plugin install superpowers@superpowers-marketplace` (same pair with `copilot` for the Copilot CLI) | Plugin installed for your user. Skipped when a copy is already installed, from either marketplace. Codex: see Step 3 |
| 4 | ponytail | `claude plugin marketplace add DietrichGebert/ponytail`, then `claude plugin install ponytail@ponytail`; Codex: `codex plugin add ponytail@ponytail`; Copilot CLI: `copilot plugin install ponytail@ponytail` | Plugin installed for your user. A copy that is already there is updated (`claude plugin update ponytail@ponytail`) |
| 5 | OpenSpec | `curl -fsSL https://openspec.dev/cli/install.sh \| OPENSPEC_VERSION=2.1.0 sh`, unless that version is already on your PATH; then `openspec init --tools none` | The CLI in `~/.local/bin`; `openspec/` in the project. No skill is installed |
| 6 | graphify (flag) | `uv tool install graphifyy`, `graphify install`, `graphify update .` | The CLI, the `/graphify` skill, and `graphify-out/` once there is code |
| 7 | Scaffold | Renders templates | Everything in the second table of "What you end up with", and a managed block in `.gitignore` |

Two things in step 5 are deliberate. The version is **pinned**: the same number goes into
the CI check, so a spec cannot pass on your machine and fail in CI.
`--openspec-version=X` changes both, and from then on the project keeps that version:
every later run, `update.sh` and every teammate follow the number in the CI check. And
`--tools none` installs **no `/openspec-*` skill**: in this workflow Superpowers writes
the design and the plan, and OpenSpec is used through its CLI.

The CI check runs on pull requests and on pushes to the repository's default branch.
Setup takes that branch from `origin/HEAD`, else `main` or `master`, else the only
branch there is — never from the branch you happen to be on. If your default branch has
another name and git does not know it yet, correct the `branches:` line once; it is not
changed again.

### Step 3 — Finish inside the agents

A script cannot do these.

| Agent | Do this once |
|---|---|
| Claude Code | Restart running sessions (or `/reload-plugins`) so the plugins and the new `CLAUDE.md` load |
| Codex | Open the project and **trust** it, so `.codex/config.toml` applies. Run `/plugins`, search `superpowers`, choose Install Plugin. Run `/hooks` and trust ponytail's two hooks. Restart Codex so `/prompts:*` appear |
| Copilot | Pick the model in the task's model picker. In `.github/workflows/copilot-setup-steps.yml` replace the TODO with your toolchain, and commit it to the default branch |

### Step 4 — Check that everything is in place

| What | Check | You should see |
|---|---|---|
| Superpowers | `claude plugin list` | A `superpowers@...` entry, enabled |
| ponytail | `claude plugin list` | `ponytail@ponytail`, enabled, version 4.10.3 or later |
| ponytail is off by default | Start a new Claude Code session in the project | No "PONYTAIL MODE ACTIVE" line at the start; `/ponytail-review` is available |
| OpenSpec CLI | `openspec --version` | `2.1.0`. "command not found" means `~/.local/bin` is not on your PATH |
| OpenSpec project | `openspec validate --all --strict` | "No items found to validate." and exit code 0 on the fresh project |
| graphify | `graphify --version`; later `ls graphify-out` | A version; after the first code exists, `graph.json`, `GRAPH_REPORT.md`, `graph.html` |
| The workflow | In a new session: "Rename the README title to X" | The first line of the answer is "Lane: small, because ..." |
| Nothing left over | `git status` after a second run of the bootstrap | Nothing new |

On an empty project graphify has nothing to index, so `graphify-out/` stays empty until
you run `graphify update .` after the first code lands. That is expected.

### Step 5 — Describe the project, then commit

`AGENTS.md` is the one file you own. It has 21 `{{PLACEHOLDER}}` fields: the project
overview, tech stack, code standards, commit and PR formats, the lint, type-check,
security and test commands, and the three lists the workflow points at.

| List | Section | What goes there |
|---|---|---|
| Contracts | Development workflow → Contracts | What other code, other teams or stored data depend on: public or wire APIs, file formats, database schema, auth model, deploy flow. A change to one is always a large-lane change |
| Risk areas | Development workflow → Risk areas | Where a mistake is expensive: auth, payments, migrations, the deploy path. A change there always gets a code review and a security review |
| Hardware safety | Standards → Hardware safety | What to confirm before touching a device or a live environment. "N/A" for a project with neither |

- Project with code: run `/fill-agents`. The agent infers the fields from the repo; review the diff.
- Empty project: fill at least `{{PROJECT_OVERVIEW}}`, `{{TECH_STACK}}`, `{{TEST_COMMAND}}` and `{{FORMAT_COMMAND}}` by hand, write "none yet" for the lists, and fill the rest as the project takes shape.

Then put the first planned features into `docs/roadmap.md`, one row each with the status
"Not started", and commit, so the team gets the same setup:

```bash
git add -A && git commit -m "chore: set up ai-dev-kit"
```

| Committed (shared) | Ignored (yours) |
|---|---|
| `AGENTS.md`, `CLAUDE.md`, `.claude/`, `.codex/`, `.github/`, `openspec/`, `docs/` | `graphify-out/`, `.ai-dev-kit-manifest`, `.ai-dev-kit-config`, `*.adk-bak`, `*.local.*` |

**A teammate joining later** has the repo files already and only needs the per-machine
tools. In their clone they run the command that `docs/guides/develop-a-feature.md` shows
under "Set up once" — the same bootstrap, with the project's agents and no other flag.
Plugins and CLIs get installed, committed files stay untouched, and `git status` shows
nothing new. graphify is picked up from the committed `.gitignore` block.

### Step 6 — The first piece of work

Ask for it. In a brand-new project the first request is usually the first capability,
which is the large lane:

```text
Build sign-in with email and password (roadmap #1).
```

Claude answers "Lane: large, because it is a new capability", and
[Part 3](#the-large-lane) shows what follows.

---

## Part 2 — A project that already exists

A codebase with history has things the kit must not overwrite and knowledge the tools
do not have yet. The run itself is the same command; the work is in the four steps after
it.

### What the run keeps

| You already have | What happens |
|---|---|
| `AGENTS.md` | Never touched. Setup warns if it lacks the "Contracts", "Risk areas" and "Hardware safety" sections; `/fill-agents` adds them |
| `CLAUDE.md` | Your text stays. `@AGENTS.md` becomes line 1 and the kit's two blocks are added below your text. If the file already has a heading about lanes, the workflow block is not added. To replace the kit's workflow with your own later, delete its block |
| `.claude/settings.json` | One key is added (`env.PONYTAIL_DEFAULT_MODE`), nothing else changes. A value you set yourself is left alone |
| A PR template, under any name GitHub reads | Kept; the kit writes none |
| `docs/roadmap.md`, `docs/decisions/DECISIONS.md`, guides, a CI workflow of the same name, slash commands | Kept with `--yes`, asked about without it |
| `openspec/` | Kept, `config.yaml` included |
| `.gitignore` | Your lines stay; the kit adds its block |

Nothing is replaced unless you pass `--on-conflict=backup` (your copy goes to
`<file>.adk-bak`) or `--on-conflict=overwrite`. `uninstall.sh` puts every backup back.

### Step 1 — Run it on a branch

```bash
git switch -c chore/ai-dev-kit
curl -fsSL https://raw.githubusercontent.com/sirinsoftware/ai-dev-kit/main/bootstrap.sh | bash -s -- --yes --agents=claude --with-graphify
git status            # read what arrived before you commit it
```

`--with-graphify` is worth it here: the next steps ask the agent to read a codebase it
has never seen, and `graphify query "how does sign-in reach the database"` is much cheaper
than opening files one by one.

### Step 2 — Fill `AGENTS.md` from the code

Restart Claude Code, then:

```text
/fill-agents
```

It reads the manifests, the CI workflows, the lint and test configuration and the git
history, fills every placeholder and reports which values are guesses. Check three
answers yourself, because the workflow acts on them:

- **Contracts.** If a real contract is missing, the agent will treat a change to it as
  small.
- **Risk areas.** They decide where a code review and `/security-review` are mandatory.
- **The test and lint commands.** Every lane runs them.

### Step 3 — Write the baseline main spec

`openspec/specs/` starts empty, and the large lane begins by reading the specs a change
affects. Give it the current state, one capability at a time, written from the code:

```text
Write the baseline spec for the "accounts" capability as
openspec/specs/accounts/spec.md. Read the sign-in, session and password-reset code first
(graphify query is fine). Specify only behaviour that works today, as it can be observed
from outside: no file or function names, nothing planned. Then run
openspec validate --specs --strict.
```

A main spec looks like this (a `## Purpose` of at least 50 characters, then requirements,
each with at least one scenario):

```markdown
# accounts Specification

## Purpose
Lets a person sign in with an email address and a password and stay signed in on that device.

## Requirements

### Requirement: Sign-in with email and password
The system SHALL sign a person in when the email address and the password match an account.

#### Scenario: Wrong password
- **WHEN** a person submits a wrong password for an existing account
- **THEN** they stay signed out and see "Email or password is incorrect"
```

```bash
openspec validate --specs --strict     # must pass before the PR
openspec list --specs                  # the capabilities you have so far
```

Practical rules for this step:

- **One capability per pull request**, reviewed by someone who knows that area. A spec
  nobody checked against the code is worse than no spec.
- **Only what works.** A screen that exists on sample data, or a feature that is planned,
  goes into `docs/roadmap.md` with the status "Mock-up" or "Not started".
- **You do not need all of it first.** Specify the areas you are about to change. Where
  an area has no spec yet, a small or medium change adds only the requirements it
  introduces.

### Step 4 — Seed the roadmap and the decision log

- `docs/roadmap.md`: one row per planned feature, from wherever the plan lives today
  (an issue tracker, a document). Features already built go in as "Done", so the file
  shows the whole picture. Rows are never deleted.
- `docs/decisions/DECISIONS.md`: start with the decisions people keep asking about
  ("why this database", "why no server-side rendering"). One row each: date, milestone,
  decision, why. The log is binding, so an agent that wants to change an area reads it
  first.

Then commit and open the pull request for the setup itself.

### Coming from an older ai-dev-kit

A project that an earlier kit version set up is upgraded by the same command — in any
clone, whether or not it still has that version's manifest — or, on the machine that has
the manifest, by `~/.ai-dev-kit/update.sh .`. The kit knows what every published version
wrote, file by file, so it can tell an untouched file from one you edited:

| Was | Becomes |
|---|---|
| The guides, the slash commands, the Copilot prompts and the CI check, as the kit wrote them | The new versions. One you edited is kept, and you are told |
| The process hooks (an approval-file gate, a red-build stop hook) | Removed, and unwired from `.claude/settings.json`. The guardrail hooks stay |
| Commands, critic agents and `docs/delivery-process.md` from the delivery process of still older versions | Removed by `update.sh` while they are as the kit wrote them; a file of yours that the old kit had replaced comes back from its backup. One you edited, or a file of your own under one of those names, is kept |
| `CLAUDE.md`: the import and the notes block | The workflow block is added between them |
| `.claude/settings.json` | Gains `env.PONYTAIL_DEFAULT_MODE: "off"`; a pinned model stays |
| `/openspec-*` skills | No longer used. Copies in the project are left where they are; copies OpenSpec installed for the whole machine (`~/.agents/skills/openspec-*`, linked from `~/.claude/skills/`) are named by `update.sh` and are yours to delete |
| `AGENTS.md` | Not rewritten: it is yours. Run `/fill-agents`; it replaces the old "Development workflow" section and adds "Contracts", "Risk areas" and "Hardware safety". Until then its old routing text contradicts the new `CLAUDE.md`, and setup warns about it |
| `openspec/config.yaml` | Not rewritten. Add the `context:` block from [`templates/openspec/config.yaml`](../templates/openspec/config.yaml) by hand |

---

## Part 3 — The development process, lane by lane

Every request starts the same way: the agent picks a lane and says so in one line. You
can name the lane yourself ("small lane: ...", "do this as a large change"). If the work
turns out bigger than its lane, the agent stops and says so.

| Lane | Use for | Tools involved |
|---|---|---|
| [Small](#the-small-lane) | A bug fix, a UI, styling or copy change, a small refactor, a dependency bump: one area, about three files | The agent alone; the main spec only if behaviour described there changes |
| [Medium](#the-medium-lane) | A contained behaviour change in one area that follows existing patterns | Superpowers (four skills), then `/ponytail-review` |
| [Large](#the-large-lane) | A new capability, a roadmap feature, or a change to a contract listed in `AGENTS.md` | OpenSpec, Superpowers, `/ponytail-review`, `/security-review` |
| [Experiment](#the-experiment-lane) | Only when you ask: "experiment", "spike", "try both", "compare" | The agent alone, on throwaway branches |

Two rules cut across the first three lanes: a change that touches a **risk area** always
gets `superpowers:requesting-code-review` and `/security-review`, and anything written to
a real device or a live environment follows **Hardware safety** in `AGENTS.md` first.

### The small lane

```text
You:    The Save button stays disabled after I rename a project. Fix it.
Claude: Lane: small, because it is one bug in one component.
```

What happens, with no skill and no document:

1. Claude reads the code involved. With graphify:
   `graphify query "where is the Save button enabled and disabled"`.
2. A failing test first, where the logic is testable.
3. The fix, then the test and lint commands from `AGENTS.md`.
4. Claude re-reads the diff and reports.

If the fix changes behaviour that `openspec/specs/` describes, the spec is edited in the
same pull request and checked:

```bash
openspec validate --all --strict
```

### The medium lane

```text
You:    Let me sort the project list by the date of the last change.
Claude: Lane: medium, because it changes behaviour in one area and follows the existing list code.
```

| Step | Skill | What you see |
|---|---|---|
| 1 | `superpowers:brainstorming`, kept short | A few questions, one at a time, then an approach to agree to. Nothing is written to disk |
| 2 | `superpowers:test-driven-development` | A failing test, the code that passes it, the next test — in the same session, no subagents |
| 3 | `superpowers:verification-before-completion` | The check commands run, with their output, before anything is called done |
| 4 | `superpowers:requesting-code-review`, then `/ponytail-review` | Review findings, fixed before the pull request |

`/ponytail-review` answers one question: what in this diff can be deleted or made
simpler. Typical findings are a helper that duplicates one a few files away, a
dependency where the standard library would do, an option nobody asked for.

### The large lane

```text
You:    Build shared project access with Owner, Editor and Viewer roles (roadmap #12).
Claude: Lane: large, because it is a new capability and changes the auth model.
```

**1. Design** — `superpowers:brainstorming`. Claude asks questions one at a time and
proposes approaches. The agreed design is written into the change folder, not into
`docs/superpowers/`:

```bash
git switch -c feat/shared-access
openspec new change shared-access        # creates openspec/changes/shared-access/
# -> openspec/changes/shared-access/design.md
```

**2. Spec delta** — what changes in the main spec, in the same folder. Claude reads the
specs it affects first:

```bash
openspec list --specs                                # the capabilities that exist
openspec show accounts --type spec                   # one of them, before it changes
openspec instructions specs --change shared-access   # the format of a delta
# -> openspec/changes/shared-access/specs/project-sharing/spec.md
openspec validate shared-access --strict
```

A delta that creates a capability starts with a `## Purpose` of at least 50 characters.
Without it the archive step writes a placeholder and the main spec then fails validation:

```markdown
## Purpose

Lets the owner of a project give other accounts access to it, with a role each.

## ADDED Requirements

### Requirement: Roles on a shared project
A shared project SHALL give each invited account one role: Owner, Editor or Viewer.

#### Scenario: A viewer opens a shared project
- **WHEN** an account with the Viewer role opens the project
- **THEN** the project is shown and every editing control is disabled
```

A delta that changes an existing capability uses `## MODIFIED Requirements` or
`## REMOVED Requirements` instead and needs no Purpose.

**You approve the design and the delta before any code is written.** This is the
cheapest place to disagree.

**3. Plan** — `superpowers:writing-plans`, saved as
`openspec/changes/shared-access/tasks.md`: small tasks with exact files and complete code.

**4. Implementation** — `superpowers:subagent-driven-development`: a fresh subagent per
task, a review after each, and a review of the whole branch at the end, which is the code
review. Claude stops there: the next step comes before
`superpowers:finishing-a-development-branch`.

**5. Reviews**

```text
/ponytail-review
/security-review
```

Findings are fixed before moving on.

**6. Before the pull request**

```bash
openspec archive shared-access --yes     # merges the delta into openspec/specs/, moves the
                                         # folder to openspec/changes/archive/<date>-shared-access/
openspec validate --all --strict         # the check CI runs
git add openspec && git commit
```

Then the decisions made along the way are appended to `docs/decisions/DECISIONS.md`, the
roadmap row gets its new status and a link to the archived change, and the PR template's
checklist is filled in. One pull request carries the code, the archived change and the
updated main spec.

`openspec status --change <id>` reports a missing proposal for every change. That is
expected: changes here carry no `proposal.md`, and `validate` and `archive` do not need it.

### The experiment lane

```text
You:    Experiment: build status updates with polling and with server-sent events, and
        compare. Better means fewer requests and less code.
Claude: Lane: experiment. Comparing polling with server-sent events; better = fewer
        requests per minute at idle and fewer lines changed.
```

1. One branch per variant, each in its own worktree, so both can run side by side:

   ```bash
   git worktree add ../my-project-exp-a -b exp/status-updates-a
   git worktree add ../my-project-exp-b -b exp/status-updates-b
   ```

2. Plain agent work in each: no OpenSpec change, no Superpowers pipeline, no required
   reviews, no spec or roadmap edits. Tests only where they are the measurement. Hardware
   safety applies as everywhere, and nothing is released from an experiment branch.
3. The outcome is one row in `docs/decisions/DECISIONS.md`: what was compared, which
   variant won and why, or that the idea is dropped. Numbers worth keeping go to
   `docs/experiments/<topic>.md`.
4. Experiment branches are never merged. The winner is built again in the lane its size
   calls for — its code may be carried over, its tests, spec and reviews are done there —
   and the losing branches and worktrees are deleted:

   ```bash
   git worktree remove ../my-project-exp-b && git branch -D exp/status-updates-b
   ```

### Before every pull request

| # | Do | Command or file |
|---|---|---|
| 1 | The checks for what the change touches | The test, lint and type-check commands in `AGENTS.md` → Standards; `docs/guides/test-a-feature.md` says which a change needs |
| 2 | Record decisions | Append rows to `docs/decisions/DECISIONS.md` |
| 3 | Large lane: archive | `openspec archive <id> --yes`, then `openspec validate --all --strict`, and commit |
| 4 | Roadmap | Set the status of the feature the work advances, link the archived change or the PR |
| 5 | The PR template | Lane, testing, and the five checkboxes |

### Commands you will use

| Tool | Command | For |
|---|---|---|
| OpenSpec | `openspec list --specs` | The capabilities in the main spec |
| | `openspec show <capability> --type spec` | One capability's requirements |
| | `openspec new change <id>` | Starting a large change |
| | `openspec list` | Changes in progress |
| | `openspec validate <id> --strict` | One change |
| | `openspec validate --all --strict` | Everything; the check CI runs |
| | `openspec archive <id> --yes` | Merging a finished change into the main spec |
| ponytail | `/ponytail-review` | What in the diff can be cut |
| | `/ponytail-audit` | The same question for the whole repository |
| | `/ponytail full` | Turns the always-on mode on for your session, if you want it |
| Security | `/security-review` | The current diff, in Claude Code |
| graphify | `graphify query "how does login reach the database"` | Orienting before a change |
| | `graphify path "UserService" "DatabasePool"` | How two things are connected |
| | `graphify explain "RateLimiter"` | One concept and its neighbours |
| | `graphify update .` | After changing code. Also builds the first graph |
| Kit | `/fill-agents` | Filling `AGENTS.md` from the repository |
| | `/pr-review <PR>` | Reviewing someone else's pull request against `AGENTS.md` |
| | `/verify-feature` | An optional deeper pass: many review passes and the tests in parallel. No lane requires it |

Superpowers has no commands to remember: `CLAUDE.md` names the skill for each step and
Claude starts it. The seven it uses are `brainstorming`, `writing-plans`,
`test-driven-development`, `subagent-driven-development`,
`verification-before-completion`, `requesting-code-review` and
`finishing-a-development-branch`.

### How the agents differ

| | Claude Code | Codex | Copilot |
|---|---|---|---|
| Reads `AGENTS.md` | Through `CLAUDE.md` (`@AGENTS.md`) | Natively | Natively, plus `.github/copilot-instructions.md` |
| The workflow | In full, in `CLAUDE.md`, with the skill for each step | The four lanes in plain steps, in `AGENTS.md` | The same as Codex |
| Security review | `/security-review` | `/prompts:security-audit` | `/security-audit` in IDE chat |
| Kit commands | `/verify-feature` | `/prompts:verify-feature` | `/verify-feature` in IDE chat; the cloud agent follows `AGENTS.md` |
| ponytail | `/ponytail-review` | `$ponytail:ponytail-review` | Copilot CLI: `/ponytail:ponytail-review` |
| graphify skill | `/graphify .` | `$graphify` | The CLI commands |
| Guardrail hooks | Yes | No | No |

---

## If a step failed — install a tool by hand

Setup never stops on a failed tool: it warns and continues. Fix the tool, then re-run the
bootstrap.

| Tool | Agent | Commands |
|---|---|---|
| Superpowers | Claude Code | `claude plugin marketplace add obra/superpowers-marketplace` then `claude plugin install superpowers@superpowers-marketplace`. In a session: `/plugin install superpowers@claude-plugins-official` |
| | Codex | `codex`, then `/plugins`, search `superpowers`, Install Plugin |
| | Copilot CLI | `copilot plugin marketplace add obra/superpowers-marketplace` then `copilot plugin install superpowers@superpowers-marketplace` |
| ponytail | Claude Code | `claude plugin marketplace add DietrichGebert/ponytail` then `claude plugin install ponytail@ponytail`. In a session, as two separate prompts: `/plugin marketplace add DietrichGebert/ponytail`, `/plugin install ponytail@ponytail` |
| | Codex | `codex plugin marketplace add DietrichGebert/ponytail` then `codex plugin add ponytail@ponytail`; in `codex`, `/hooks` to trust its hooks |
| | Copilot CLI | `copilot plugin marketplace add DietrichGebert/ponytail` then `copilot plugin install ponytail@ponytail` |
| OpenSpec | all | `curl -fsSL https://openspec.dev/cli/install.sh \| OPENSPEC_VERSION=2.1.0 sh`, then re-run the bootstrap so the project gets `openspec/` and its CI check |
| graphify | all | `uv tool install graphifyy` then `graphify install` (Codex: add `--platform codex`), then `graphify update .` in the project |

**Adding graphify to a project set up without it:** re-run the bootstrap with
`--with-graphify`. It installs the CLI, builds the graph and updates the generated files —
but it never edits your `AGENTS.md`, so paste this section into it yourself:

```markdown
## Codebase knowledge graph (graphify)
After changing code, run `graphify update .` — it keeps `graphify-out/graph.json` current
and creates it the first time. When the graph exists:
- "how does X work / what calls Y / trace this flow" → `graphify query "<question>"`
- relationship between two things → `graphify path "<A>" "<B>"`
- focus on one concept → `graphify explain "<concept>"`
- Prefer these over broad grep/file dumps.
- Never commit `graphify-out/` (generated, gitignored).
```

## Keeping it current, and removing it

```bash
~/.ai-dev-kit/update.sh .
```

Moves the OpenSpec CLI to the version the project's CI check names, updates the
Superpowers and ponytail plugins in Claude Code, upgrades graphify and rebuilds the graph
where enabled, removes what an older kit version left behind, and refreshes the kit's own
files in the project. A file you wrote, or one of the kit's that you edited, is kept, and
one you removed is not brought back (running the bootstrap again does that). `--dry-run`
previews. From an agent: `/update-tools`.

```bash
~/.ai-dev-kit/uninstall.sh .
```

Removes the files the kit created in the project (it keeps a manifest), restores every
file it backed up, and strips its blocks from `.gitignore` and `CLAUDE.md` and its keys
from `.claude/settings.json`. `--dry-run` previews. What it leaves, and what reaches
beyond the project:

| | What happens |
|---|---|
| `openspec/` — your specs | Never touched |
| A file the kit created and you then edited: a filled-in `AGENTS.md`, a roadmap with rows, a guide you changed | Kept |
| A file the kit cannot tell about: the `AGENTS.md` or `config.toml` of a project an older kit set up | Kept, with a note |
| A file the kit replaced with `--on-conflict=backup` | Your backup comes back. If you edited the kit's copy since, both stay |
| `.claude/settings.json` | The kit's key, and a model it pinned, are removed; your keys stay, a model you set yourself included. The file goes only if nothing of yours is in it |
| `graphify-out/` | Left. `--with-graphify` deletes it, unless it is tracked in git |
| The kit's Codex prompts in `~/.codex/prompts/` | Removed. They are user-global, so other projects using them lose them too; re-run setup there. A prompt you wrote yourself stays, and no backup is put over it |
| Superpowers, graphify | Left, unless you pass `--with-superpowers` / `--with-graphify` |
| ponytail, the OpenSpec CLI | Left. Remove with `claude plugin uninstall ponytail@ponytail` and `rm ~/.local/bin/openspec` |

## Good to know

- **ponytail and subagents.** `PONYTAIL_DEFAULT_MODE=off` is read when a session starts.
  ponytail before 4.10.3 kept the resulting mode in one file for the whole machine, so a
  subagent could run with the mode another project had left on. From 4.10.3 the mode is
  kept per project. Setup updates an installed ponytail and warns when it is still older.
- **The lanes are instructions.** Nothing but the CI check on `openspec/` stops an agent
  that ignores them. If Claude starts brainstorming on small work, name the lane in the
  request.
- **OpenSpec collects anonymous usage statistics** (command names and version, no paths or
  content; off in CI). Opt out with `openspec config set telemetry.enabled false`, or
  `OPENSPEC_TELEMETRY=0` / `DO_NOT_TRACK=1` in the environment.
- **graphify parses code locally** and sends nothing. It keeps a local log of the queries
  you run in `~/.cache/graphify-queries.log`; `GRAPHIFY_QUERY_LOG_DISABLE=1` turns that off.
  Only the richer `/graphify .` build, which reads docs and images, uses your agent's model.
- **Setup does not work around a refusal.** If Claude Code declines a plugin install
  (offline, or plugins are restricted on the machine), setup says so and prints the
  command instead of installing the plugin some other way.

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| "PONYTAIL MODE ACTIVE" at the start of a session | The session started before `.claude/settings.json` had the key, or you turned the mode on | Restart the session; check `env.PONYTAIL_DEFAULT_MODE` in `.claude/settings.json` |
| No "Lane: ..." line; Claude starts designing a one-line fix | The session predates the new `CLAUDE.md`, or `CLAUDE.md` has no workflow | Restart; `grep -c 'Pick a lane first' CLAUDE.md` should print 1 |
| The medium or large lane does nothing special | Superpowers is not installed | `claude plugin list`; install it as in the table above |
| `openspec: command not found` | The standalone installer put it in `~/.local/bin`, which is not on your PATH | Add `export PATH="$HOME/.local/bin:$PATH"` to your shell profile |
| Setup says another `openspec` comes first on your PATH | An older copy from Homebrew or npm | Put `~/.local/bin` first, or remove the other copy, so local checks match CI |
| CI fails on `openspec validate`, locally it passes | Different OpenSpec versions | `openspec --version` against the version in `.github/workflows/openspec-validate.yml`; re-run the bootstrap, which installs the one the file names |
| The CI check never runs on pushes | Its `branches:` line names a branch that is not your default | Correct that line; setup does not change it again |
| "Purpose section is too brief" after an archive | The delta that created the capability had no `## Purpose` | Write one of 50+ characters in `openspec/specs/<capability>/spec.md` |
| `git status` shows a changed `CLAUDE.md` or `.gitignore` after a bootstrap | A newer kit version changed the text of its managed block | Review the diff and commit the new block, so the next person's run changes nothing |
| `git status` shows changed guides or commands after your own re-run | The kit's template changed and you had not edited the file | Review and commit; or restore your version — once a file differs from what the kit wrote, it is not touched again |
| Codex ignores the model in `.codex/config.toml` | The project is not trusted | Trust it when Codex asks |
| graphify answers are out of date | The graph is from before your edits | `graphify update .` |
| graphify keeps coming back after a re-run | It was enabled for the project earlier, and that sticks | Re-run the bootstrap with `--no-graphify` |
| "'claude plugin install ...' failed ... not working around it" | Offline, or plugin installs are restricted on this machine | Run the printed command once you are online, or ask whoever manages Claude Code there |
| The OpenSpec CLI installed through npm crashes | Node is older than 22.20 | Use the standalone installer instead |

More: [what each agent reads](single-source-of-truth.md) · [design](DESIGN.md) ·
[test plan](test-plan.html) · the guides scaffolded into your project,
`docs/guides/develop-a-feature.md` and `docs/guides/test-a-feature.md`.
