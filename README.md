# Agentic Hive

A visual orchestrator for AI agents on the desktop. You build a workflow as a graph, and each node runs on the agent harnesses you already have installed and signed in: Claude Code, Codex, Gemini CLI, Antigravity CLI. A workflow can keep running on its own in the background.

> **Status:** early development. The backend foundation (server, WebSocket, SQLite, logging, configuration) exists; the graph engine and the app do not yet. Architecture decisions live in [`docs/adrs/`](docs/adrs/).

## Why it exists

Frameworks such as LangGraph solve agent orchestration, but they require writing and running code for each task, and they call model APIs directly (with their own keys and billing). Agentic Hive reuses what the user already pays for and configures: their own agent CLIs. The app only lays the track between them.

The product is not limited to software development. A workflow can research, write, review documents or process files. Any task that a terminal agent can do in a folder fits.

## How it works

```
┌──────────────────────┐   HTTP + WebSocket    ┌──────────────────────────────┐
│  Frontend (Flutter)  │ ◄──────────────────►  │  Backend (Dart + shelf)      │
│  graph editor,       │   Unix domain socket  │  graph engine, checkpoints   │
│  monitor, approvals  │                       │  (SQLite), MCP server        │
└──────────────────────┘                       └──────────────┬───────────────┘
                                                              │ Process / PTY
                                          ┌───────────────────┼───────────────────┐
                                          ▼                   ▼                   ▼
                                    claude-agent-acp    codex-acp             agy acp  ...
                                          └────────── run workspace ──────────────┘
```

*(or `claude -p` / `codex exec` in headless mode)*

1. **Agents** are `.md` files (frontmatter + prompt) in the user's agents folder.
2. **Workflows** are graphs: nodes linked by `onSuccess` / `onFailure` edges, which can form cycles with a retry limit.
3. Each **run** gets its own **workspace**. Before each node, the backend snapshots the folder so it can roll back.
4. Each agent reports its result through the **result contract**: it calls the backend's `report_result` MCP tool or writes a `result.json`. The exit code only detects infrastructure failures.
5. Validator nodes decide the route: a command, an LLM judge answering in JSON, a file check, or human approval.
6. Human nodes and the `ask_human` tool pause the run. The state is saved in SQLite, and the run resumes when you answer in the app.

## Node types

The code follows a hierarchy of abstractions. Each harness is a subclass of `HarnessNode`:

```
Node
├── HarnessNode (abstract)
│   ├── HeadlessHarnessNode (abstract)   one-shot command, structured output
│   │   ├── ClaudeCodeNode       claude -p --output-format stream-json
│   │   ├── CodexNode            codex exec
│   │   └── GeminiCliNode        gemini -p
│   ├── AcpHarnessNode (abstract)        long-lived ACP session over stdio
│   │   ├── AntigravityNode      agy acp
│   │   ├── ClaudeCodeAcpNode    claude-agent-acp
│   │   └── CodexAcpNode         codex-acp
│   └── TerminalHarnessNode  any CLI, through a pseudo-terminal (PTY)
├── HarnessModeNode          picks ACP or headless per attempt (Claude Code, Codex)
├── CommandNode              runs a command or script
├── ValidatorNode (abstract)
│   ├── CommandValidatorNode
│   ├── LlmJudgeNode
│   └── FileCheckNode
└── HumanApprovalNode
```

Option ids, values and adapter versions are controlled by the vendors; options are matched by category.

### Harness modes

| Harness | Harness mode | Requirement |
|---|---|---|
| Antigravity | ACP only (`agy acp`) | `agy` >= 1.5.0 |
| Claude Code | ACP with the adapter, else headless | `claude-agent-acp` >= 0.113.0 (`npm i -g @agentclientprotocol/claude-agent-acp`, needs Node) |
| Codex | ACP with the adapter, else headless | `codex-acp` >= 2.12.1 (`npm i -g @agentclientprotocol/codex-acp`, needs Node) |
| Gemini CLI | headless | none |
| Terminal harness | terminal (PTY) | none |

Adding an ACP harness means one `AcpHarnessNode` subclass plus registration (launch command, reasoning-level category, bypass mode ids); see [ADR 0033](docs/adrs/0033-acp-harness-mode.md).

