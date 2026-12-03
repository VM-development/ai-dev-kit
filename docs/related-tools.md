# Related tools — vetted catalog

Tools that fit ai-dev-kit's model: installable per agent
(Claude Code / Codex / Copilot), cross-agent where possible.

> Verified against primary sources (each tool's own repo / docs). The kit's
> defaults are [Superpowers](https://github.com/obra/superpowers) (design, plan,
> implementation, code review), [ponytail](https://github.com/DietrichGebert/ponytail)
> (over-engineering review), [OpenSpec](https://github.com/Fission-AI/OpenSpec) (the main
> spec and a record of each large change), on the [AGENTS.md](https://agents.md/) standard.

**Wired into setup** (reversible via `uninstall.sh`): the three defaults above, the
opt-in extras `--with-graphify` (code knowledge graph) and `--with-hooks` (Claude
guardrails), plus an
always-installed cross-agent `/security-audit` command (no API key). **Context7**
and **Serena** are *not* wired — add them manually if wanted. (Serena was evaluated
and dropped: heavy uv+Python+per-language-LSP footprint. GitHub's spec-kit was
replaced by OpenSpec as the spec layer.) Everything else below is reference/optional.

**Fit legend:** ⭐ strong add · ◯ optional/opt-in · ⛔ skip (why).

## ⭐ Strong adds — cross-agent, current, fill real gaps

| Tool | What it adds | Install | Agents |
|---|---|---|---|
| [OpenSpec](https://github.com/Fission-AI/OpenSpec) | Default spec layer (wired): the main spec in `openspec/specs/`, a folder per large change, `openspec validate --strict`, archive-into-specs | installed by setup at a pinned version (`openspec init --tools none`: the CLI only, no skills) | all (a CLI) |
| [Context7 MCP](https://github.com/upstash/context7) | Up-to-date, version-specific library docs/API examples injected at runtime — kills outdated/hallucinated APIs | Remote MCP URL `https://mcp.context7.com/mcp` (no install) | all (MCP) |
| [ponytail](https://github.com/DietrichGebert/ponytail) | Lazy-senior-dev skill (YAGNI, stdlib/native first). The kit uses its review, `/ponytail-review`, as the over-engineering review of the medium and large lanes, and switches its always-on mode off per project | installed by setup by default, through each agent's plugin CLI | all (plugin) |
| [Serena](https://github.com/oraios/serena) *(not wired — removed)* | LSP-backed semantic symbol nav + precise cross-file edits (40+ langs) — live intelligence vs. graphify's static graph | manual: `uvx --from git+https://github.com/oraios/serena serena-mcp-server` as an MCP entry (heaviest: uv+Python+LSP) | all (MCP) |
| [claude-code-security-review](https://github.com/anthropics/claude-code-security-review) | Diff-aware semantic vuln scan on PRs (first-party) | GitHub Action `anthropics/claude-code-security-review` | CI (needs `CLAUDE_API_KEY`; local `/security-review` uses Max instead) |

## ◯ Codebase intelligence / context (opt-in)

| Tool | What it adds | Install |
|---|---|---|
| [Repomix](https://github.com/yamadashy/repomix) | Pack a whole repo (local or remote) into one token-counted file for one-shot prompts | `npm i -g repomix` · `npx repomix` · `brew install repomix` |
| [Gitingest](https://github.com/coderamp-labs/gitingest) | Dump a *remote* GitHub repo into a prompt-friendly digest (graphify is local-only) | `pip install gitingest` → `gitingest <path-or-url>` |
| [Probe](https://github.com/probelabs/probe) | Local, embedding-free on-demand AST block retrieval for very large repos | `npx -y @probelabs/probe@latest mcp` |
| [CodeGraphContext](https://github.com/CodeGraphContext/CodeGraphContext) | Live MCP code-graph (tree-sitter) with file-watch re-index | `pip install codegraphcontext` → `codegraphcontext mcp setup` |

## ◯ Cross-agent infrastructure (opt-in)

| Tool | What it adds | Install |
|---|---|---|
| [rulesync](https://github.com/dyoshikawa/rulesync) | Generate/sync native rule + MCP + command files for 30+ tools from one source — could *replace* the kit's hand-wired fan-out | `npm i -g rulesync` → `rulesync generate` |
| [GitHub MCP Server](https://github.com/github/github-mcp-server) | Structured PR/issue/CI/security access from inside the agent (overlaps `gh`) | `claude mcp add github …` (needs PAT) or hosted remote |
| [Anthropic official marketplace](https://github.com/anthropics/claude-plugins-official) | Curated Claude Code plugins (pr-review-toolkit, commit-commands, …) | auto-available; `/plugin install <name>@claude-plugins-official` (Claude only) |
| [wshobson/agents](https://github.com/wshobson/agents) | Large multi-harness agent/skill marketplace; reimplements "one source → many agents" | `/plugin marketplace add wshobson/agents` (Claude/Codex/…) |

## ◯ Memory / context persistence (pick **one**)

| Tool | What it adds | Install |
|---|---|---|
| [agentmemory](https://github.com/rohitg00/agentmemory) | Tri-agent cross-session memory (working/episodic/semantic); long-running server | `npm i -g @agentmemory/agentmemory` (pre-1.0) |
| [mcp-memory-keeper](https://github.com/mkreyman/mcp-memory-keeper) | Session-continuity via SQLite (survive context resets) | `claude mcp add memory-keeper npx mcp-memory-keeper` |
| [mem0](https://docs.mem0.ai/platform/mem0-mcp) | Long-term semantic memory layer (hosted `mcp.mem0.ai/mcp` or self-host OpenMemory) | needs `MEM0_API_KEY` — **not** the archived `mem0ai/mem0-mcp` repo |

## ◯ Review / testing (opt-in)

| Tool | What it adds | Install |
|---|---|---|
| [CodeRabbit CLI](https://docs.coderabbit.ai/cli) | Terminal AI reviewer of local diffs (pre-commit), with a fix loop; Skills at [coderabbitai/skills](https://github.com/coderabbitai/skills) | `curl -fsSL https://cli.coderabbit.ai/install.sh \| sh` (account/paid tiers) |
| [mutation-testing skill](https://github.com/cskiro/claudex) | Injects mutants, re-runs tests, reports survivors (Claude Code skill) | `/plugin marketplace add cskiro/claudex` → `/plugin install mutation-testing@claudex` |
| [claude-code-hooks-mastery](https://github.com/disler/claude-code-hooks-mastery) | **Reference** for building Claude-side hook guardrails (deny `.env` reads, lint-on-edit) — reimplement, don't vendor | clone & study (Claude-only, no license) |

## ⛔ Skip (and why)

| Tool | Why skip |
|---|---|
| [BMAD-METHOD](https://github.com/bmad-code-org/BMAD-METHOD) | Heavyweight multi-persona SDLC that scaffolds its own per-tool files; clashes with the lean single-AGENTS.md model and competes with Superpowers |
| [Claude-Flow / Ruflo](https://github.com/ruvnet/ruflo) | Full swarm orchestrator (MCP daemon, 100+ agents) — wrong altitude; would dominate the kit; drops Copilot |
| [ChrisRoyse/CodeGraph](https://github.com/ChrisRoyse/CodeGraph) | Needs a running Neo4j; ~4 commits, no releases. Its "single Rust binary / 30+ langs / community detection" claims were **fabricated** (those are graphify's features) |
| [RepoMapper](https://github.com/pdavis68/RepoMapper) | Strict subset of graphify (symbol map only, no query/path/explain); stale, no PyPI |

## Fabrications the scout caught (don't re-suggest)
- **ChrisRoyse/CodeGraph** — not a dependency-free Rust binary; graphify's features were misattributed to it.
- **`mem0ai/mem0-mcp`** — archived/read-only since 2026-03; use the hosted endpoint or OpenMemory instead.
- Superpowers IS available in **both** Anthropic's official marketplace
  (`/plugin install superpowers@claude-plugins-official`, merged 2026-01-15) **and** the
  community `obra/superpowers-marketplace`. The kit installs from the community marketplace;
  the official path is a valid alternative. (An earlier note here that called the official
  path fake was itself wrong — corrected.)
- `pip install repomapper`, `brew install rulesync` — no such packages (use the installs above).

## Current wiring
- **Wired (default):** Superpowers, ponytail, OpenSpec; always-on `/security-audit`.
- **Wired (opt-in flags):** graphify (`--with-graphify`), Claude guardrail hooks (`--with-hooks`).
- **Not wired (add manually if wanted):** Context7 (one MCP entry; for fast-moving deps), Serena (heavy LSP footprint — removed).
- **Reference only:** the optional/skip tools above (Repomix, Gitingest, GitHub MCP, etc.).
