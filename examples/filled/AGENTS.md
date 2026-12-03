# acme-api — Agent instructions

> A worked example: what `AGENTS.md` looks like after setup and `/fill-agents`, for an
> imaginary TypeScript service (default install, optional extras off).

> **Single source of truth.** Every coding agent in this repo reads these rules.
> Codex and GitHub Copilot read this file (`AGENTS.md`) directly; Claude Code reads
> it through the `@AGENTS.md` import on the first line of `CLAUDE.md`. Edit this one
> file and all three stay in sync. Created with ai-dev-kit on 2026-12-03.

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

### Hardware safety
<!-- Rules that hold in every lane, experiments included, whenever real hardware or a live
environment is touched: what to confirm first (which device is connected), what cannot be
undone, what must never be released from an experiment branch. Write "N/A" when the
project touches neither. -->
No hardware. For the live environments: never run a migration or a seed script against
production from a developer machine, and confirm `STAGING_DATABASE_URL` points at
staging before running `./scripts/test-on-staging.sh`. Nothing is deployed from an
`exp/` branch.

## Development workflow
With Claude Code, `CLAUDE.md` holds the full workflow and names the Superpowers skill for
each step. Below are the same four lanes in plain steps, for agents that cannot run those
plugins (Codex, Copilot), and the project lists every agent needs.

Pick the lane before starting and say so in one line ("Lane: small, because ..."), then
proceed without asking. If the request names a lane, use that one. If the work turns out
to be bigger than its lane, stop and say so.

| Lane | Use for | Steps |
|---|---|---|
| Small | Bug fix, UI, styling or copy change, small refactor, dependency bump: one area, about three files or fewer | Read the code involved, write a failing test first where the logic is testable, make the change, run the relevant tests and lint, re-read the diff |
| Medium | A contained behaviour change in one area that follows existing patterns | Agree a short design in chat (no design doc, no plan file); implement test-first in one session; run the checks; review the diff against Standards and for over-engineering |
| Large | A new capability, a `docs/roadmap.md` feature, or any change to a contract listed below | `openspec new change <id>` on branch `feat/<id>`; write `design.md` and the spec delta (`specs/<capability>/spec.md`) in `openspec/changes/<id>/`; a delta that creates a capability starts with a `## Purpose` section of at least 50 characters; `openspec validate <id> --strict`; the user approves both before any code; write the plan as `tasks.md` there; implement test-first; review the whole branch, then for over-engineering and security; `openspec archive <id> --yes` on the branch before the PR |
| Experiment | Only when asked: "experiment", "spike", "try both", "compare" | Throwaway `exp/<topic>` branches, never merged; no spec, no required reviews; record the outcome as a row in `docs/decisions/DECISIONS.md`, then build the winner in the lane its size calls for |

### Contracts
A change to any of these is a large-lane change, however small the diff.
<!-- What other code, other teams or stored data depend on: public or wire APIs, file and
message formats, database schema, auth model, deploy or release flow. -->
- The public REST API: `openapi.yaml` and every route under `src/routes/v1/`.
- The database schema: `prisma/schema.prisma` and `src/db/migrations/`.
- The auth model: API keys per tenant and the roles in `src/services/auth/roles.ts`.
- The webhook payloads sent to customers (`src/services/webhooks/`).

### Risk areas
A change that touches any of these gets a code review and a security review, whatever
its lane.
<!-- Where a mistake is expensive: auth and sessions, payments, data migrations, the deploy
or release path, anything written to a real device. -->
- Money: `src/services/billing/` and `src/services/settlement/`.
- Auth and tenant isolation: `src/services/auth/`, the `tenantId` filter in `src/db/`.
- Database migrations, and the deploy workflow in `.github/workflows/deploy.yml`.

### Rules for the small, medium and large lanes
- **Keep the main spec true.** `openspec/specs/` says what the system does today. If a
  small or medium change alters behaviour described there, edit that spec in the same PR;
  no change folder. After any spec edit `openspec validate --all --strict` must pass; CI
  runs the same check.
- **Before the PR:** the checks in `docs/guides/test-a-feature.md` pass; this work's
  decisions are appended to `docs/decisions/DECISIONS.md`; a `docs/roadmap.md` feature the
  work advances gets its new status and a link; the PR template's checklist is filled in.
- **Security review** means `/security-review` in Claude Code and `/security-audit`
  elsewhere.
- No `/openspec-*` skill is part of this workflow. Use the `openspec` CLI commands above.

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
| `verify-feature <ref>`    | optional deeper pass after coding: reviews ∥ tests ∥ device ∥ docs → commit msg + PR text | `/verify-feature` · `/prompts:verify-feature` |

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
