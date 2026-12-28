---
status: superseded in part by ADR 0036 (Model and Effort), ADR 0042 (Antigravity concurrency) and ADR 0048 (native questions in chats)
---

# Run Antigravity, Claude Code and Codex through ACP

Running Antigravity in its print mode (`agy -p` with stream-json) is the usage pattern most exposed to Google's consumer Terms of Service. The Agent Client Protocol (ACP, JSON-RPC over stdio) is the integration path the vendors offer to editors. We run Antigravity, Claude Code and Codex through ACP. Gemini CLI and the PTY fallback keep ADR 0005. This supersedes ADR 0005 for those three harnesses.

## Decision

- **Harness mode per attempt.** Antigravity runs only in ACP mode (`agy acp`, minimum 1.5.0, below which the detector reports `outdated`). There is no runtime fallback to stream-json, because a fallback would keep the exposure we are leaving. Claude Code and Codex use ACP through the official adapters `@agentclientprotocol/claude-agent-acp` (minimum 0.113.0) and `@agentclientprotocol/codex-acp` (minimum 2.12.1). The user installs them (`npm i -g`), and the hive launches the `claude-agent-acp` and `codex-acp` executables from PATH, never through `npx`. Each attempt chooses its mode at start: ACP when the adapter is present and recent enough, the existing headless mode otherwise. An ACP attempt that fails is never retried in headless mode; normal retries and the node's fallback list apply. There is no per-node toggle and the workflow format does not change.
- **Abstraction.** An abstract `AcpHarnessNode` sits beside `HeadlessHarnessNode` (ADR 0006). Subclasses supply only the launch command and how options map: the category of the reasoning-level option and the ids of the bypass mode. Gemini CLI is not migrated.
- **Client package.** A hand-written ACP client lives in `packages/acp_client/`, a pure Dart package that depends on nothing in the project (very_good_analysis, own `AGENTS.md`, a row in the root Map). It holds JSON-RPC 2.0 framing, ACP message types and a client that runs over any pair of byte streams. The backend spawns the process and hands over the streams, so process and tree-kill logic stays in `backend/` (ADR 0009, ADR 0012). `shared/` gets no ACP types. The pub.dev ACP packages were rejected because they have low adoption and we need only a few methods.
- **Process model.** One process per node attempt: spawn, `initialize`, `session/new`, one `session/prompt`, then the client ends the process with a tree kill and confirms that the tree exited. That kill counts as a clean exit only after the prompt response; a crash before it does not. Closing stdin is never relied on, because agents with MCP servers do not exit. There is no process reuse and no `session/resume`: re-running after a backend restart (ADR 0019) starts a new session. Cancellation and timeouts first send `session/cancel`, then kill the tree.
- **MCP.** The global `hive` installs stay (ADR 0020). Each session also gets its own hive entry with the `HIVE_*` env. How it travels depends on the harness, because only then can its calls have no limit (ADR 0049, measured on 2026-12-26):
  - Claude Code: a `hive` entry in `session/new`, which wins over the global one.
  - Codex: a complete `mcp_servers.hive` in `CODEX_CONFIG`, merged with one the user already set. Codex skips a `session/new` entry whose name the user's own config has, even a broken one.
  - Antigravity: an entry named `hive_session` in a file in a hive-owned folder. The global entry wins over a file entry of the same name, and a `session/new` entry is loaded beside it under a generated name, so the tools were duplicated either way. The prompt names `hive_session`, and the process gets no run identity, so the global `hive` refuses a question at once.
- **Model and Effort.** The fields stay free-form. After `session/new`, the client sets the option in the model category, then the reasoning-level option, matching options by category rather than id. An unknown model fails the node with the agent's message and the values it offers. When `max` is not offered, the highest offered level is used, with a warning. A model without levels ignores Effort, with a warning. The Effort scale does not change.
- **Agent requests.** Every request from the agent gets an answer, so a turn never hangs. Unknown methods get `-32601`. Native question requests are declined, and the prompt tells the agent to use `ask_human`. Permission requests follow ADR 0034.
- **Leftovers.** `extraArgs` are still appended to the launch command. Flags that only work in headless mode now fail with the CLI's own error, and this break is documented. Results and attachments folders are passed with `--add-dir` where the CLI has it, and through `additionalDirectories` otherwise. Plan updates are shown as plain transcript text. Token counts are recorded only when the prompt response reports them, never estimated from `usage_update`, which reports context window use.
- **Antigravity concurrency.** (Superseded by ADR 0042.)
- **Transcripts.** `harness.antigravity` keeps its type id, and its interpreter still reads stored stream-json lines, so old runs keep rendering.

## Consequences

- ACP lowers but does not remove the risk of an Antigravity account suspension. The Antigravity harness card always shows a warning that cannot be dismissed. ACP is recommended, but not required, for Claude Code and Codex; their cards show the adapter's state and the install command, with no install button.
- Each Antigravity attempt takes about 8 to 9 s to start.
- Option ids, values and adapter versions are controlled by the vendors. Tests use a scripted fake ACP agent. A tagged smoke test against the real CLIs runs manually, never in CI, and real prompt turns are captured as fixtures with the owner's consent.
