# Develop a feature

How a request becomes a pull request in this repository. Claude Code follows the same
rules from `CLAUDE.md`; this page is the version for people.

## Set up once

Inside the repository:

```bash
curl -fsSL https://raw.githubusercontent.com/sirinsoftware/ai-dev-kit/main/bootstrap.sh | bash -s -- --yes --agents=@@ADK_AGENTS@@
```

Then restart Claude Code. The command installs Superpowers, ponytail and the OpenSpec CLI
on your machine.
<!-- adk:graphify -->
It also installs graphify and builds the code graph in `graphify-out/`, which git ignores.
<!-- /adk:graphify -->
It keeps every file that is already committed here, so after it `git status` shows
nothing new. If it does, tell the team before committing anything.

## The tools, one job each

| Tool | Its job | How you meet it |
|---|---|---|
| OpenSpec | The main spec (`openspec/specs/`: what the system does today) and a folder per large change (`openspec/changes/<id>/`) | The `openspec` command. No `/openspec-*` skill is used |
| Superpowers | Design, plan, implementation, code review | Its skills start by themselves in the medium and large lanes; you answer the questions |
| ponytail | A review for over-engineering. It is off the rest of the time | `/ponytail-review` |
| `/security-review` | A security review of the diff | Built into Claude Code |
<!-- adk:graphify -->
| graphify | Finding things in the code | `graphify query "<question>"` |
<!-- /adk:graphify -->

## Pick a lane

| Lane | Use it for | What happens |
|---|---|---|
| Small | A bug fix, a UI, styling or copy change, a small refactor, a dependency bump: one area, about three files | Plain Claude Code: read the code, write a failing test where the logic is testable, make the change, run tests and lint |
| Medium | A contained behaviour change in one area that follows existing patterns | A short design discussion in chat, test-driven work in one session, a code review and `/ponytail-review` |
| Large | A new capability, a roadmap feature, or a change to a contract listed in `AGENTS.md` | The full pipeline: design, spec delta, plan, implementation by subagents, three reviews |
| Experiment | Trying an idea, or building two versions to compare. Only when you ask for it | Throwaway branches, no process, a decision at the end |

You do not have to name the lane. Claude picks one, says so in one line ("Lane: small,
because ...") and starts. To choose yourself, say it in the request: "small lane: ..." or
"do this as a large change". If the work turns out bigger than its lane, Claude stops
and says so.

A change to a risk area listed in `AGENTS.md` always gets a code review and
`/security-review`, whatever the lane.

## Example requests

- Small: "The Save button stays disabled after I rename a project. Fix it."
- Medium: "Let me sort the project list by the date of the last change."
- Large: "Build shared project access with Owner, Editor and Viewer roles (roadmap #12)."
- Experiment: "Experiment: build status updates with polling and with server-sent
  events, and compare. Better means fewer requests and less code."

Claude answers the first one with "Lane: small, because it is one bug in one component",
the second with "Lane: medium, because ...", and so on, and then works.

## What each lane leaves in the repository

| Lane | Files |
|---|---|
| Small | The code and its test. An edit to `openspec/specs/<capability>/spec.md` only if behaviour described there changed |
| Medium | The same; a spec edit is more likely |
| Large | `openspec/changes/<id>/` with `design.md`, `specs/<capability>/spec.md` (the delta) and `tasks.md`. Before the PR it is archived to `openspec/changes/archive/<date>-<id>/` and the delta is merged into `openspec/specs/` |
| Experiment | Nothing on the default branch except a row in `docs/decisions/DECISIONS.md`, and `docs/experiments/<topic>.md` if there is data worth keeping |

There is no `docs/superpowers/` folder: designs and plans live in the change folder.

## The medium lane, step by step

1. **Design in chat** (`superpowers:brainstorming`, kept short). A few questions, then an
   approach you agree to. Nothing is written to disk.
2. **Test-driven work** in the same session (`superpowers:test-driven-development`): a
   failing test, the code that passes it, the next test.
3. **Checks** (`superpowers:verification-before-completion`): Claude runs the commands
   from `test-a-feature.md` and shows their output before saying it is done.
4. **Reviews**: a code review (`superpowers:requesting-code-review`), then
   `/ponytail-review`. Findings are fixed before the PR.

## The large lane, step by step

The request "Build shared project access ..." gets the answer "Lane: large, because it is
a new capability and changes the auth model". Claude runs the commands below; they are
shown so that you can follow along or repeat a step by hand.

1. **Design.** Claude asks questions one at a time, proposes approaches, and writes the
   agreed design to `openspec/changes/<id>/design.md` on branch `feat/<id>`.

   ```bash
   git switch -c feat/shared-access
   openspec new change shared-access
   ```

2. **Spec delta.** What changes in the main spec goes to
   `openspec/changes/<id>/specs/<capability>/spec.md`. Claude reads the affected specs
   first and validates the result:

   ```bash
   openspec list --specs                               # the capabilities the main spec has
   openspec show accounts --type spec                  # one of them, before it changes
   openspec instructions specs --change shared-access  # the format of a delta
   openspec validate shared-access --strict
   ```

   A delta that creates a capability starts with a `## Purpose` of at least 50
   characters, then the requirements:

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

   You approve the design and the delta before any code is written.
3. **Plan.** `superpowers:writing-plans` writes `openspec/changes/<id>/tasks.md`: small
   tasks with complete code.
4. **Implementation.** `superpowers:subagent-driven-development`: a fresh subagent per
   task, each task reviewed, then a review of the whole branch.
5. **Reviews.** `/ponytail-review` for over-engineering, then `/security-review`.
6. **Before the pull request.** See below.

No `/openspec-*` skill is used here, even if the OpenSpec CLI has installed some on your
machine: Superpowers writes the design and the plan, and archiving is done with the
`openspec` command.

## How an experiment ends

Experiment branches (`exp/<topic>`) are never merged. The outcome is one row in
`docs/decisions/DECISIONS.md`: what was compared, which version won and why, or that the
idea is dropped. The winner is then built properly in the lane its size calls for. Its
code may be reused, but that lane's tests, spec and reviews are done before the PR.
Losing branches and worktrees are deleted.

## Before the pull request

1. Run the checks in `test-a-feature.md` for what the change touches. The reviews each
   lane needs are listed there too.
2. Append the work's decisions to `docs/decisions/DECISIONS.md`.
3. Large lane: archive the change on the branch, check the main spec, commit:

   ```bash
   openspec archive shared-access --yes
   openspec validate --all --strict
   git add openspec && git commit        # message per the commit rules in AGENTS.md
   ```

4. If the work advances a feature in `docs/roadmap.md`, set the row's status and link
   the archived change or the PR. Rows are never deleted.
5. Fill in the checklist in the PR template.

## Useful commands

| Command | Shows |
|---|---|
| `openspec list --specs` | The capabilities in the main spec |
| `openspec show <capability> --type spec` | One capability's requirements |
| `openspec list` | Changes in progress |
| `openspec validate --all --strict` | The check CI runs |
| `/ponytail-review` | What in the diff can be deleted or made simpler |
| `/security-review` | Security problems in the diff |
<!-- adk:graphify -->
| `graphify query "<question>"` | Where something is in the code |
| `graphify update .` | Rebuilds the code graph after changes |
<!-- /adk:graphify -->
