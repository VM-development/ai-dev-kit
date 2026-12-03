# How to develop a feature

Three tools divide the work — **OpenSpec** owns the spec, **Superpowers** owns
execution, **ponytail** keeps the code minimal. This guide is the happy path;
the routing rules live in `AGENTS.md` → Development workflow.

## 0. Route by size

| Work | Path |
|---|---|
| Touches 3+ files, a schema, or an API shared between platforms | **OpenSpec change** (below) |
| Smaller | **Superpowers alone**: ask for the feature; it brainstorms → plans → TDD. Done. |

## 1. Propose (OpenSpec)

Not sure yet what to build? Start with `/openspec-explore` — it reads the code and
weighs options with you before anything is written. Then:

```text
/openspec-propose "user can reset password by email"     (Codex: $openspec-propose)
```

This creates `openspec/changes/<id>/` with `proposal.md` (why), `specs/`
(requirements + WHEN/THEN scenarios), `design.md` (technical approach), and
`tasks.md` (implementation checklist). Validate it:

```bash
openspec validate <id>
```

## 2. Review and approve

Read `proposal.md` and `design.md`. Edit until you agree with them — this is the
point of the spec layer: human and AI align **before** code exists. Then mark the
change approved by creating `openspec/changes/<id>/APPROVED.md` (any content —
e.g. "Approved <date>").

> With `--with-process-hooks` (Claude), that file is enforced: production-code
> edits are blocked on a branch whose change folder lacks `APPROVED.md`
> (`docs/` and `openspec/` stay editable; escape hatch `ADK_PROCESS_OFF=1`).

## 3. Implement (Superpowers executes, OpenSpec tracks)

Work on a branch named after the change id, in a worktree:

```text
/openspec-apply-change
```

Superpowers rules apply to every task in `tasks.md`: failing test first, then the
minimal code that passes (ponytail: reuse what exists, stdlib before dependencies,
shortest working diff), review before commit. Don't create a second plan or design
doc — `tasks.md` IS the task list; tick it off as you go.

## 4. Verify

```text
/verify-feature <id>
```

Deterministic checks first (format, lint, type check, security scan), then parallel
fresh-context review lenses + tests + real-device run + doc updates, ending in a
verdict plus `commit-message.md` and `pr-description.md` — written, not executed:
committing, pushing, and opening the PR stay with you.
See [test-a-feature.md](test-a-feature.md) for what runs here.

## 5. Ship and archive

Merge via your normal PR flow (the PR description is already written). Last step,
after the change is in:

```text
/openspec-archive-change
```

This moves the change to `openspec/changes/archive/<date>-<id>/` and folds its
deltas into the main specs — the specs now describe what the system does.

## Why the split

- **Spec drift dies in review, not in production** — disagreements about *what to
  build* surface in `proposal.md`, the cheapest possible place.
- **Fresh-context verification** (`/verify-feature`) catches what the implementing
  context cannot see about its own work.
- **ponytail throughout** keeps each step the smallest that works — including the
  spec: small work skips OpenSpec entirely.
