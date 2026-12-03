The five files that ai-dev-kit at commit 39c24f2 wrote into a project and that later
versions replace (the two guides, the CI check) or retire (the two process hooks).
`tests/lifecycle.sh` builds a project "as that kit left it" from them, to test the
upgrade. Their checksums are among those in `lib/legacy-sums.txt` (`tests/drift.sh`
checks that). Do not edit them: they are a record of what was published.
