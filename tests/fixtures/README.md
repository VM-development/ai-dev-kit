# Fixtures

`kit-39c24f2.tar.gz` is a whole project exactly as ai-dev-kit at commit `39c24f2` left
it: three agents, `--with-hooks --with-process-hooks`, no graphify, plus the `openspec/`
folder its `openspec init` created and the Codex prompts it wrote (under `.codex-home/`,
which the tests use as `CODEX_HOME`). `tests/lifecycle.sh` unpacks it to test the upgrade
of a project that an older kit set up, and `tests/drift.sh` checks that every file in it
that the current kit refreshes or retires is listed in `lib/legacy-sums.txt`.

`kit-04bda19-retired.tar.gz` holds four files that a still older kit (commit `04bda19`)
wrote and this one has retired: a delivery-process command and its Copilot prompt, a
critic agent, and `docs/delivery-process.md`. `tests/lifecycle.sh` uses it to check that
`update.sh` removes such a file while it is untouched and keeps it once it is edited;
`tests/drift.sh` checks it against `lib/legacy-sums.txt` as well.

Both were produced by running those commits' own scaffolding step in a scratch folder
with every external CLI stubbed (`PROJECT_NAME=acme`, `ADK_DATE=2026-11-17`). They are
records of what was published: do not edit them. Both are packed with a neutral owner
and no extended attributes (`tar --uid 0 --gid 0 --uname root --gname root --no-xattrs
--no-mac-metadata`), so an archive names nobody's account; `tests/drift.sh` checks that.
