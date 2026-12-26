---
status: accepted
---

# A question to the human never expires

The hive already waits forever for an `ask_human` answer, but the harness gives up first and the agent continues without it. Claude Code documents that it moves an MCP call to the background after 2 minutes and fails a silent stdio call after 30 minutes; Codex defaults to 300 seconds per call. An unanswered question must stop the work in chats and runs until the human answers or stops it. This refines ADR 0019.

## Decision

- Each harness profile starts its process with the settings that lift these limits for the `hive` server only, or for the process when the harness has no per-server setting. It never edits the user's global limits. The Antigravity limit is unknown and must be measured.
- Where a harness limit cannot be lifted, `hive-mcp` keeps the call alive with progress notifications if the harness honors them. If neither works, the limit is reported to the user as a known gap.
- **After a backend restart**, a pending chat question stays on screen. Its answer is sent as a new message in the resumed session, together with the question. Runs keep the recovery of ADR 0019.
