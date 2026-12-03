#!/usr/bin/env python3
"""Add or remove ai-dev-kit's hooks in a .claude/settings.json.

Idempotent and surgical: it only ever touches PreToolUse/Stop entries whose command
points at one of the kit's own hook scripts, by name - user hooks, also ones kept in
.claude/hooks/, and other settings are preserved, and a file with nothing to change is
not rewritten.

Usage:
  hooks_merge.py <settings.json>            # wire the guardrail hooks
  hooks_merge.py --retire <settings.json>   # strip only the retired process hooks
  hooks_merge.py --remove <settings.json>   # strip ALL kit hooks (uninstall)

Adding is declarative: every kit entry is stripped first (so the process hooks an older
kit version wired go too), then the guardrail entries are written.
"""
import json
import os
import shutil
import sys

GUARD = "$CLAUDE_PROJECT_DIR/.claude/hooks"
GUARD_ENTRIES = [
    {"matcher": "Bash",
     "hooks": [{"type": "command", "command": f"{GUARD}/guard-bash.py"}]},
    {"matcher": "Read|Edit|Write|MultiEdit",
     "hooks": [{"type": "command", "command": f"{GUARD}/guard-paths.py"}]},
]
# Hooks an older kit version wired and this one no longer ships.
RETIRED = (f"{GUARD}/process-gate.py", f"{GUARD}/process-stop.py")
# The kit's scripts, by name: any other hook in .claude/hooks/ is yours.
KIT_SCRIPTS = (f"{GUARD}/guard-bash.py", f"{GUARD}/guard-paths.py") + RETIRED


def commands(entry):
    if not isinstance(entry, dict):
        return []
    return [str(h.get("command", "")) for h in entry.get("hooks", []) if isinstance(h, dict)]


def is_kit_entry(entry):
    return any(k in c for c in commands(entry) for k in KIT_SCRIPTS)


def is_retired_entry(entry):
    return any(r in c for c in commands(entry) for r in RETIRED)


def main():
    args = sys.argv[1:]
    remove = "--remove" in args
    retire = "--retire" in args
    positional = [a for a in args if not a.startswith("--")]
    if not positional:
        sys.exit("hooks_merge: missing settings.json path")
    path = positional[0]

    if not os.path.exists(path):
        if remove or retire:
            sys.exit(0)            # nothing to strip
        data = {}
    else:
        try:
            with open(path, encoding="utf-8") as f:
                data = json.load(f)
        except (ValueError, OSError):
            data = None
        if not isinstance(data, dict):
            # Malformed or unexpected shape: never overwrite the user's content
            # with `{}`. Back it up once and leave the file untouched.
            bak = path + ".adk-bak"
            if not os.path.exists(bak):
                try:
                    shutil.copy2(path, bak)
                except OSError:
                    pass
            sys.stderr.write(
                "hooks_merge: %s is not a valid JSON object; left unchanged "
                "(backup at %s).\n" % (path, bak))
            sys.exit(0)

    before = json.dumps(data, sort_keys=True) if os.path.exists(path) else None

    hooks = data.get("hooks")
    if not isinstance(hooks, dict):
        hooks = {}

    drop = is_retired_entry if retire else is_kit_entry
    for key, additions in (("PreToolUse", [] if remove or retire else GUARD_ENTRIES),
                           ("Stop", [])):
        cur = hooks.get(key)
        cur = [e for e in cur if not drop(e)] if isinstance(cur, list) else []
        cur.extend(additions)
        if cur:
            hooks[key] = cur
        else:
            hooks.pop(key, None)

    if hooks:
        data["hooks"] = hooks
    else:
        data.pop("hooks", None)

    if json.dumps(data, sort_keys=True) == before:
        return                     # nothing of ours to add or remove: leave the file's bytes alone

    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)
        f.write("\n")


if __name__ == "__main__":
    main()
