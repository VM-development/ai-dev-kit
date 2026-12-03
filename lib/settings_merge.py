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
  settings_merge.py remove <settings.json> [--owned] [--model NAME | --any-model]

--owned       the kit created the file (it is in the manifest).
--model NAME  add: pin this model. remove: the model the kit pinned; a different one in
              the file is yours and stays.
--any-model   remove: whatever model the file holds is the kit's (an older kit always
              pinned one in the file it created).

remove takes out what the kit put in - the "off" key, its model - and keeps what you
changed or added since. It prints one word for the caller's log:
  restored     your original file is back, from the backup (same bytes)
  removed      the kit created the file and nothing of yours was in it
  kept         the kit's keys are out, yours stay
  kept-both    as kept, and the backup of your original is still there: an older kit had
               replaced your file, and you added to its copy since
  unparsable   the file is not a JSON object; nothing was touched
  (nothing)    there was nothing of the kit's to take out
Exit status 0 unless the arguments are wrong.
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


def remove(path, owned, kit_model, any_model):
    bak = path + ".adk-bak"
    if not os.path.exists(path):
        if os.path.exists(bak):              # you deleted the merged file: your original comes back
            os.replace(bak, path)
            return "restored"
        return ""
    data = load(path)
    if data is None:
        return "unparsable"
    original = load(bak) if os.path.exists(bak) else None
    before = json.dumps(data, sort_keys=True)
    env = data.get("env")
    kits_model = "model" in data and (any_model or (kit_model is not None and data["model"] == kit_model))

    if owned:
        # The kit created this file: its "off" key and its model go.
        if isinstance(env, dict) and env.get(KEY) == "off":
            del env[KEY]
            if not env:
                del data["env"]
        if kits_model:
            del data["model"]
        yours = set(data) - {"$schema"}
        if os.path.exists(bak):              # an older kit had replaced your file
            if not yours:
                os.replace(bak, path)
                return "restored"
            save(path, data)
            return "kept-both"
        if not yours:
            os.remove(path)
            return "removed"
        if json.dumps(data, sort_keys=True) != before:
            save(path, data)
        return "kept"

    # Your file, merged into: put the kit's two keys back to what your original had.
    if original is None:
        return ""
    old_env = original.get("env")
    if isinstance(env, dict) and env.get(KEY) == "off" and not (isinstance(old_env, dict) and old_env.get(KEY) == "off"):
        if isinstance(old_env, dict) and KEY in old_env:
            env[KEY] = old_env[KEY]
        else:
            del env[KEY]
            if not env and "env" not in original:
                del data["env"]
    if kits_model:
        if "model" in original:
            data["model"] = original["model"]
        else:
            del data["model"]
    if data == original:
        os.replace(bak, path)                # nothing else changed: the same bytes as before
        return "restored"
    save(path, data)
    os.remove(bak)
    return "kept"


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
        print(remove(path, owned, model, "--any-model" in args))


if __name__ == "__main__":
    main()
