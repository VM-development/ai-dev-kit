# acme-api — Agent instructions

> A worked example: what `AGENTS.md` looks like after setup and `/fill-agents`, for an
> imaginary TypeScript service (default install, optional extras off).

> **Single source of truth.** Every coding agent in this repo reads these rules.
> Codex and GitHub Copilot read this file (`AGENTS.md`) directly; Claude Code reads
> it through the `@AGENTS.md` import on the first line of `CLAUDE.md`. Edit this one
> file and all three stay in sync. Created with ai-dev-kit on 2026-11-17.

## Project overview
<!-- What is this project, who is it for, what does "done" look like? -->
acme-api is a TypeScript REST service for the Acme billing system. "Done" means:
endpoints documented in OpenAPI, tests green, no new linter/type errors.

## Tech stack & layout
<!-- Languages, frameworks, package manager, entry points, important directories. -->
- Node 22, TypeScript 5, Fastify, Prisma (PostgreSQL), Vitest. Package manager: pnpm.
- `src/routes/` HTTP handlers · `src/services/` logic · `src/db/` Prisma · `test/` mirrors `src/`.

## Standards
Follow these when writing code, committing, and opening PRs.

### Code
<!-- Style, naming, file organization, error handling, language version, what to avoid. -->
Strict TypeScript (`strict: true`). No `any` without a `// reason:` comment. Pure
functions in `src/services`; side effects only in routes/db. Errors as `AppError`.
- Formatter / style command: `pnpm format`
- Never commit secrets or generated artifacts.

### Commit messages
<!-- e.g. Conventional Commits: type(scope): summary. Give an example. -->
Conventional Commits: `type(scope): summary` (feat, fix, chore, refactor, test, docs).
Imperative mood, ≤72-char summary; body explains *why*. Example:
`fix(billing): round settlement amounts to 2 decimals`.

### Pull requests
<!-- Title format, size limits, required checks, when to split. -->
One concern per PR, < ~400 changed lines. Title = Conventional Commit summary. CI must pass.

PR description format (used by `/pr-review`):
```
## What & why
## Changes
## Testing
## Risks / rollout
Closes #<id>
```

### Code review
<!-- The rubric `/pr-review` and human reviewers apply: what to prioritize, what blocks a
merge, and any required approvals / CI gates. -->
Correctness first, then security, then these Standards, then maintainability. Every
finding cites `file:line` and a concrete failing case.
- Severity scale: blocker / major / minor / nit — blockers and majors must be resolved before merge.
- Required to merge: CI green (lint, type check, tests) and one approval from a CODEOWNER of the touched area.

### Static analysis — run and pass before opening a PR
- Lint: `pnpm eslint .`
- Type check: `pnpm tsc --noEmit`
- Security: `pnpm audit --prod`

### Tests
- Run the suite: `pnpm test`
- Coverage target: 85% lines on `src/services/**`

### Real device / environment
<!-- Hardware, emulator, staging env, or device farm + how to run there. -->
Validate against staging Postgres + a seeded tenant before merge.
- Run on real device/environment: `./scripts/test-on-staging.sh`
- Prerequisites: `STAGING_DATABASE_URL` set; VPN connected; `pnpm db:seed:staging` run once.

## Development workflow — how work is routed
Three tools divide the work; don't duplicate one with another.

**Route by size.** Write an **OpenSpec change** only when the work touches 3+ files,
a schema, or an API shared between platforms. Smaller work uses **Superpowers** alone
(brainstorm → plan → TDD → review).

**For OpenSpec changes:**
- OpenSpec owns **proposal, design, and archive**: `/openspec-propose` (Codex:
  `$openspec-propose`) creates `openspec/changes/<id>/` with `proposal.md`, `specs/`,
  `design.md`, `tasks.md`. Review happens there. Superpowers brainstorming and
  writing-plans must NOT create a second design doc or task list — plan from the
  approved change folder and its `tasks.md`.
- **Superpowers owns execution**: failing test first, review before commit, a
  worktree per change. Implement with `/openspec-apply-change`, working through
  `tasks.md`.
- **Archive as the last step**: `/openspec-archive-change` moves the finished change
  to `openspec/changes/archive/` and updates the main specs.
- `openspec validate --all` must pass (CI runs it on spec changes).

**ponytail rules apply throughout** implementation and review: the simplest solution
that works — reuse what exists, stdlib/native before dependencies, no unrequested
abstractions, shortest working diff.

**After implementation**, run `/verify-feature` (reviews, tests, device run, docs —
then a commit message and PR description, with nothing committed or pushed).

> The Copilot cloud agent can't run plugins, so for it the Superpowers steps above
> read as: clarify → plan small verifiable steps → failing test first → implement →
> self-review against Standards → run the checks.

## Reusable commands
ai-dev-kit installs these as native slash commands (where you enabled them):

| Command | Does | Invoke |
|---|---|---|
| `pr-review <pr-ref>`      | review → re-review → report → fix → PR description | Claude/Copilot `/pr-review` · Codex `/prompts:pr-review` |
| `progress-report <period>`| project progress report | `/progress-report` · `/prompts:progress-report` |
| `deep-test <target>`      | design + run an in-depth testing algorithm | `/deep-test` · `/prompts:deep-test` |
| `repeatable-task <task>`  | turn a recurring chore into a runbook | `/repeatable-task` · `/prompts:repeatable-task` |
| `security-audit <ref>`    | security review of a diff/area (no API key) | `/security-audit` · `/prompts:security-audit` |
| `report-html <topic/file>`| render a report/plan as a styled self-contained HTML file | `/report-html` · `/prompts:report-html` |
| `fill-agents`             | fill this file's `{{…}}` placeholders from repo evidence | `/fill-agents` · `/prompts:fill-agents` |
| `update-tools`            | upgrade the kit-installed tools | `/update-tools` · `/prompts:update-tools` |
| `review-fresh <ref>`      | fresh-context verdict review of a diff | `/review-fresh` · `/prompts:review-fresh` |
| `verify-feature <ref>`    | post-code verify: reviews ∥ tests ∥ device ∥ docs → commit msg + PR text | `/verify-feature` · `/prompts:verify-feature` |

(Copilot prompt files work in IDE chat only — the Copilot cloud agent follows this file instead.)
For Claude, the built-in `/security-review` also works on your Claude plan (no API key).

## Output formats
Reports and plans default to **Markdown** (terminal/PR/repo-friendly). When I ask for HTML
(say "as HTML", or use `/report-html`), produce one **self-contained** `.html` file — inline
`<style>` + vanilla `<script>`, no external deps, works offline — saved under `docs/reports/`.
Output raw HTML only (no Markdown, no prose outside the file).

**Style — Catppuccin Mocha (dark):** bg `#1e1e2e`, surface `#313244`, text `#cdd6f4`, muted
`#a6adc8`, accent `#cba6f7`, links `#89b4fa`, success `#a6e3a1`, warning `#f9e2af`. System
font stack ~16px, generous line-height, rounded corners, subtle borders.

**Use semantic HTML only where it aids comprehension** (don't force it): sticky table of
contents / anchor links for multi-section docs; styled zebra tables with a sticky header for
comparisons; `<progress>` or styled meters for any metric, score, or completion; inline SVG
for flows, architecture, or relationships; collapsible `<details>`, tabs, and copy-to-clipboard
on code blocks; styled code blocks plus callout/admonition boxes for notes and warnings.


## Guardrails
- Don't push, open PRs, or run destructive commands unless explicitly asked.
- Ask before adding dependencies or changing public interfaces.
- Treat `src/db/migrations/` as append-only; never edit a migration that has shipped.
