#!/usr/bin/env python3
"""ai-dev-kit process gate (PreToolUse: Edit|Write|MultiEdit).

Blocks production-code edits while the branch's OpenSpec change is unapproved:
if openspec/changes/<branch>/ exists but contains no APPROVED.md, code edits are
denied (exit 2). docs/ and openspec/ stay editable, so the proposal, design,
tasks — and APPROVED.md itself — can always be written.

APPROVED.md is an ai-dev-kit convention, not an OpenSpec feature (OpenSpec has no
on-disk approval marker): the human reviews proposal.md/design.md and creates
APPROVED.md (any content) to unlock implementation.

Inert when: branch has no OpenSpec change folder, not a git repo, detached HEAD,
or ADK_PROCESS_OFF=1. Fails open on any error — a broken hook must never wedge
the session.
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
    cwd = data.get("cwd") or os.getcwd()
    path = ((data.get("tool_input") or {}).get("file_path") or "")
    if not path:
        sys.exit(0)
    rel = os.path.relpath(path, cwd) if os.path.isabs(path) else path
    # The spec itself and docs are always editable (that's where approval happens).
    for prefix in ("openspec", "docs"):
        if rel == prefix or rel.startswith(prefix + os.sep):
            sys.exit(0)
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
    change_dir = os.path.join(cwd, "openspec", "changes", branch)
    if not os.path.isdir(change_dir):
        sys.exit(0)              # this branch has no OpenSpec change -> inert
    if os.path.isfile(os.path.join(change_dir, "APPROVED.md")):
        sys.exit(0)              # approved -> allow
    print(
        f"ai-dev-kit process gate: openspec/changes/{branch}/ has no APPROVED.md.\n"
        f"Review proposal.md/design.md, then create openspec/changes/{branch}/APPROVED.md "
        "to unlock code edits (docs/ and openspec/ are always editable). "
        "Escape hatch: ADK_PROCESS_OFF=1.",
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
