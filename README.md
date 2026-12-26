# Agentic Hive

A visual orchestrator for AI agents on the desktop. You build a workflow as a graph, and each node runs on the agent harnesses you already have installed and signed in: Claude Code, Codex, Gemini CLI, Antigravity CLI, or any other terminal CLI. Runs keep going in the background, even after you close the window.

> **Status:** pre-release (0.x). Builds for Windows and Linux are published on the [Releases](https://github.com/OthavioH/agentic-hive/releases) page. They are not code-signed yet; see [Code signing policy](#code-signing-policy). Architecture decisions live in [`docs/adrs/`](docs/adrs/).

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

Download the file for your OS from the [latest release](https://github.com/OthavioH/agentic-hive/releases) and check it against `SHA256SUMS` (`sha256sum -c SHA256SUMS --ignore-missing`).

### Windows

Run `agentic-hive-<version>-windows-x64-setup.exe`. It needs no admin rights and installs for the current user:

| What | Where |
|---|---|
| App | `%LOCALAPPDATA%\Programs\Agentic Hive` |
| Shortcut | Start menu (desktop shortcut optional) |
| Your data (database, settings, worktrees) | `%LOCALAPPDATA%\AgenticHive` |

When a new version is out, the app shows a notice with a link to the release (see [Privacy policy](#privacy-policy) to turn this off). To upgrade, run the setup of the new version; it asks to close the running app first. To uninstall, use **Settings > Apps > Installed apps > Agentic Hive**. Uninstalling keeps your data folder; delete it by hand to remove everything.

The installer is not code-signed yet (see [Code signing policy](#code-signing-policy)), so SmartScreen may show "Windows protected your PC": choose **More info**, then **Run anyway**.

### Linux (Debian, Ubuntu and derivatives)

```
sudo apt install ./agentic-hive-<version>-linux-x64.deb
```

| What | Where |
|---|---|
| App | `/opt/agentic-hive` |
| Command | `agentic-hive` (in `/usr/bin`) |
| Menu entry | `/usr/share/applications/dev.othavioh.agentic-hive.desktop` |
| Your data | `$XDG_DATA_HOME/agentic-hive` (usually `~/.local/share/agentic-hive`) |

When a new version is out, the app shows a notice with the release link and the exact command to upgrade (download the new `.deb` and `sudo apt install` it); copy it into a terminal. You can also install the new `.deb` by hand the same way. To uninstall, run `sudo apt remove agentic-hive`; your data folder stays.

### Portable archive (any distribution, or Windows without installing)

Extract `agentic-hive-<version>-<os>-x64.zip` (Windows) or `.tar.gz` (Linux) and run `agentic_hive` (`agentic_hive.exe` on Windows) from the `agentic-hive-<version>/` folder. Keep the `backend/` folder next to it. Each version extracts to its own folder, so after an upgrade the Harnesses page reports the `hive` MCP server as outdated; reinstall it there.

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
- **Antigravity sessions run concurrently** (ADR 0042). Each Antigravity attempt takes about 8-9 s to start.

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

## Code signing policy

Releases are not code-signed yet. The project plans to apply to the [SignPath Foundation](https://signpath.org) open-source program; once it is accepted, Windows releases will carry "Free code signing provided by [SignPath.io](https://about.signpath.io), certificate by [SignPath Foundation](https://signpath.org)".

Every release binary is built from this repository by the [Release workflow](.github/workflows/release.yml) on GitHub-hosted runners. Nothing is built or uploaded by hand.

| Role | Members |
|---|---|
| Committers and reviewers | [OthavioH](https://github.com/OthavioH) |
| Approvers | [OthavioH](https://github.com/OthavioH) |

Changes from people who are not committers are reviewed by a committer before they are merged. Each release is approved by an approver before it is published.

## Privacy policy

Agentic Hive has no telemetry and no analytics. The app and its backend talk to each other through a local socket, and all data (workflows, runs, checkpoints, settings) stays on your machine in the data folder listed under [Install](#install).

The only request the app makes on its own is the **update check**. When the app starts, it asks the GitHub API (`api.github.com`) for the list of Agentic Hive releases, and shows a notice if a newer version exists. The request carries no data about you or your work, but GitHub sees your IP address, under [GitHub's privacy statement](https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement). Turn it off in **Settings > Updates > Check for updates**; with it off, the program will not transfer any information to other networked systems unless specifically requested by the user or the person installing or operating it.

The agent CLIs that your workflows run (Claude Code, Codex, Gemini CLI, Antigravity or any other) are third-party programs that you install and sign in to yourself. When a run starts one of them, that CLI sends your prompts and files to its vendor under the vendor's own terms and privacy policy.

## Documentation

- [`AGENTS.md`](AGENTS.md): general rules for anyone (human or agent) working on the code
- [`GLOSSARY.md`](GLOSSARY.md): domain vocabulary
- [`docs/adrs/`](docs/adrs/): architecture decisions and their reasons

## License

Agentic Hive is free software under the [GNU General Public License v3.0](LICENSE). You may use, study, change and share it. If you distribute it or a modified version, you must make the full source code available under the same license.
