Update ai-dev-kit's installed tools. Target: **__ARG__** (default: the current repo).

1. **Run the updater.** Execute the kit's script (omit the path argument to default to
   the current repo):
   ```
   bash "$HOME/.ai-dev-kit/update.sh" __ARG__
   ```
   It upgrades the OpenSpec CLI, refreshes the project's OpenSpec skills
   (`openspec update`), and removes anything a previous kit version left behind
   (old MCP entries, retired delivery-process commands).
<!-- adk:graphify -->
   It also upgrades graphify and rebuilds this project's graph.
<!-- /adk:graphify -->
   Show me its output. If the
   script isn't found, tell me to (re)install ai-dev-kit — it lives at `~/.ai-dev-kit`.

2. **Agent plugins.** A shell can't drive `/plugin`, so the script only prints
   instructions. Surface them, and for Claude Code offer to walk me through updating
   **Superpowers** and **ponytail** via `/plugin`.

3. **Report** what was upgraded (with versions if the output shows them), what was
   skipped (not installed or not enabled here), and any manual plugin step still
   pending. Don't install anything the script didn't, and don't push.
