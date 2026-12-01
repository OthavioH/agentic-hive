# Agentic Hive

A visual orchestrator for AI agents on the desktop. You build a workflow as a graph, and each node runs on the agent harnesses you already have installed and signed in: Claude Code, Codex, Gemini CLI, Antigravity CLI, or any other terminal CLI. Runs keep going in the background, even after you close the window.

> **Status:** pre-release (0.x). Builds for Windows and Linux are published on the [Releases](https://github.com/OthavioH/agentic-hive/releases) page. They are not code-signed yet. Architecture decisions live in [`docs/adrs/`](docs/adrs/).

## Why it exists

Frameworks such as LangGraph solve agent orchestration, but they require writing and running code for each task, and they call model APIs directly (with their own keys and billing). Agentic Hive reuses what the user already pays for and configures: their own agent CLIs. The app only lays the track between them.

The product is not limited to software development. A workflow can research, write, review documents or process files. Any task that a terminal agent can do in a folder fits.

## What it does

- **Workflow editor.** Draw a graph of nodes linked by `onSuccess` / `onFailure` edges, including retry loops with a limit. Each harness node picks an agent, a model and an effort level, plus an ordered list of fallback entries that the run switches to when a harness hits its rate limit.
- **Agent library.** Agents are `.md` files (frontmatter + prompt), either global or scoped to a workspace.
- **Workspaces.** Register any folder (not necessarily a repository). Workflows and agents can be global or belong to one workspace. A run executes in the primary checkout, an existing git worktree, or a new worktree prepared for it; broken worktrees are listed and can be removed.
- **Runs.** Start a run with a text input and image attachments, and override a node's agent, model or effort for that run only. Follow it live in the run monitor: node states, a readable transcript of each harness session, raw logs, the Outputs tab, and an interactive terminal for PTY nodes. Cancelling waits until the whole process tree has exited.
- **Fan-out.** A fan-out node takes a list from an earlier node and starts one child run per item, then waits for all of them.
- **Pauses.** Human approval nodes, the `ask_human` MCP tool and harness permission requests pause the run. Answer on the Pauses page; approval nodes can show a proposal that you approve, edit or reject.
- **Checkpoints and recovery.** Every node is checkpointed in SQLite, with a snapshot of the folder before it runs. Runs survive app restarts, and the backend recovers interrupted runs at startup.
- **Hive MCP server and skill.** The app installs the `hive` MCP server and an Agentic Hive skill into each harness, so any agent can create, read, edit, duplicate and delete workflows, and nodes report their result through `report_result`.
- **Harnesses page.** Shows which harnesses are installed, whether the MCP server and skill are installed in each, and which harness mode (ACP or headless) each one will use.
- **Settings.** Theme, agents folder, default shell, snapshot ignore patterns and Full permissions, globally or overridden per workspace. The app lives in the system tray.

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
5. Validator nodes decide the route: a test command, a deterministic checklist, a review by another harness, or human approval.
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
├── FanOutNode               one child run per item of an upstream list
├── ValidatorNode (abstract)
│   ├── TestsValidatorNode       runs a test command
│   ├── ChecklistValidatorNode   deterministic rules, no LLM
│   └── ReviewValidatorNode      review by a headless harness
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
| `backend/` | Local Dart server (shelf): engine, harnesses, persistence, MCP server |
| `shared/` | Dart package with the workflow schema, events and models used by both sides |
| `design_system/` | Flutter package: tokens, themes, `Hive*` components, icons |
| `widgetbook/` | Visual catalog of the design system |
| `packages/acp_client/` | Agent Client Protocol client used by the ACP harness mode |
| `packages/hive_lints/` | Analyzer plugin enforcing design-system and import rules |
| `tool/` | Codegen, backend bundle, release and spec-workflow scripts |
| `docs/adrs/` | Architecture decision records |

## Install

Download the archive for your OS from the [latest release](https://github.com/OthavioH/agentic-hive/releases), extract it and run `agentic_hive` (`agentic_hive.exe` on Windows) from the `agentic-hive-<version>/` folder. Keep the `backend/` folder next to it. Verify the download with `SHA256SUMS`. Builds are unsigned, so Windows SmartScreen may warn on first launch (**More info**, then **Run anyway**).

## Requirements

- Windows 10/11 or Linux x64 (macOS builds in CI but is not released yet)
- At least one harness installed and signed in by the user (Agentic Hive does not manage sign-in)
- Git, used internally for workspace snapshots
- For ACP with Claude Code or Codex: Node and the adapter installed with `npm i -g` (optional; without it these harnesses run headless). Antigravity needs `agy` 1.5.0 or later.
- For development: the latest stable Flutter/Dart SDK (Dart ^3.14)

## Upgrading

### 0.5.0: ACP harness mode and Full permissions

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
dart run tool/codegen.dart            # once per clone or worktree: pub get, build_runner, gen-l10n
cd frontend && flutter run -d windows # or -d linux; in debug the app starts the backend with `dart run`
```

To run only the backend:

```
cd backend && dart run bin/server.dart
curl --unix-socket .dev-data/backend.sock http://localhost/health
```

Quality gates (all must be clean): `dart analyze --fatal-infos`, `dart format --output=none --set-exit-if-changed .`, `dart fix --dry-run`, and the tests of each package (`very_good test` in `frontend/` and `design_system/`). See [`AGENTS.md`](AGENTS.md) and [`backend/AGENTS.md`](backend/AGENTS.md).

## Documentation

- [`AGENTS.md`](AGENTS.md): general rules for anyone (human or agent) working on the code
- [`GLOSSARY.md`](GLOSSARY.md): domain vocabulary
- [`docs/adrs/`](docs/adrs/): architecture decisions and their reasons
