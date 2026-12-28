---
status: accepted
---

# A question to the human never expires

The hive already waits forever for an `ask_human` answer, but the harness gives up first and the agent continues without it. An unanswered question must stop the work in chats and runs until the human answers or stops it. This refines ADR 0019.

## Decision

- Each harness profile starts its process with the settings that lift these limits for the `hive` server only, or for the process when the harness has no per-server setting. It never edits the user's global limits.
- Where a harness limit cannot be lifted, `hive-mcp` keeps the call alive with progress notifications if the harness honors them. If neither works, the limit is reported to the user as a known gap.
- **After a backend restart**, a pending chat question stays on screen. Its answer is sent as a new message in the resumed session, together with the question. Runs keep the recovery of ADR 0019.

## Measured limits and how they are lifted

Measured on 2026-12-26, see `docs/research/acp-harness-findings.md`. This replaces the first version's assumptions: a move to the background after 2 minutes on Claude Code, one timeout on Codex, and an unknown limit on Antigravity.

| Harness | Limit | Setting |
|---|---|---|
| Claude Code (ACP and headless) | 30 minutes without a response and about 28 hours in total, both documented. The move to the background does not happen in ACP sessions | Process environment: `CLAUDE_CODE_MCP_TOOL_IDLE_TIMEOUT=0`, and `MCP_TOOL_TIMEOUT` at about 23 days, because it has no "never". `CLAUDE_CODE_MCP_AUTO_BACKGROUND_MS=0` is a guard. They apply to every MCP server of that process |
| Codex (ACP and headless) | 300 s. In its code mode the model also polls the open call and ends the turn | `tool_timeout_sec` of one year **and** the `hive` tools as direct tools (`direct_only_tool_namespaces`), through `CODEX_CONFIG`, or `-c` flags in headless mode |
| Antigravity | 180 s. It ignores progress notifications | `timeoutSeconds: -1`, read only from a file: `.agents/mcp_config.json` in a hive-owned folder passed with `--add-dir` |
| Gemini CLI | 10 minutes, from its code | **Known gap**, not lifted. Its card on the Harnesses page says so |

A terminal node runs a command the user chose, so its limits are the user's.
