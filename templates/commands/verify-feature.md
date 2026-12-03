Verify implemented work: **__ARG__** — a branch or an `openspec/changes/<id>` change
id; if empty, the current branch (`git diff main...HEAD` plus uncommitted changes).

This is an optional deeper pass, thorough and expensive in tokens. No lane of the
workflow requires it: each lane names its own checks and reviews. Run it when I ask, for
a change that deserves a second look.

Read `AGENTS.md` first — Standards (all subsections) and Real device / environment.
If `openspec/changes/<id>/` exists for this work, its `specs/` + `tasks.md` are the
acceptance criteria and that folder receives the outputs below; otherwise use
`docs/reports/` and take criteria from the branch/PR description (ask if none).
Guide: `docs/guides/test-a-feature.md`. Report + fix only what's found; never push.

**Stage 0 — deterministic, before any model lane (cheap, sequential):**
1. Run the formatter (AGENTS.md Format command) and apply the result.
2. Run lint, type check, and the security scan (AGENTS.md Static analysis). Their
   failures become findings for free — no model time on what a tool catches.

**Stage 1 — parallel lanes.** In Claude Code: tests/device as background shell, every
review lens as a parallel fresh subagent, ALL dispatched in one message (sequential
dispatch correlates them). Each delegation contains PATHS ONLY — the diff ref, the
files, `AGENTS.md`, the criteria — never a narrative of how the code was written. In
Codex/Copilot: run the same lanes as separate self-contained passes.

Review lenses (each returns ONLY a findings table — `file:line | severity
(blocker/major/minor) | issue | concrete trigger | fix` — or "no findings" plus the
two areas it probed hardest; findings without a `file:line` and a trigger don't count):

| # | Lens | Hunts for |
|---|---|---|
| 1 | Correctness (top-tier model) | bugs, logic errors, races, unhandled errors, edge cases, off-by-ones |
| 2 | Security (top-tier) | injection, authz/authn gaps, secrets, unsafe input/output, deserialization, supply chain |
| 3 | Standards (mid-tier) | violations of AGENTS.md Code/Commit/Review rules; also: every acceptance criterion mapped to code, unmet = blocker |
| 4 | Over-engineering | `/ponytail-review` if the plugin is installed — its what-to-cut findings own this dimension (anything else it reports is extra evidence for the join); otherwise instruct the subagent: hunt ONLY slop, unneeded abstractions, deps where stdlib does it |
| 5 | Hardware safety (top-tier; ONLY if AGENTS.md Real-device section is filled) | irreversible flash/EEPROM writes, GPIO/power/thermal limits, watchdog handling, unrecoverable OTA/update paths, missing calibration bounds |
| 6 | Test coverage (mid-tier) | changed lines with no failing-test counterpart, untested error paths, weak assertions |
| 7 | Performance (mid-tier) | hot-path allocations, N+1 queries, blocking I/O, quadratic scans introduced by the diff |
| 8 | Rollback / ops (mid-tier) | migration reversibility, deploy order, flags, the point of no return |
| 9 | Cross-vendor | background `codex exec` review of the diff vs the criteria, if the codex CLI is installed |

Work lanes (alongside the lenses):

| Lane | What |
|---|---|
| Tests | The AGENTS.md test command + any other suites it names. |
| Device / e2e | Check the AGENTS.md Real-device prereqs; if met, run the real-device/e2e script against this work's scenarios. Not configured or prereqs unmet: record `skipped (<reason>)` — never silently pass. |
| Docs | Fresh mid-tier context: diff → find docs the change makes wrong (README, docs/, API refs, AGENTS.md tech stack) → APPLY the updates. |

**Stage 2 — join (mechanical; you are the correlated party).** Group findings by
`file:line`; ≥2 independent lenses on one location ranks first; cross-vendor
disagreement is the most informative row — flag it, and mark findings you'd overrule
as `disputed` instead of dropping them. Attach Stage-0 tool failures and the
test/device results (naming per scenario whether it ran against a running app or only
in unit tests). Write `verify.md` (in the change folder, else
`docs/reports/verify-<branch>.md`): verdict `PASS` / `FIX NEEDED` / `NEEDS_HUMAN`
(blockers force FIX NEEDED), ranked findings with lens origin, a per-lens one-liner so
silent lenses are visible, and what was NOT covered (lens skipped and why).

- `FIX NEEDED` → apply ONE fix round (TDD, per the findings), then re-run stage 0 +
  the affected lanes once. Still failing → `NEEDS_HUMAN` with the open findings.

**Stage 3 — finishing (only on PASS):**
1. **Commit message, no commit:** for anything uncommitted (formatting, doc updates,
   fix round), write `commit-message.md` next to `verify.md` per the AGENTS.md commit
   standard and leave the changes staged. Tell me the message is ready — do NOT run
   `git commit`.
2. **PR description:** write `pr-description.md` next to it per the AGENTS.md PR
   description format, from the actual diff: what changed, why, testing done (which
   scenarios ran, at which layer), risks. Do NOT open a PR, do NOT push.

Merge/PR mechanics stay with me (or Superpowers `finishing-a-development-branch`);
for an OpenSpec change, archiving (`openspec archive <id> --yes`, on the branch before
the PR) also stays with me.
End with: verdict, lane summary table, and where verify.md + the commit message + PR
description files are.
