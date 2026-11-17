# Worked example — implement a feature with the full toolchain

A copy-paste prompt that drives **one feature through every tool ai-dev-kit sets up**:
OpenSpec (spec + approval), Superpowers / the `AGENTS.md` workflow (TDD execution),
ponytail (minimal code), and `/verify-feature` (post-code verification).

Works in Claude Code, Codex, or Copilot. Swap the feature in **bold** for your own.
(Codex invokes OpenSpec skills as `$openspec-propose`; Claude/Copilot use `/openspec-…`.)

## The prompt

```text
Implement rate limiting for our HTTP API. Follow our workflow — do not jump
straight to code.

1. Spec (OpenSpec). Run /openspec-propose "per-client rate limiting on the public
   API". The proposal must name the algorithm options (token-bucket vs
   sliding-window), the storage, and per-key strategy in design.md, and write
   WHEN/THEN scenarios for: normal traffic, a client at the limit, a client over
   the limit, and limiter-storage downtime. Run `openspec validate` on it.

2. Stop. I will review proposal.md and design.md, then create
   openspec/changes/<id>/APPROVED.md myself.

3. Implement (Superpowers + ponytail). /openspec-apply-change on a branch named
   after the change id, in a worktree. For every task in tasks.md: failing test
   first, then the minimum code that passes — reuse existing middleware helpers,
   stdlib before new dependencies. Tick tasks off as you go; no second plan doc.

4. Verify. /verify-feature <id> — deterministic checks, parallel fresh reviews,
   tests, the staging run from AGENTS.md Real device, doc updates. Leave
   commit-message.md + pr-description.md ready; commit and push nothing.

5. I merge; then run /openspec-archive-change so the specs absorb the change.
```

## What each tool does here

| Step | Tool | Role |
|---|---|---|
| 1–2 | **OpenSpec** | What to build, agreed on disk before code; `validate` keeps it structurally sound |
| 3 | **Superpowers** | How it gets built: worktree, failing test first, review before commit |
| 3 | **ponytail** | How little gets built: shortest working diff, no new deps unneeded |
| 4 | **/verify-feature** | Fresh-context reviews ∥ tests ∥ device run ∥ docs; writes commit msg + PR text |
| 5 | **OpenSpec archive** | Specs end up describing what the system now does |

## Notes

- **Approval is yours.** The agent stops at step 2; `APPROVED.md` is the on-disk
  marker (with `--with-process-hooks`, Claude is hard-blocked from code edits
  until it exists).
<!-- adk:graphify -->
- **With graphify enabled** (`--with-graphify`), add to step 1: "orient first with
  `graphify query 'how do incoming HTTP requests flow and where is middleware
  registered'`", and close step 4 with `graphify update .`.
<!-- /adk:graphify -->
- **Want an HTML write-up of the result?** Add "...and give me an HTML report of the change"
  or run `/report-html` afterward (see `AGENTS.md` -> Output formats).
- **Adapt freely.** This is one ordering that uses every tool; the point is the
  habit: spec -> approve -> TDD minimal implementation -> fresh verification -> archive.
