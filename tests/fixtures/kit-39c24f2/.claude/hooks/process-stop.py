#!/usr/bin/env python3
"""ai-dev-kit red-build stop gate (Stop hook).

Refuses to end the session while the branch's verification state says the tests
are red. /verify-feature maintains openspec/changes/<branch>/.verify-state.json
({"tests": "green"|"red"}); no state file (or no OpenSpec change for this
branch) means no opinion — the hook is inert.

Loop-guarded via stop_hook_active; ADK_PROCESS_OFF=1 disables it; fails open on
any error.
"""
import json
import os
import subprocess
import sys


def main() -> None:
    if os.environ.get("ADK_PROCESS_OFF") == "1":
        sys.exit(0)
    try:
        data = json.load(sys.stdin)
    except (ValueError, OSError):
        sys.exit(0)
    if data.get("stop_hook_active"):
        sys.exit(0)              # already continuing because of this hook — never loop
    cwd = data.get("cwd") or os.getcwd()
    try:
        # --show-current (not rev-parse): works on an unborn branch (no commits yet).
        branch = subprocess.run(
            ["git", "branch", "--show-current"],
            cwd=cwd, capture_output=True, text=True, timeout=5,
        ).stdout.strip()
    except Exception:
        sys.exit(0)
    if not branch:
        sys.exit(0)              # detached HEAD or not a git repo -> inert
    state_path = os.path.join(cwd, "openspec", "changes", branch, ".verify-state.json")
    try:
        with open(state_path, encoding="utf-8") as f:
            state = json.load(f)
    except (OSError, ValueError):
        sys.exit(0)              # no state -> not in verified work -> inert
    if not isinstance(state, dict) or state.get("tests") != "red":
        sys.exit(0)
    print(
        "ai-dev-kit stop gate: the last /verify-feature run recorded RED tests "
        f"(openspec/changes/{branch}/.verify-state.json). Fix the build or record "
        "the honest state before stopping. Escape hatch: ADK_PROCESS_OFF=1.",
        file=sys.stderr,
    )
    sys.exit(2)


if __name__ == "__main__":
    try:
        main()
    except SystemExit:
        raise
    except Exception:
        sys.exit(0)              # fail open
