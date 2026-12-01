# backend/AGENTS.md

Rules for the local Dart backend. The root `AGENTS.md` still applies; where this file conflicts with it, this file wins inside `backend/`.

Stack (ADR 0013): `shelf` + `shelf_router` + `shelf_web_socket`, `get_it` for dependency injection, `drift` over SQLite, `package:logging`, YAML configuration. Transport (ADR 0011): HTTP and WebSocket over a Unix domain socket only, no TCP port.

## Run

```
dart pub get                     # from the repository root (pub workspace)
dart run bin/server.dart         # from backend/; uses config/dev.yaml → backend/.dev-data/
curl --unix-socket .dev-data/backend.sock http://localhost/health
```

How to run, build and stop the backend (development and production) is in `README.md`. Production builds use `dart build cli`, never `dart compile exe` (the `sqlite3` build hook needs it).

Options: `--config <file>`, `--data-dir <folder>`, `--help`. The running backend writes `<data dir>/server.json` with its PID, version and socket path. Ctrl+C (and SIGTERM on Linux/macOS) shuts down cleanly.

## Layout

| Path | Contents |
|---|---|
| `bin/server.dart` | CLI entry point: arguments, config, start, wait for a shutdown signal |
| `lib/src/backend.dart` | `Backend.start` / `stop`: the composition entry used by `main` and by integration tests |
| `lib/src/di/dependencies.dart` | The only place that registers dependencies in `GetIt` |
| `lib/src/config/` | `AppConfig`, `ConfigLoader` (YAML), `PlatformPaths` (one implementation per OS) |
| `lib/src/logging/` | `LogEvent`, `Redactor`, `LogFormatter`, sinks (console, rotating JSONL file) |
| `lib/src/db/` | drift `AppDatabase` and repository interfaces with their drift implementations |
| `lib/src/http/` | Router (`api_handler.dart`), handlers, middlewares, JSON helpers |
| `lib/src/ws/` | `WsGateway` (upgrade and message handling) and `ConnectionRegistry` |
| `lib/src/server/` | `BackendServer`, `LocalSocket`, `ServerInfoFile` |
| `config/dev.yaml` | Development configuration (versioned; no secrets) |
| `tool/ws_probe.dart` | Development WebSocket client over the socket |
| `test/unit/`, `test/shelf/`, `test/integration/<area>/` | Tests, owned by the matching agents in `.agents/agents/` |

## Architecture

New backend features follow the layer-first, feature-second layout (ADR 0017):

- `lib/src/domain/<feature>/`: entities, repository interfaces, domain services, the graph engine, and nodes. No use case layer — domain services play that role.
- `lib/src/data/<feature>/`: drift repository implementations, process runner, git, and file system adapters.
- `lib/src/api/<feature>/`: HTTP handlers and WebSocket message handling.

Existing infrastructure folders (`server/`, `config/`, `logging/`, `db/`, `http/`, `ws/`, `di/`) stay where they are and are **not** moved.

**Error handling:** A sealed `Result<T>` (`Success` / `Failure`) and the base `Failure` hierarchy live in `lib/src/core/`. Domain services return `Result`; `api/` maps `Failure` to the shared `ApiError` with codes from `ApiErrorCode`. Exceptions are reserved for bugs.

**Nodes and harnesses (ADR 0006):** Every node extends `Node`. Agent nodes extend the abstract `HarnessNode` template method through one of its harness-mode bases: `HeadlessHarnessNode` (`ClaudeCodeNode`, `CodexNode`, `GeminiCliNode`) or `AcpHarnessNode` (`AntigravityNode`, `ClaudeCodeAcpNode`, `CodexAcpNode`; ADR 0033), plus `TerminalHarnessNode`. Subclasses implement only what varies: headless ones build the invocation and interpret the output; ACP ones supply the launch command, the reasoning-level category and the bypass mode ids. `AcpHarnessNode` owns spawn, handshake, configure, prompt, answering agent requests (permission policy in `acp_permission_policy.dart`, ADR 0034), the result contract, and the confirmed tree kill. `HarnessModeNode` wraps the headless + ACP pair for Claude Code and Codex and picks the harness mode per attempt from the harness adapter detection (minimums `claude-agent-acp` 0.113.0, `codex-acp` 2.12.1); a failed ACP attempt is never rerun headless. Validators extend `ValidatorNode`. Node types live in a registry, and the engine never switches on node type. `AntigravityNode` requires `agy` 1.5.0 or later and takes the backend-wide `AcpSessionGate` before it launches `agy acp`: one active session, FIFO, held through pauses until the tree kill is confirmed; queue time does not count toward the timeout.

## Dependency injection

- Register every dependency in `registerDependencies` (`lib/src/di/dependencies.dart`), always under its interface type.
- Classes receive dependencies through constructors. Only `dependencies.dart` and `backend.dart` touch `GetIt`.
- Async resources (`AppDatabase`) use `registerSingletonAsync` with `dispose`; anything holding a resource registers a `dispose`. `GetIt.reset()` is the shutdown path.
- Tests use `GetIt.asNewInstance()` (or a pushed scope), never `GetIt.instance`.

## HTTP and WebSocket

- Every route answers JSON. Errors use the shared `ApiError` body and codes from `ApiErrorCode`; never return a stack trace.
- Middleware order is fixed in `buildApiHandler`: request id → request log → error handling → Origin rejection → routes.
- Any request with an `Origin` header is rejected (`403`). Do not add CORS.
- REST routes live under `/api/v1`. `GET /health` stays unauthenticated and content-free.
- WebSocket messages are `WsEnvelope`s defined in `shared/`. Add a message type to `WsMessageType` in `shared/` first, then handle it in `WsGateway`. Unknown types get an `error` reply; the connection stays open.

## Database

- Raise `schemaVersion` and add a migration step for every schema change. Never edit a shipped migration.
- Access goes through repository interfaces (`MetadataRepository`); handlers never touch `AppDatabase` directly.
- Generated files (`*.g.dart`) are gitignored. After changing tables, run `dart run tool/codegen.dart` (or `dart run build_runner build --delete-conflicting-outputs` inside `backend/`).

## Logging

- Log `LogEvent`s through a named `Logger`. The level is fixed by the runtime mode: `FINE` with `dart run`, `INFO` in the compiled executable. It is never configurable.
- `fields` hold ids, counts, durations and statuses only. Prompts, agent output and file content go in `userContent`, which is written only below `INFO`.
- Secrets never reach a log at any level. `Redactor` hides sensitive field names, `Bearer` values and registered secrets; register every generated secret with `Redactor.addSecret`.
- Never log query strings or request bodies at `INFO`.

## Platforms

Windows and Linux are supported now; every change must also work on macOS. OS-specific behavior goes behind an abstraction with one implementation per OS (as `PlatformPaths` does). Use `package:path`, never hand-built separators.
