---
status: accepted
---

# Chats use negotiated ACP extensions and answer native questions

Steering a running turn, background commands, context compaction and form requests are not in the ACP subset the hive used (ADR 0033). The Claude Code and Codex adapters offer them through extensions, some of them designed for JetBrains' client. Chats use an extension only when the adapter advertises it, and otherwise show an honest alternative. For chats, this supersedes the "Agent requests" rule of ADR 0033 that declines native questions. Runs keep that rule.

## Decision

- **Steer** uses `_session/steering` when advertised. Otherwise the message becomes a queued message. Enter steers and Ctrl+Enter always queues.
- **The queue belongs to the backend**, so it continues while the app is closed. A stopped or failed turn pauses it until the user resumes it. A queued message uses the model and effort selected when it starts.
- **Background commands** use the adapters' async-task extension for the list, live output, stop and finish notice. "Move to background" appears only if a real test proves an adapter supports it. Antigravity commands appear as ordinary tool calls.
- **Form requests** from MCP servers and native harness questions are shown in place of the composer and wait without a hive timeout.
- Extension payloads are parsed in `packages/acp_client/` and are optional: a missing or unreadable one falls back to the standard ACP fields.

## Consequences

- These extensions are controlled by the vendors and may change without an ACP version bump. The scripted fake agent covers both cases, with and without each extension.