## Repository layout

| Folder | Contents |
|---|---|
| `frontend/` | Flutter desktop app, with Riverpod (state and DI) and go_router |
| `backend/` | Local Dart server (shelf): engine, harnesses, persistence |
| `shared/` | Dart package with the workflow schema, events and models used by both sides |
| `docs/adrs/` | Architecture decision records |

## Requirements

- Windows 10/11 or Linux (macOS is planned)
- At least one harness installed and signed in by the user (Agentic Hive does not manage sign-in)
- Git, used internally for workspace snapshots
- For ACP with Claude Code or Codex: Node and the adapter installed with `npm i -g` (optional; without it these harnesses run headless). Antigravity needs `agy` 1.5.0 or later.
- For development: the latest stable Flutter/Dart SDK (Dart ^3.14)

## Upgrading

### ACP harness mode and Full permissions

See [ADR 0033](docs/adrs/0033-acp-harness-mode.md) and [ADR 0034](docs/adrs/0034-full-permissions-and-permission-requests.md) for the underlying decisions.

- **Full permissions is off by default and headless runs are stricter.** Isolation mode no longer decides permissions; worktree runs no longer bypass every check. With Full permissions off, headless Claude Code and Gemini CLI can only edit files and use `allowed_tools` (Gemini CLI ignores `denied_tools`), while headless Codex runs in its `workspace-write` sandbox—where it can still run commands—and ignores both `allowed_tools` and `denied_tools`. Turn Full permissions on in Settings or per workspace (inherit/on/off). A run keeps the value it started with.
- **Permission requests.** With Full permissions off, an ACP harness that wants a tool outside `allowed_tools` pauses the run; answer on the Pauses page with one of the options the harness offered. In ACP mode, `denied_tools` are always rejected.
- **With Full permissions on, a bypass mode may skip asking.** The session starts in the harness's own bypass mode when it offers one, and that mode may use tools without asking at all, so the hive cannot check them (including `denied_tools`).
- **`extraArgs` break.** Flags that only work in headless mode (for example print-mode or output-format flags) now fail with the CLI's own error on ACP attempts. Remove them from those nodes.
- **Adapters (optional, recommended).** `npm i -g @agentclientprotocol/claude-agent-acp` (>= 0.113.0) and `npm i -g @agentclientprotocol/codex-acp` (>= 2.12.1). They need Node. The hive never installs them and never runs them through `npx`. Missing or outdated → headless, shown on the Harnesses page.
- **Antigravity needs `agy` 1.5.0 or later** and now always runs through `agy acp`; there is no stream-json fallback. Old run transcripts still render.
- **Antigravity account risk.** ACP lowers but does not remove the risk that Google suspends the account's Antigravity access (reportedly also for its family group). See the FAQ: https://antigravity.google/docs/faq/.
- **One Antigravity session at a time** across the backend; other attempts wait in a FIFO queue ("Waiting for Antigravity" in the node log), and waiting is not counted toward the node timeout. Each Antigravity attempt takes about 8-9 s to start.

## Development

```
dart pub get                          # from the repository root (pub workspace)
cd backend && dart run bin/server.dart
curl --unix-socket .dev-data/backend.sock http://localhost/health
```

Quality gates (all must be clean): `dart analyze --fatal-infos`, `dart format --output=none --set-exit-if-changed .`, `dart fix --dry-run`, and `dart test` in each package. See [`backend/AGENTS.md`](backend/AGENTS.md).

## First milestone

A backend-only spike, without UI, that proves the highest-risk points on Windows and Linux:

- [ ] Read a workflow from JSON and run coder → validator → reviewer, looping back to the coder on rejection
- [ ] Headless `ClaudeCodeNode`, with the prompt sent through stdin
- [ ] Result contract through MCP and `result.json`
- [ ] SQLite checkpoint and workspace snapshot per node
- [ ] Pause on a `HumanApprovalNode` and resume over HTTP
- [ ] Cancellation that terminates the whole process tree

## Documentation

- [`AGENTS.md`](AGENTS.md): general rules for anyone (human or agent) working on the code
- [`GLOSSARY.md`](GLOSSARY.md): domain vocabulary
- [`docs/adrs/`](docs/adrs/): architecture decisions and their reasons
