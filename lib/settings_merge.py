#!/usr/bin/env python3
"""Merge ai-dev-kit's keys into a .claude/settings.json, or take them out again.

The file is a merge target: it may be yours, with your own keys and layout. The kit adds
  env.PONYTAIL_DEFAULT_MODE = "off"   only when the key is absent (a mode you set stays)
  model = NAME                        only when --model is given
and leaves every other key alone. A file that needs no change is not rewritten, so a
committed one keeps its bytes. Before the first change to a file the kit did not create,
the original is copied to <file>.adk-bak.

Usage:
  settings_merge.py add    <settings.json> [--owned] [--model NAME]
  settings_merge.py remove <settings.json> [--owned]

--owned: the kit created the file (it is in the manifest).

remove undoes the merge and keeps what you changed since:
  - your file: the two keys go back to what the backup has. If that makes the file equal
    to the backup, the backup itself is put back (same bytes); otherwise your later
    edits stay and the backup is dropped.
  - the kit's file: the "off" key goes; the file is deleted if nothing of yours is in it.
Exit status 0 unless the arguments are wrong; a file that does not parse is left alone.
"""
import json
import os
import shutil
import sys

SCHEMA = "https://json.schemastore.org/claude-code-settings.json"
KEY = "PONYTAIL_DEFAULT_MODE"


def load(path):
    """The file as a dict; None when it is missing, unreadable or not a JSON object."""
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError):
        return None
    return data if isinstance(data, dict) else None


def save(path, data):
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")


def add(path, owned, model):
    if os.path.exists(path):
        data = load(path)
        if data is None:
            sys.stderr.write("settings_merge: %s is not a JSON object; left unchanged.\n" % path)
            return
    else:
        data = {"$schema": SCHEMA}
    before = json.dumps(data, sort_keys=True)
    env = data.setdefault("env", {})
    if isinstance(env, dict):
        env.setdefault(KEY, "off")
    if model:
        data["model"] = model
    if json.dumps(data, sort_keys=True) == before and os.path.exists(path):
        return
    if os.path.exists(path) and not owned and not os.path.exists(path + ".adk-bak"):
        shutil.copy2(path, path + ".adk-bak")
    save(path, data)


def remove(path, owned):
    bak = path + ".adk-bak"
    data = load(path)
    if data is None:
        return
    before = json.dumps(data, sort_keys=True)
    env = data.get("env")
    if owned:
        if os.path.exists(bak):              # an older kit replaced your file: put it back
            os.replace(bak, path)
            return
        if isinstance(env, dict) and env.get(KEY) == "off":
            del env[KEY]
            if not env:
                del data["env"]
        if set(data) <= {"$schema", "model"}:
            os.remove(path)
        elif json.dumps(data, sort_keys=True) != before:
            save(path, data)
        return
    original = load(bak)
    if original is None:                     # the kit never changed this file
        return
    if "model" in original:
        data["model"] = original["model"]
    else:
        data.pop("model", None)
    old_env = original.get("env")
    if isinstance(env, dict):
        if isinstance(old_env, dict) and KEY in old_env:
            env[KEY] = old_env[KEY]
        else:
            env.pop(KEY, None)
        if not env and not isinstance(old_env, dict):
            del data["env"]
    if data == original:
        os.replace(bak, path)
    else:
        save(path, data)
        os.remove(bak)


def main():
    args = sys.argv[1:]
    if len(args) < 2 or args[0] not in ("add", "remove"):
        sys.exit(__doc__)
    path, owned, model = args[1], "--owned" in args, None
    if "--model" in args:
        i = args.index("--model")
        if i + 1 >= len(args):
            sys.exit("settings_merge: --model needs a value")
        model = args[i + 1]
    if args[0] == "add":
        add(path, owned, model)
    else:
        remove(path, owned)


if __name__ == "__main__":
    main()
