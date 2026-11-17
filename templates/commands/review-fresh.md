Run a fresh-context verdict review of: **__ARG__** — a branch, a diff ref, or an
`openspec/changes/<id>` change id. If empty, use the current branch against `main`.

**This review must NOT share context with the session that wrote the code.** If you
are the implementing session, dispatch this whole command to a fresh subagent (give it
ONLY paths and this instruction — no narrative of how the code was written); in
Codex/Copilot, run it in a new session. A reviewer that shares the implementer's
context is a checklist, not a reviewer — Superpowers `requesting-code-review` covers
that pre-submit checklist role; this command produces the verdict.

Read `AGENTS.md` Standards first (Code review rubric, Code standards).

**Step 1 — Criteria before diff.** Read the acceptance criteria: for an OpenSpec
change, `openspec/changes/<id>/specs/` (requirements + scenarios) and `tasks.md`;
otherwise ask me for the criteria. Form your own expectation of what the change
should look like. Only THEN read the diff, and compare it against that expectation —
not against what the diff makes convenient to believe. This ordering is most of the
value of the command.

**Step 2 — Review the diff** in priority order: correctness (bugs, races, unhandled
errors, edge cases) → security → AGENTS.md standards (naming, style, error handling,
commits) → design/maintainability. Confirm how changed code is actually used (read
the callers) before flagging.
<!-- adk:graphify -->
(With a code graph: `graphify query`/`graphify path` to confirm usage faster.)
<!-- /adk:graphify -->

**Step 3 — Map every acceptance criterion** (each OpenSpec scenario's WHEN/THEN) to
the code satisfying it, or mark it unmet. An unmet criterion is a blocker regardless
of code quality.

**Step 4 — Findings discipline.** Every finding needs `path:line` and a concrete
triggering case. "Consider adding validation" is not a finding; "line 42 accepts a
negative quantity, which reaches the ledger and produces a negative balance" is.

Write `review.md` into the change folder (or print, if none): findings by severity
per the AGENTS.md scale, criterion map, and end with exactly one of
`APPROVE` / `REQUEST_CHANGES` / `NEEDS_HUMAN`. Do not modify code.
