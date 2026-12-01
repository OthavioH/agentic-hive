import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/nodes/os_process_platform.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/runs/process_tree_killer.dart';

/// `dart:io` implementation of [DuplexProcessLauncher].
final class DartDuplexProcessLauncher implements DuplexProcessLauncher {
  /// Creates a duplex process launcher.
  const new({
    this.platform,
    this.processTracker,
    this.exitConfirmTimeout = defaultExitConfirmTimeout,
  });

  /// Default time a killed process tree has to exit.
  static const Duration defaultExitConfirmTimeout = Duration(seconds: 10);

  /// OS-specific process launcher and terminator.
  final OsProcessPlatform? platform;

  /// Optional tracker registering spawned processes for run cancellation.
  final ProcessTreeTracker? processTracker;

  /// How long [DuplexProcess.killTree] waits for the exit.
  final Duration exitConfirmTimeout;

  @override
  Future<Result<DuplexProcess>> start(ProcessInvocation invocation) async {
    final effectivePlatform = platform ?? currentProcessPlatform();
    final tracker = processTracker;
    final runId = invocation.runId;
    if (tracker != null && runId != null && tracker.isRunCancelling(runId)) {
      return FailureResult(
        NodeExecutionFailure(
          'Refusing to start "${invocation.executable}": run "$runId" is '
          'cancelling.',
        ),
      );
    }

    final Process process;
    try {
      process = await effectivePlatform.start(
        invocation.executable,
        invocation.arguments,
        workingDirectory: invocation.workingDirectory,
        environment: invocation.environment.isEmpty
            ? null
            : invocation.environment,
      );
    } on ProcessException catch (e) {
      return FailureResult(
        NodeExecutionFailure(
          'Failed to start "${invocation.executable}": ${e.message}',
          cause: e,
        ),
      );
    }

    // A write to an exited process fails here; the exit code reports it.
    unawaited(process.stdin.done.then((_) {}, onError: (Object _) {}));
    final duplex = _DartDuplexProcess(
      process,
      effectivePlatform,
      exitConfirmTimeout,
    );
    if (tracker != null && runId != null) {
      tracker.track(
        runId: runId,
        nodeId: invocation.nodeId ?? '',
        process: process,
      );
      unawaited(duplex.exitCode.then((_) => tracker.untrack(process)));
      if (tracker.isRunCancelling(runId)) {
        await effectivePlatform.terminateTree(process);
      }
    }
    return Success(duplex);
  }
}

final class _DartDuplexProcess implements DuplexProcess {
  new(this._process, this._platform, this._exitConfirmTimeout)
    : exitCode = _process.exitCode {
    unawaited(exitCode.then((_) => _exited = true));
  }

  final Process _process;
  final OsProcessPlatform _platform;
  final Duration _exitConfirmTimeout;
  bool _exited = false;

  @override
  final Future<int> exitCode;

  @override
  Stream<List<int>> get stdout => _process.stdout;

  @override
  Stream<List<int>> get stderr => _process.stderr;

  @override
  StreamSink<List<int>> get stdin => _process.stdin;

  @override
  Future<Result<void>> killTree() async {
    if (_exited) return const Success(null);
    await _platform.terminateTree(_process);
    try {
      await exitCode.timeout(_exitConfirmTimeout);
    } on TimeoutException {
      return const FailureResult(
        NodeExecutionFailure('Could not confirm that the process tree exited.'),
      );
    }
    return const Success(null);
  }
}
