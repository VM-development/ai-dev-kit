# Fixtures

`kit-39c24f2.tar.gz` is a whole project exactly as ai-dev-kit at commit `39c24f2` left
it: three agents, `--with-hooks --with-process-hooks`, no graphify, plus the `openspec/`
folder its `openspec init` created and the Codex prompts it wrote (under `.codex-home/`,
which the tests use as `CODEX_HOME`). `tests/lifecycle.sh` unpacks it to test the upgrade
of a project that an older kit set up, and `tests/drift.sh` checks that every file in it
that the current kit refreshes or retires is listed in `lib/legacy-sums.txt`.

It was produced by running that commit's own scaffolding step in a scratch folder with
every external CLI stubbed (`PROJECT_NAME=acme`, `ADK_DATE=2026-11-17`). It is a record of
what was published: do not edit it.
