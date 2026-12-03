# Set up a new project from zero

One command wires a project for AI-assisted development with four tools —
**Superpowers**, **ponytail**, **OpenSpec**, and (optionally) **graphify** — across
Claude Code, OpenAI Codex, and GitHub Copilot. This guide takes an empty folder to a
working setup, shows how to check each tool, and explains how each one is used day to day.

Install facts below were checked against each tool's own docs in November 2026
(Superpowers 7, ponytail 5, OpenSpec 2.1, graphify 0.9). They move fast; when a command
here disagrees with a tool's README, the README wins.

## What you end up with

| Tool | Its job | Where it lives | How you reach it |
|---|---|---|---|
| [Superpowers](https://github.com/obra/superpowers) | **How work gets built**: clarify, plan, failing test first, review | Per-user agent plugin; nothing in the repo | Automatic: its skills trigger when you ask for work |
| [ponytail](https://github.com/DietrichGebert/ponytail) | **How little gets built**: reuse, stdlib and native features first, shortest diff | Per-user agent plugin; nothing in the repo | Automatic; `/ponytail`, `/ponytail-review`, `/ponytail-audit` |
| [OpenSpec](https://github.com/Fission-AI/OpenSpec) | **What gets built**, agreed on disk before code exists | `openspec` CLI on your machine; `openspec/` and `.agents/skills/openspec-*` in the repo | `/openspec-propose`, `/openspec-apply-change`, `/openspec-archive-change`; `openspec validate` |
| [graphify](https://github.com/Graphify-Labs/graphify) (optional) | **Where things are**: a code graph to query instead of grepping | `graphify` CLI on your machine; `graphify-out/` in the repo (gitignored) | `graphify query`, `graphify path`, `graphify explain`, `graphify update .` |

Around them the kit adds one `AGENTS.md` that all three agents read, ten slash commands
(`/verify-feature`, `/pr-review`, ...), two short guides in `docs/guides/`, and — if you
ask for them — Claude Code hooks that enforce guardrails.

## Before you start

| You need | Why | Check | If it is missing |
|---|---|---|---|
| macOS or Linux with bash | The kit is bash scripts | `bash --version` | On Windows use WSL |
| git | The bootstrap clones the kit; OpenSpec fetches its skills from GitHub | `git --version` | Install git |
| curl or wget | The one-line bootstrap | `curl --version` | Or clone the kit and run `./setup.sh` |
| At least one agent | The kit configures agents, it does not install them | `claude --version`, `codex --version` | [Claude Code](https://docs.claude.com/claude-code), [Codex](https://github.com/openai/codex); the Copilot cloud agent needs nothing local |
| python3 | Claude hooks are Python; the kit edits JSON with it | `python3 --version` | Install Python 3 |
| Node on your PATH | ponytail's always-on activation runs two small Node hooks | `node --version` | Without it ponytail's skills still work, the automatic activation stays quiet |
| uv | Only for graphify, which is a Python tool | `uv --version` | Setup offers to install it |

OpenSpec brings no runtime requirement of its own: setup installs it with Homebrew when you
have it, otherwise with OpenSpec's standalone installer (one file in `~/.local/bin`, no
Node). Its npm package is the last resort and needs Node 22.20 or newer. It does need git
and access to GitHub once, to fetch its skills.

## Step 1 — Create the project

```bash
mkdir my-project && cd my-project && git init
```

Start from a git repository: the setup is meant to be committed and shared, and the
optional process hooks key off the branch name.

## Step 2 — Run the bootstrap

Inside the project, with all four tools:

```bash
curl -fsSL https://raw.githubusercontent.com/sirinsoftware/ai-dev-kit/main/bootstrap.sh | bash -s -- --with-graphify
```

Variants of the same command:

```bash
# The three default tools, without graphify
curl -fsSL https://raw.githubusercontent.com/sirinsoftware/ai-dev-kit/main/bootstrap.sh | bash

# Everything: graphify plus the Claude guardrail and process hooks
curl -fsSL https://raw.githubusercontent.com/sirinsoftware/ai-dev-kit/main/bootstrap.sh | bash -s -- --with-all-extras

# No questions asked
curl -fsSL https://raw.githubusercontent.com/sirinsoftware/ai-dev-kit/main/bootstrap.sh | bash -s -- --yes --agents=claude,codex,copilot --with-graphify
```

No curl? Use `wget -qO-` in place of `curl -fsSL`.

The script asks a few questions (it reads the terminal even when piped). Defaults are safe:

| Question | Default | What "yes" does |
|---|---|---|
| Enable Claude Code / Codex / Copilot? | yes, each | Writes that agent's config and slash commands |
| Install Superpowers? | yes | Installs the plugin for Claude Code and the Copilot CLI; for Codex it prints the steps |
| Add the generated files to `.gitignore`? | no | Ignores the files the kit generates (`AGENTS.md`, `.claude/`, ...) so they stay out of git. `openspec/` and the OpenSpec skills are not covered |
| Set up optional extras? | no | Offers graphify and the Claude hooks (skipped when you passed a `--with-*` flag) |
| Install uv? / Build the code graph now? | yes | graphify only |
| `<file>` already exists ... Replace it? | no | Only when a file you already had collides with one the kit writes. "Yes" backs yours up to `<file>.adk-bak` first. With `--yes` that is what happens; `--on-conflict=skip` keeps yours instead |

What it then does, in order:

| # | Step | Command it runs | Result |
|---|---|---|---|
| 1 | Fetch the kit | `git clone` into `~/.ai-dev-kit` | `setup.sh`, `update.sh`, `uninstall.sh` live there |
| 2 | Check agents | `claude --version`, `codex --version` | A warning for any CLI it cannot find |
| 3 | Superpowers | `claude plugin marketplace add obra/superpowers-marketplace`, then `claude plugin install superpowers@superpowers-marketplace` (same pair with `copilot` for the Copilot CLI) | Plugin installed for your user. In Claude Code it is skipped when a copy is already installed, from either marketplace. Codex: see Step 3 |
| 4 | ponytail | `claude plugin marketplace add DietrichGebert/ponytail`, then `claude plugin install ponytail@ponytail`; Codex: `codex plugin marketplace add ...`, `codex plugin add ponytail@ponytail`; Copilot CLI: `copilot plugin install ponytail@ponytail` | Plugin installed for your user |
| 5 | OpenSpec | Installs the CLI, then `OPENSPEC_SKILLS_SCOPE=project openspec init --tools claude,codex,github-copilot` | `openspec/` plus six workflow skills in `.agents/skills/`, linked into `.claude/skills/` |
| 6 | graphify (flag) | `uv tool install graphifyy`, `graphify install`, `graphify update .` | CLI, the `/graphify` skill, and `graphify-out/` once there is code |
| 7 | Scaffold | Renders templates | `AGENTS.md`, `CLAUDE.md`, `.claude/`, `.codex/config.toml`, `.github/`, `docs/guides/`, a managed `.gitignore` block |

Two choices in step 5 are deliberate. OpenSpec 2.1 would install its skills machine-wide
by default; the kit keeps them **in the repo** so the team shares them through git and the
Copilot cloud agent (which cannot see your home folder) can read them. It also records
that choice as `skillsScope: project` in `openspec/config.yaml`, so OpenSpec never stops
to ask about it later.

Re-running the command is safe:

- An existing `AGENTS.md` is never touched, and neither is a
  `.github/workflows/copilot-setup-steps.yml` from an earlier run — both are yours to edit.
- In `.claude/settings.json` and `.codex/config.toml` only the model lines are refreshed;
  permissions, hooks or MCP servers you added stay.
- The slash commands, the guides and the kit's blocks in `CLAUDE.md` and `.gitignore` are
  regenerated.
- What was enabled stays enabled: hooks from an earlier run remain wired, and a project
  that uses graphify keeps it without the flag (`--no-graphify` turns it off).
- A file of your own that collides with a kit file is asked about, as in the table above.

## Step 3 — Finish inside the agents

A script cannot do these.

| Agent | Do this once |
|---|---|
| Claude Code | Restart running sessions (or `/reload-plugins`) so the plugins and OpenSpec skills load |
| Codex | Open the project and **trust** it, so `.codex/config.toml` applies. Run `/plugins`, search `superpowers`, choose Install Plugin. Run `/hooks` and trust ponytail's two hooks. Restart Codex so `/prompts:*` and the skills appear |
| Copilot | Pick the model in the task's model picker. In `.github/workflows/copilot-setup-steps.yml` replace the TODO with your toolchain, and commit it to the default branch |

## Step 4 — Check that everything is installed

| Tool | Check | You should see |
|---|---|---|
| Superpowers | `claude plugin list` | A `superpowers@...` entry, enabled. In a new session, asking for a feature gets questions first, not code |
| ponytail | `claude plugin list` | `ponytail@ponytail`, enabled. In a session, `/ponytail` reports the current level |
| OpenSpec CLI | `openspec --version` | A version number. "command not found" means `~/.local/bin` is not on your PATH |
| OpenSpec skills | `ls .agents/skills` | `openspec-propose`, `openspec-apply-change`, `openspec-archive-change`, `openspec-explore`, `openspec-update-change`, `openspec-sync-specs` |
| OpenSpec project | `openspec validate --all` | Exit code 0 on the fresh project |
| graphify | `graphify --version`; later `ls graphify-out` | A version; after the first code exists, `graph.json`, `GRAPH_REPORT.md`, `graph.html` |
| Kit files | `ls AGENTS.md CLAUDE.md .claude/commands` | The files, and ten commands |

On an empty project graphify has nothing to index, so `graphify-out/` stays empty until
you run `graphify update .` after the first code lands. That is expected.

## Step 5 — Describe the project, then commit

`AGENTS.md` is the one file you own. It has 18 `{{PLACEHOLDER}}` fields: the project
overview, tech stack, code standards, commit and PR formats, and the lint, type-check,
security and test commands that `/verify-feature` and `/pr-review` run.

- Project with code: run `/fill-agents`. The agent infers the fields from the repo; review the diff.
- Empty project: fill at least `{{PROJECT_OVERVIEW}}`, `{{TECH_STACK}}`, `{{TEST_COMMAND}}` and `{{FORMAT_COMMAND}}` by hand, and the rest as the project takes shape.

Then commit, so the team gets the same setup:

```bash
git add -A && git commit -m "chore: bootstrap ai-dev-kit"
```

| Committed (shared) | Ignored (yours) |
|---|---|
| `AGENTS.md`, `CLAUDE.md`, `.claude/`, `.codex/`, `.github/`, `.agents/skills/`, `openspec/`, `docs/guides/` | `graphify-out/`, `.ai-dev-kit-manifest`, `.ai-dev-kit-config`, `*.adk-bak`, `*.local.*` |

**A teammate joining later** has the repo files already and only needs the per-machine
tools. In their clone they run:

```bash
curl -fsSL https://raw.githubusercontent.com/sirinsoftware/ai-dev-kit/main/bootstrap.sh | bash -s -- --on-conflict=skip
```

Plugins and CLIs get installed; committed files stay untouched (the "keeping it, skipped"
lines are expected). No other flag is needed: graphify is picked up from the committed
`.gitignore` block, and the hooks arrive through git. If `git status` then shows changed
`openspec-*` skills, their OpenSpec CLI is a different version from the one that generated
them; commit the refresh or align the versions.

## How each tool is used

The three default tools answer different questions, and the kit tells every agent not to
answer one with another's tool:

| Question | Tool | Leaves behind |
|---|---|---|
| What are we building, and did we agree? | OpenSpec | `openspec/changes/<id>/`: `proposal.md`, `specs/`, `design.md`, `tasks.md` |
| In what order do we build it? | Superpowers | Tests written before the code they cover; reviewed commits |
| How much do we build? | ponytail | Less code |
| Where is the thing I need to change? | graphify | Answers from `graphify-out/graph.json` |
| Is it done? | `/verify-feature` (kit command) | `verify.md`, a commit message and a PR description, nothing committed |

**The routing rule** (it is written into `AGENTS.md`, so agents follow it): work that
touches three or more files, a schema, or an API shared between platforms gets an OpenSpec
change. Anything smaller uses Superpowers alone.

### Superpowers — the working order

You do not invoke it. When you ask for work, its skills run in sequence:

| Skill | When | What it does |
|---|---|---|
| `brainstorming` | Before building anything | Asks what you want and why, then plays its understanding back. Small changes are agreed in chat; projects get a written design |
| `using-git-worktrees` | After the design is approved | Creates an isolated workspace on a new branch and checks the tests pass there |
| `writing-plans` | With an approved design | Breaks the work into small tasks with exact file paths and checks |
| `subagent-driven-development` or `executing-plans` | With a plan | A fresh subagent per task with a review after each, or everything inline with one review at the end |
| `test-driven-development` | During implementation | Failing test, watch it fail, minimal code, watch it pass |
| `requesting-code-review` | Between tasks | Reviews against the plan; critical issues block progress |
| `finishing-a-development-branch` | When tasks are done | Verifies tests, offers merge / PR / keep / discard, cleans up the worktree |

For an OpenSpec change the first and third steps are already done on disk, so the kit
instructs agents to plan from the approved change folder and its `tasks.md` instead of
writing a second design or task list.

Where it runs: Claude Code, Codex and the Copilot CLI as a plugin. The Copilot cloud agent
and IDE chat cannot run plugins, so `AGENTS.md` spells the same order out for them.

### ponytail — the amount of code

Always on. Before writing code the agent stops at the first rung that holds: does this
need to exist, is it already in this codebase, does the standard library do it, a native
platform feature, an installed dependency, can it be one line — and only then the minimum
that works. It never cuts input validation, error handling, security or accessibility.

| You type | It does |
|---|---|
| *"add a date picker"* | `<input type="date">`, not a library |
| `/ponytail lite`, `full`, `ultra`, `off` | Sets the level; `/ponytail` alone reports it. Default `full` |
| `/ponytail-review` | Reviews the current diff: bugs, risk, and what to cut |
| `/ponytail-audit` | The same for the whole repo |
| `/ponytail-debt` | Lists the shortcuts it deferred, so "later" is not "never" |

`/verify-feature` uses `/ponytail-review` as its over-engineering lens.

### OpenSpec — the spec

A **change** is a folder under `openspec/changes/<id>/`. The agent writes it, you review
it, and code starts only after you agree.

| You type | It does |
|---|---|
| `/openspec-explore` | Optional. Thinks an idea through against your code before anything is written |
| `/openspec-propose "<what you want>"` | Creates the change: `proposal.md` (why), `specs/` (requirements with WHEN/THEN scenarios), `design.md` (how), `tasks.md` (checklist) |
| `openspec validate <id>` | Checks the change is structurally sound. Exit 1 on errors. Also runs in CI when `openspec/` changes |
| *(you)* create `openspec/changes/<id>/APPROVED.md` | Marks it approved. A kit convention, not an OpenSpec feature; any content will do |
| `/openspec-apply-change` | Implements `tasks.md`, ticking tasks off |
| `/openspec-archive-change` | Moves the change to `openspec/changes/archive/<date>-<id>/` and merges its requirements into `openspec/specs/` |

`openspec list` shows open changes; `openspec show <id>` prints one.

### graphify — the map (optional)

`graphify update .` parses the code locally (no model, no API key) into
`graphify-out/graph.json`. With graphify enabled, `AGENTS.md` tells agents to query it
before grepping and to refresh it after edits.

| Command | Use it for |
|---|---|
| `graphify query "how does login reach the database"` | Orienting before a change |
| `graphify path "UserService" "DatabasePool"` | How two things are connected |
| `graphify explain "RateLimiter"` | One concept and its neighbours |
| `graphify update .` | After changing code. Also builds the first graph |
| `/graphify .` in the agent | The richer build that also reads docs, PDFs and images, using the agent's model |

The cost: a Python dependency, and a graph that is only as fresh as the last
`graphify update .`.

### How the agents differ

| | Claude Code | Codex | Copilot |
|---|---|---|---|
| Reads `AGENTS.md` | Through `CLAUDE.md` (`@AGENTS.md`) | Natively | Natively, plus `.github/copilot-instructions.md` |
| OpenSpec skills | `/openspec-propose` | `$openspec-propose` (the slash form is not recognized) | `/openspec-propose` |
| Kit commands | `/verify-feature` | `/prompts:verify-feature` | `/verify-feature` in IDE chat; the cloud agent follows `AGENTS.md` |
| ponytail commands | `/ponytail-review` | `$ponytail:ponytail-review` | Copilot CLI: `/ponytail:ponytail-review`; elsewhere the rules arrive through `AGENTS.md` |
| graphify skill | `/graphify .` | `$graphify` | The CLI commands |
| Hooks (guardrails, approval gate) | Yes | No | No |

## A first feature, end to end

Small change — say, a `--verbose` flag. Ask for it. Superpowers asks its questions, agrees
the design in chat, writes the failing test, then the code; ponytail keeps it to the flag
and nothing else. No OpenSpec change is created.

Sizable feature — paste this, swapping the feature for yours:

```text
Implement rate limiting for our HTTP API. Follow our workflow; do not jump straight to code.

1. Spec. Run /openspec-propose "per-client rate limiting on the public API". design.md
   must name the algorithm options, the storage and the per-key strategy; specs/ must
   have WHEN/THEN scenarios for normal traffic, a client at the limit, a client over the
   limit, and limiter-storage downtime. Run `openspec validate` on it.
2. Stop. I will review proposal.md and design.md and create APPROVED.md myself.
3. Implement. /openspec-apply-change on a branch named after the change id, in a
   worktree. For every task in tasks.md: failing test first, then the minimum code that
   passes. Tick tasks off as you go; no second plan document.
4. Verify. /verify-feature <id>. Leave the commit message and PR description ready;
   commit and push nothing.
5. I merge, then run /openspec-archive-change.
```

| Step | Tool | What happens |
|---|---|---|
| 1 | OpenSpec | The change folder appears; `openspec validate` keeps it well-formed |
| 2 | You | You edit the proposal until you agree, then create `APPROVED.md` |
| 3 | Superpowers + ponytail | Worktree, test first, minimal code, review before each commit |
| 4 | `/verify-feature` | Format, lint, type check and security scan; then fresh-context reviews, the test suite, the real-device run and doc updates in parallel; a verdict; `commit-message.md` and `pr-description.md` |
| 5 | OpenSpec | The change is archived and `openspec/specs/` now describes what the system does |

With graphify, start step 1 with *"orient first with `graphify query '...'`"* and end
step 4 with `graphify update .`. Codex users type `$openspec-propose` and
`/prompts:verify-feature`.

Name the branch exactly like the change id. With `--with-process-hooks`, Claude Code is
blocked from editing code on a branch whose `openspec/changes/<branch>/` folder has no
`APPROVED.md` (`docs/` and `openspec/` stay editable; `ADK_PROCESS_OFF=1` bypasses it),
and refuses to end a session while the last `/verify-feature` recorded red tests.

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
| OpenSpec | all | `curl -fsSL https://openspec.dev/cli/install.sh \| sh` (or `brew install openspec`), then re-run the bootstrap so the project is initialized with the right scope and gets its CI check |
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

Upgrades the OpenSpec CLI the way it was installed and refreshes the project's skills,
updates the Superpowers and ponytail plugins in Claude Code, upgrades graphify and
rebuilds the graph where enabled, and removes anything an older kit version left behind.
`--dry-run` previews. From an agent: `/update-tools`.

```bash
~/.ai-dev-kit/uninstall.sh .
```

Removes the files the kit created in the project (it keeps a manifest), restores every
file it backed up, and strips its blocks from `.gitignore`, `CLAUDE.md` and
`.claude/settings.json`. `--dry-run` previews. What it leaves, and what reaches beyond
the project:

| | What happens |
|---|---|
| `openspec/` — your specs | Never touched |
| The `openspec-*` skills | Removed only if the kit's own `openspec init` put them there; skills the project already had are left |
| `graphify-out/` | Left. `--with-graphify` deletes it, unless it is tracked in git |
| The kit's Codex prompts in `~/.codex/prompts/` | Removed. They are user-global, so other projects using them lose them too; re-run setup there |
| Superpowers, graphify | Left, unless you pass `--with-superpowers` / `--with-graphify` |
| ponytail, the OpenSpec CLI | Left. Remove with `claude plugin uninstall ponytail@ponytail` and the way OpenSpec was installed |

## Good to know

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
| No `/ponytail` or Superpowers behaviour after setup | The session started before the plugins were installed | Restart the agent or `/reload-plugins`; confirm with `claude plugin list` |
| `openspec: command not found` | The standalone installer put it in `~/.local/bin`, which is not on your PATH | Add `export PATH="$HOME/.local/bin:$PATH"` to your shell profile |
| "openspec init failed" during setup | git missing, or no access to GitHub: OpenSpec fetches its skills from there | Fix access, re-run the bootstrap |
| `/openspec-propose` missing in Claude Code | The links in `.claude/skills/` are missing | `openspec update` in the project, then restart Claude Code |
| Codex ignores `/openspec-propose` | Codex invokes skills with `$` | `$openspec-propose` |
| Codex ignores the model in `.codex/config.toml` | The project is not trusted | Trust it when Codex asks |
| OpenSpec skills are in `~/.agents/skills`, not the repo | `openspec init` was run by hand without the scope | `OPENSPEC_SKILLS_SCOPE=project openspec init --tools claude,codex,github-copilot` |
| Claude says a "process gate" blocked an edit | The branch's OpenSpec change has no `APPROVED.md` | Review the change and create `APPROVED.md`, or `ADK_PROCESS_OFF=1` |
| graphify answers are out of date | The graph is from before your edits | `graphify update .` |
| graphify keeps coming back after a re-run | It was enabled for the project earlier, and that sticks | Re-run the bootstrap with `--no-graphify` |
| "'claude plugin install ...' failed ... not working around it" | Offline, or plugin installs are restricted on this machine | Run the printed command once you are online, or ask whoever manages Claude Code there |
| The OpenSpec CLI installed through npm crashes | Node is older than 22.20 | Use the standalone installer instead |

More: [what each agent reads](single-source-of-truth.md) · [design](DESIGN.md) ·
[test plan](test-plan.html) · the guides scaffolded into your project,
`docs/guides/develop-a-feature.md` and `docs/guides/test-a-feature.md`.
