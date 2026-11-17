# How to test a developed feature

Run `/verify-feature <branch-or-change-id>` after implementation. This guide
explains what it does and how to configure the lanes. The command is the single
post-code pipeline: deterministic checks → parallel review lenses + test lanes →
mechanical join → commit message + PR description (nothing committed or pushed).

## What runs

**Stage 0 — deterministic (always first).** The AGENTS.md Standards commands:
formatter, lint, type check, security scan. Tool findings are free; model time is
never spent on what a linter catches.

**Stage 1 — parallel lanes.**

| Lane | What it does | Needs |
|---|---|---|
| Review lenses 1–9 | fresh-context subagents, one lens each: correctness, security, standards + criteria map, over-engineering (`/ponytail-review` when installed), hardware safety, test coverage, performance, rollback/ops, cross-vendor (`codex exec`) | nothing — lenses degrade to "skipped (reason)" when their tool is absent |
| Tests | the `TEST_COMMAND` from AGENTS.md + any other suites it names | `TEST_COMMAND` filled in |
| Device / e2e | runs `REAL_DEVICE_TEST_SCRIPT` when `REAL_DEVICE_PREREQS` are met | the Real device section of AGENTS.md (below) |
| Docs | finds docs the diff makes wrong and applies the updates | nothing |

**Stage 2 — join.** Findings grouped by `file:line`; agreement across independent
lenses ranks first; disagreement with the cross-vendor lens is flagged, not
averaged away. Verdict: `PASS` / `FIX NEEDED` (one fix round, then re-check) /
`NEEDS_HUMAN`. With an OpenSpec change folder, `verify.md` and
`.verify-state.json` land there — the Stop hook (if enabled) refuses to end the
session on `"tests": "red"`.

**Stage 3 — on PASS:** `commit-message.md` + `pr-description.md` are written per
your AGENTS.md standards. Committing/pushing/PR stays with you.

## Configure real-device / e2e testing

Fill the **Real device / environment** section of `AGENTS.md`:

- `REAL_DEVICE_NOTES` — what the device/environment is (hardware, emulator,
  staging URL, device farm) and anything an agent must know about it. The
  hardware-safety review lens activates only when this is filled.
- `REAL_DEVICE_TEST_SCRIPT` — one command that runs the e2e suite there, e.g.
  `./scripts/e2e-device.sh` or `maestro test flows/`.
- `REAL_DEVICE_PREREQS` — what must be true for the script to work (device
  connected, simulator booted, staging reachable, secrets present).

The lane checks prereqs first and reports `skipped (<reason>)` when they're not
met — a skipped lane is visible in the verdict, never silently green.

## Deeper testing

For a target that needs its own test design (a parser, a money path, a protocol),
run `/deep-test <target>`: it enumerates the case matrix (boundaries, invalid
inputs, concurrency, failure injection), picks a technique per case, implements
the tests in your framework, and runs them — including real-device rows.
