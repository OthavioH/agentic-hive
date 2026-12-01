---
status: accepted
---

# PTY session lifecycle: shared base, bounded isolate startup, and observed exit

Extends ADR 0005, ADR 0012, and ADR 0017. (Spec #294 refers to this decision as ADR 0031, which was already assigned.)

`PosixPtyRunner` and `WindowsPtyRunner` duplicated the same session lifecycle, output cap/truncation, reader drain, and cleanup logic while leaving isolate startup unbounded, starting the POSIX exit waiter after writer readiness, completing `exitCompleter` with `-1` in `finally` without proof of exit, and discarding `killTree` results.

## Decisions

- **Shared base.** `PtySessionRunner` and `PtyChildSession` in `backend/lib/src/data/nodes/pty_session_runner.dart` own the common PTY session lifecycle, output decoding/truncation, registry integration, and cleanup. Per-OS runners (`PosixPtyRunner`, `WindowsPtyRunner`) override only child spawning, private isolate entry points, force-kill, reaping without a waiter, resuming, input closing, reader interruption, handle closing, and resize.
- **Spawn order.** `PtySessionRunner.run()` spawns the child, registers PID tracking, starts the exit waiter immediately, checks for cancellation, registers the session, and then starts the reader and writer isolates sequentially.
- **WNOHANG fallback.** When the POSIX waiter isolate fails to spawn, `reapWithoutWaiter` polls `waitpid(pid, status, WNOHANG)` every 10 ms up to `drainTimeout`, treating `ECHILD` (reaped by the Dart VM reaper) as proof of exit (`-1`), and closes `exitReadFd` in `finally`.
- **Bounded startup.** Reader and writer isolate startup is bounded by `isolateStartupTimeout` (default `10s`) via `_startIsolate`, racing readiness against a dedicated `control` port (`onError`/`onExit`) and the timeout. Reader entry points send `true` as their first message to signal readiness.
- **Failures are `Result`s.** Every `Isolate.spawn` / `Isolate.run` call is caught or mapped so no exception escapes `run()`. Startup and waiter failures return `FailureResult(NodeExecutionFailure(...))` naming the failing isolate (`reader`, `writer`, or `waiter`).
- **Exit only when observed.** `exitSignal` is completed only when the waiter observes exit or `reapWithoutWaiter` reaps the child. If exit is not confirmed or `killTree` fails, `untrackPid` is skipped and the failure message includes `' Process exit unconfirmed.'`.
- **Checked `killTree`.** `terminateTree()` returns `Future<Result<void>>` from `ProcessTreeKiller.killTree` (or falls back to `forceKill()` when no killer/`runId` is present), and callers record `killFailure` instead of discarding it.
- **Spawner seam.** `PtyIsolateSpawner` is an injectable plain class wrapping `Isolate.spawn` and `Isolate.run` so lifecycle tests can inject isolate spawn failures, early deaths, and hangs without changing production wiring.
