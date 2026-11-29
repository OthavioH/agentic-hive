import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_execution_context.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/nodes/pty_session.dart';
import 'package:agentic_hive_backend/src/domain/runs/process_tree_killer.dart';

/// Seam for spawning and running PTY helper isolates.
class PtyIsolateSpawner {
  /// Creates a default [PtyIsolateSpawner] backed by [Isolate.spawn] and
  /// [Isolate.run].
  const new();

  /// Role name for the PTY output reader isolate.
  static const String reader = 'reader';

  /// Role name for the PTY input writer isolate.
  static const String writer = 'writer';

  /// Role name for the child exit waiter isolate.
  static const String waiter = 'waiter';

  /// Spawns a long-lived helper isolate for [role].
  Future<Isolate> spawn<T>(
    void Function(T) entryPoint,
    T message, {
    required String role,
    required SendPort onError,
    required SendPort onExit,
  }) => Isolate.spawn(
    entryPoint,
    message,
    errorsAreFatal: false,
    onError: onError,
    onExit: onExit,
    debugName: 'pty-$role',
  );

  /// Runs a one-shot [computation] in a helper isolate for [role].
  Future<R> run<R>(
    FutureOr<R> Function() computation, {
    required String role,
  }) => Isolate.run(computation, debugName: 'pty-$role');
}

/// Per-OS live PTY child session controlled by [PtySessionRunner].
abstract base class PtyChildSession implements PtySessionHandle {
  /// Creates a PTY child session for [key].
  new({required this.key});

  @override
  final PtySessionKey key;

  bool _active = true;
  SendPort? _writerSendPort;
  Completer<void>? _writerDone;

  /// Callback invoked when [terminate] is called on an active session.
  Future<void> Function()? onTerminate;

  @override
  bool get isActive => _active;

  /// OS process identifier of the spawned child.
  int get pid;

  /// Whether the underlying OS input handle/fd is still open for writing.
  bool get canWriteInput;

  /// Marks this session as inactive so further input/resize/terminate calls
  /// become no-ops.
  void markClosed() {
    _active = false;
  }

  /// Attaches the writer isolate's [sendPort] and completion signal [done].
  void attachWriter(SendPort sendPort, Completer<void> done) {
    _writerSendPort = sendPort;
    _writerDone = done;
  }

  /// Signals the writer isolate to exit and waits briefly for it to finish.
  Future<void> closeWriter() async {
    final writerPort = _writerSendPort;
    if (writerPort != null) {
      _writerSendPort = null;
      writerPort.send(null);
      await _writerDone?.future.timeout(
        const Duration(milliseconds: 500),
        onTimeout: () {},
      );
    }
  }

  @override
  Future<void> writeInput(List<int> bytes) async {
    if (!_active || bytes.isEmpty || !canWriteInput) return;
    final writerPort = _writerSendPort;
    if (writerPort != null) {
      writerPort.send(Uint8List.fromList(bytes));
    }
  }

  @override
  Future<void> terminate() async {
    if (!_active) return;
    await onTerminate?.call();
  }

  /// Starts the OS exit waiter isolate and returns the child's exit code.
  Future<int> runExitWaiter(PtyIsolateSpawner spawner);

  /// Spawns the OS output reader isolate sending chunks to [dataPort].
  Future<Isolate> spawnReader(
    PtyIsolateSpawner spawner,
    SendPort dataPort, {
    required SendPort onError,
    required SendPort onExit,
  });

  /// Spawns the OS input writer isolate sending its [SendPort] and completion
  /// `null` to [dataPort].
  Future<Isolate> spawnWriter(
    PtyIsolateSpawner spawner,
    SendPort dataPort, {
    required SendPort onError,
    required SendPort onExit,
  });

  /// Force-kills the child process directly when no [ProcessTreeKiller] is
  /// configured.
  void forceKill();

  /// Resumes the child process if it was created suspended (Windows ConPTY).
  void resumeChild();

  /// Closes the PTY input channel and writer isolate.
  Future<void> closeInput();

  /// Interrupts a blocked reader isolate after the drain timeout expires.
  void interruptReader();

  /// Releases remaining OS handles/file descriptors, deferring process-handle
  /// closure until [pendingWaiter] completes when provided.
  void closeHandles({Future<int>? pendingWaiter});
}

