# Test a feature

What has to pass before a pull request, and which reviews each lane needs.

## Checks

The commands themselves are in `AGENTS.md`, under "Standards": this table says which of
them a change needs.

| The change touches | Run |
|---|---|
| Code | The test suite ("Tests"), then lint and the type check ("Static analysis") |
| A risk area listed in `AGENTS.md` | Also the security scan ("Static analysis") |
| Something that runs on a real device or in a live environment | Also the run described under "Real device / environment", following "Hardware safety". It needs the hardware: run it yourself, or be there when Claude does |
| `openspec/` | `openspec validate --all --strict`. CI runs the same check on the PR |

Write the failing test first where the logic is testable. In the medium and large lanes
this is required (`superpowers:test-driven-development`).

## Reviews per lane

| Lane | Reviews |
|---|---|
| Small | Re-read the diff. No required review |
| Medium | `superpowers:requesting-code-review`, then `/ponytail-review` |
| Large | The whole-branch review that ends `superpowers:subagent-driven-development`, then `/ponytail-review`, then `/security-review` |
| Any lane, risk area | `superpowers:requesting-code-review` and `/security-review`. The risk areas are listed in `AGENTS.md` |

Fix what a review finds before moving to the next one.

## Optional deeper pass

`/verify-feature`, installed by ai-dev-kit, runs formatting, lint, several review passes
and the tests in parallel, and drafts a commit message and PR text. It is thorough and
costs many tokens; use it when a large change deserves a second look. No lane requires
it. Check the text it drafts against the commit and PR rules in `AGENTS.md`.

For a target that needs its own test design (a parser, a money path, a protocol),
`/deep-test <target>` lists the cases, writes the tests and runs them.