/// Shared template base for OS-specific [PtyRunner] implementations.
abstract base class PtySessionRunner implements PtyRunner {
  /// Creates a PTY session runner.
  const new({
    this.processTracker,
    this.processTreeKiller,
    this.sessionRegistry,
    this.maxOutputLength = defaultMaxOutputLength,
    this.drainTimeout = defaultDrainTimeout,
    this.initialInputDelay = defaultInitialInputDelay,
    this.isolateStartupTimeout = defaultIsolateStartupTimeout,
    this.isolateSpawner = const PtyIsolateSpawner(),
  });

  /// Default retained stdout cap (1 MiB of characters).
  static const int defaultMaxOutputLength = 1024 * 1024;

  /// Default maximum time to wait for PTY output drain after exit.
  static const Duration defaultDrainTimeout = Duration(seconds: 2);

  /// Default brief startup delay before writing [PtyInvocation.initialInput]
  /// so the child terminal/TUI has initialized its input mode.
  static const Duration defaultInitialInputDelay = Duration(milliseconds: 150);

  /// Default maximum time to wait for a reader or writer isolate to report
  /// readiness.
  static const Duration defaultIsolateStartupTimeout = Duration(seconds: 10);

  /// Optional tracker registering spawned processes for cancellation.
  final ProcessTreeTracker? processTracker;

  /// Optional process-tree killer used on timeout or explicit termination.
  final ProcessTreeKiller? processTreeKiller;

  /// Optional session registry for WebSocket streaming and scrollback.
  final PtySessionRegistry? sessionRegistry;

  /// Maximum number of characters retained in [ProcessExecutionResult.stdout].
  final int maxOutputLength;

  /// Maximum time to wait for reader drain after process exit.
  final Duration drainTimeout;

  /// Delay before sending [PtyInvocation.initialInput] after process start.
  final Duration initialInputDelay;

  /// Maximum time to wait for reader/writer isolate startup readiness.
  final Duration isolateStartupTimeout;

  /// Spawner seam used to create helper isolates.
  final PtyIsolateSpawner isolateSpawner;

  /// Spawns the OS child process attached to a new PTY/ConPTY.
  Future<Result<PtyChildSession>> spawnChild(
    PtyInvocation invocation,
    PtySessionKey key,
  );

  @override
  Future<Result<ProcessExecutionResult>> run(
    PtyInvocation invocation, {
    NodeOutputCallback? onOutput,
  }) async {
    final tracker = processTracker;
    final trackedRunId = invocation.runId;
    if (tracker != null &&
        trackedRunId != null &&
        tracker.isRunCancelling(trackedRunId)) {
      return FailureResult(
        NodeExecutionFailure(
          'Refusing to start "${invocation.executable}": run "$trackedRunId" '
          'is cancelling.',
        ),
      );
    }

    final sessionKey = (
      runId: invocation.runId ?? '',
      nodeId: invocation.nodeId ?? '',
      attempt: invocation.attempt,
    );

    final spawnResult = await spawnChild(invocation, sessionKey);
    final PtyChildSession child;
    switch (spawnResult) {
      case FailureResult(:final failure):
        return FailureResult(failure);
      case Success(:final value):
        child = value;
    }

    final exitCompleter = Completer<int>();
    final pid = child.pid;

    Future<void> terminateProcessTree() async {
      if (processTreeKiller != null && trackedRunId != null) {
        await processTreeKiller!.killTree(
          runId: trackedRunId,
          nodeId: invocation.nodeId,
        );
      } else {
        child.forceKill();
      }
    }

    child.onTerminate = terminateProcessTree;

    if (tracker != null && trackedRunId != null) {
      tracker.trackPid(
        runId: trackedRunId,
        nodeId: invocation.nodeId ?? '',
        pid: pid,
        exitCode: exitCompleter.future,
      );
      if (tracker.isRunCancelling(trackedRunId)) {
        await terminateProcessTree();
      }
    }

    if (invocation.runId != null) {
      sessionRegistry?.registerSession(child);
    }

    final receivePort = ReceivePort();
    final writerPort = ReceivePort();
    final controlPort = ReceivePort();
    final readerDone = Completer<void>();
    final writerReady = Completer<SendPort>();
    final writerDone = Completer<void>();
    final stdoutBuffer = StringBuffer();
    final lineBuffer = StringBuffer();
    var truncated = false;
    final utf8InputSink = const Utf8Decoder(allowMalformed: true)
        .startChunkedConversion(
          _CallbackStringSink((text) {
            _emitLines(text, lineBuffer, onOutput);
            if (!truncated && text.isNotEmpty) {
              final remaining = maxOutputLength - stdoutBuffer.length;
              if (remaining <= 0) {
                truncated = true;
              } else if (text.length <= remaining) {
                stdoutBuffer.write(text);
              } else {
                stdoutBuffer.write(text.substring(0, remaining));
                truncated = true;
              }
            }
          }),
        );

    receivePort.listen((message) {
      if (message == null) {
        if (!readerDone.isCompleted) readerDone.complete();
        return;
      }
      final bytes = message as Uint8List;
      if (invocation.runId != null) {
        sessionRegistry?.appendOutput(sessionKey, bytes);
      }
      utf8InputSink.add(bytes);
    });

    writerPort.listen((message) {
      if (message is SendPort && !writerReady.isCompleted) {
        writerReady.complete(message);
      } else if (message == null && !writerDone.isCompleted) {
        writerDone.complete();
      }
    });

    var readerSpawned = false;
    var writerAttached = false;
    var timedOut = false;
    var waitTimedOutAfterKill = false;
    Future<int>? waitFuture;
    var exitCode = -1;

    try {
      await child.spawnReader(
        isolateSpawner,
        receivePort.sendPort,
        onError: controlPort.sendPort,
        onExit: controlPort.sendPort,
      );
      readerSpawned = true;

      await child.spawnWriter(
        isolateSpawner,
        writerPort.sendPort,
        onError: controlPort.sendPort,
        onExit: controlPort.sendPort,
      );
      final writerSendPort = await writerReady.future;
      child.attachWriter(writerSendPort, writerDone);
      writerAttached = true;

      child.resumeChild();

      if (invocation.initialInput case final input? when input.isNotEmpty) {
        if (initialInputDelay > Duration.zero) {
          await Future<void>.delayed(initialInputDelay);
        }
        if (child.isActive) {
          await child.writeInput(utf8.encode(input));
        }
      }

      final activeWait = child.runExitWaiter(isolateSpawner);
      waitFuture = activeWait;
      final timeout = invocation.timeout;
      if (timeout != null) {
        exitCode = await activeWait.timeout(
          timeout,
          onTimeout: () async {
            timedOut = true;
            await terminateProcessTree();
            final drained = await activeWait
                .then<int?>((code) => code)
                .timeout(drainTimeout, onTimeout: () => null);
            if (drained == null) {
              waitTimedOutAfterKill = true;
              return -1;
            }
            return drained;
          },
        );
      } else {
        exitCode = await activeWait;
      }
    } finally {
      if (!writerAttached) {
        await terminateProcessTree();
      }
      if (!exitCompleter.isCompleted) {
        exitCompleter.complete(exitCode);
      }
      child.markClosed();
      await child.closeInput();
      if (tracker != null && trackedRunId != null) {
        tracker.untrackPid(pid);
      }
      if (readerSpawned) {
        await readerDone.future.timeout(drainTimeout, onTimeout: () {});
        if (!readerDone.isCompleted) {
          child.interruptReader();
          await readerDone.future.timeout(
            const Duration(milliseconds: 200),
            onTimeout: () {},
          );
        }
      }
      child.closeHandles(
        pendingWaiter: waitTimedOutAfterKill ? waitFuture : null,
      );
      controlPort.close();
      receivePort.close();
      writerPort.close();
      utf8InputSink.close();
      if (invocation.runId != null) {
        await sessionRegistry?.unregisterSession(sessionKey);
      }
    }

    if (lineBuffer.isNotEmpty) {
      onOutput?.call('stdout', lineBuffer.toString());
    }

    if (waitTimedOutAfterKill) {
      return FailureResult(
        NodeExecutionFailure(
          'Process "${invocation.executable}" did not exit within '
          '$drainTimeout after timeout and termination.',
        ),
      );
    }

    return Success(
      ProcessExecutionResult(
        exitCode: exitCode,
        stdout: stdoutBuffer.toString(),
        timedOut: timedOut,
      ),
    );
  }
}

final class _CallbackStringSink implements Sink<String> {
  const new(this._onData);

  final void Function(String) _onData;

  @override
  void add(String data) => _onData(data);

  @override
  void close() {}
}

void _emitLines(
  String text,
  StringBuffer lineBuffer,
  NodeOutputCallback? onOutput,
) {
  if (onOutput == null || text.isEmpty) return;
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (ch == '\n') {
      var line = lineBuffer.toString();
      if (line.endsWith('\r')) {
        line = line.substring(0, line.length - 1);
      }
      onOutput('stdout', line);
      lineBuffer.clear();
    } else {
      lineBuffer.write(ch);
    }
  }
}
