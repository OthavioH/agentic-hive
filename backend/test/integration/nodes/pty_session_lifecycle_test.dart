import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/nodes/posix_pty_runner.dart';
import 'package:agentic_hive_backend/src/data/nodes/pty_session_runner.dart';
import 'package:agentic_hive_backend/src/data/nodes/windows_pty_runner.dart';
import 'package:agentic_hive_backend/src/data/runs/posix_process_tree_killer.dart';
import 'package:agentic_hive_backend/src/data/runs/process_tree_killer_factory.dart';
import 'package:agentic_hive_backend/src/data/runs/windows_process_tree_killer.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/runs/process_tree_killer.dart';
import 'package:test/test.dart';

enum _FaultMode { spawnThrows, diesBeforeReady, neverReady, runtimeError }

void _die(Object? _) => throw StateError('injected');

void _hang(Object? _) {
  ReceivePort();
}

final class _FaultySpawner extends PtyIsolateSpawner {
  new({this.modes = const <String, _FaultMode>{}, this.waiterGate});

  final Map<String, _FaultMode> modes;
  final Completer<void>? waiterGate;
  final Map<String, Completer<void>> spawnedExitCompleters =
      <String, Completer<void>>{};
  final List<ReceivePort> _ports = <ReceivePort>[];

  @override
  Future<Isolate> spawn<T>(
    void Function(T) entryPoint,
    T message, {
    required String role,
    required SendPort onError,
    required SendPort onExit,
  }) async {
    final mode = modes[role];
    if (mode == _FaultMode.spawnThrows) {
      throw IsolateSpawnException('injected');
    }
    final Isolate isolate;
    if (mode == _FaultMode.diesBeforeReady) {
      isolate = await super.spawn<Object?>(
        _die,
        null,
        role: role,
        onError: onError,
        onExit: onExit,
      );
    } else if (mode == _FaultMode.neverReady) {
      isolate = await super.spawn<Object?>(
        _hang,
        null,
        role: role,
        onError: onError,
        onExit: onExit,
      );
    } else {
      isolate = await super.spawn<T>(
        entryPoint,
        message,
        role: role,
        onError: onError,
        onExit: onExit,
      );
    }
    final exitCompleter = Completer<void>();
    final port = ReceivePort();
    _ports.add(port);
    port.listen((_) {
      if (!exitCompleter.isCompleted) exitCompleter.complete();
      port.close();
    });
    isolate.addOnExitListener(port.sendPort);
    spawnedExitCompleters[role] = exitCompleter;
    return isolate;
  }

  @override
  Future<R> run<R>(
    FutureOr<R> Function() computation, {
    required String role,
  }) async {
    if (modes[role] == _FaultMode.spawnThrows) {
      throw IsolateSpawnException('injected');
    }
    if (modes[role] == _FaultMode.runtimeError) {
      throw StateError('injected');
    }
    if (role == PtyIsolateSpawner.waiter && waiterGate != null) {
      await waiterGate!.future;
    }
    return await super.run<R>(computation, role: role);
  }

  void dispose() {
    for (final port in _ports) {
      port.close();
    }
  }
}

final class _RecordingTracker implements ProcessTreeTracker {
  new(this.delegate, {this.onTrackPid});

  final ProcessTreeTracker delegate;
  final void Function(int pid)? onTrackPid;
  int? trackedPid;
  Future<int>? trackedExitCode;

  @override
  bool isRunCancelling(String runId) => delegate.isRunCancelling(runId);

  @override
  void track({
    required String runId,
    required String nodeId,
    required Process process,
  }) => delegate.track(runId: runId, nodeId: nodeId, process: process);

  @override
  void trackPid({
    required String runId,
    required String nodeId,
    required int pid,
    Future<int>? exitCode,
  }) {
    trackedPid = pid;
    trackedExitCode = exitCode;
    delegate.trackPid(
      runId: runId,
      nodeId: nodeId,
      pid: pid,
      exitCode: exitCode,
    );
    onTrackPid?.call(pid);
  }

  @override
  void untrack(Process process) => delegate.untrack(process);

  @override
  void untrackPid(int pid) => delegate.untrackPid(pid);
}

final class _RecordingKiller implements ProcessTreeKiller {
  new(this.delegate);

  final ProcessTreeKiller delegate;
  int killCalls = 0;

  @override
  Future<Result<void>> killTree({required String runId, String? nodeId}) {
    killCalls++;
    return delegate.killTree(runId: runId, nodeId: nodeId);
  }
}

PtySessionRunner _buildRunner({
  ProcessTreeTracker? processTracker,
  ProcessTreeKiller? processTreeKiller,
  Duration drainTimeout = PtySessionRunner.defaultDrainTimeout,
  Duration isolateStartupTimeout =
      PtySessionRunner.defaultIsolateStartupTimeout,
  PtyIsolateSpawner isolateSpawner = const PtyIsolateSpawner(),
}) {
  if (Platform.isWindows) {
    return WindowsPtyRunner(
      processTracker: processTracker,
      processTreeKiller: processTreeKiller,
      drainTimeout: drainTimeout,
      isolateStartupTimeout: isolateStartupTimeout,
      isolateSpawner: isolateSpawner,
    );
  }
  return PosixPtyRunner(
    config: Platform.isMacOS ? PosixPtyConfig.macos : PosixPtyConfig.linux,
    processTracker: processTracker,
    processTreeKiller: processTreeKiller,
    drainTimeout: drainTimeout,
    isolateStartupTimeout: isolateStartupTimeout,
    isolateSpawner: isolateSpawner,
  );
}

// Listing /dev/fd stats each entry, which fails with EBADF on macOS for
// VM-internal descriptors; lsof only enumerates them.
int _openFdCount() {
  final result = Process.runSync('lsof', [
    '-nP',
    '-a',
    '-p',
    '$pid',
    '-d',
    '0-65535',
    '-F',
    'f',
  ]);
  if (result.exitCode != 0) {
    throw StateError('lsof failed: ${result.stderr}');
  }
  return (result.stdout as String)
      .split('\n')
      .where((line) => line.startsWith('f'))
      .length;
}

// `dart test` runs every suite in one OS process, so the process-wide fd count
// above also sees other suites that open pipes or PTYs at the same time. T5
// therefore runs alone in a fresh `dart test` process.
const _t5ChildEnv = 'HIVE_PTY_T5_CHILD';

Future<void> _runT5InOwnProcess() async {
  final result = await Process.run(
    Platform.resolvedExecutable,
    [
      'test',
      '--concurrency=1',
      '--name',
      '^T5: ',
      'test/integration/nodes/pty_session_lifecycle_test.dart',
    ],
    environment: {_t5ChildEnv: '1'},
  );
  expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
}

bool _isChildGone(int pid) {
  if (Platform.isWindows) {
    final res = Process.runSync('tasklist', ['/FI', 'PID eq $pid', '/NH']);
    return !RegExp('\\b$pid\\b').hasMatch(res.stdout.toString());
  }
  return Process.runSync('kill', ['-0', '$pid']).exitCode != 0;
}

PtyInvocation _sleepInvocation(
  String workingDirectory, {
  required String runId,
  required String nodeId,
  Duration? timeout,
}) {
  final args = Platform.isWindows
      ? <String>['-NoProfile', '-Command', 'Start-Sleep -Seconds 30']
      : <String>['-c', 'sleep 30'];
  final exe = Platform.isWindows ? 'powershell.exe' : '/bin/sh';
  return PtyInvocation(
    executable: exe,
    arguments: args,
    workingDirectory: workingDirectory,
    timeout: timeout,
    runId: runId,
    nodeId: nodeId,
  );
}

/// Toggles the simulated unconfirmed exit. Restoring it also lifts the short
/// confirmation timeout: a slow runner needs longer to really kill the child.
void _setSkipTerminate(Object killer, bool skip) {
  const real = Duration(seconds: 5);
  switch (killer) {
    case final WindowsProcessTreeKiller windows:
      windows.skipTerminateForTesting = skip;
      if (!skip) windows.confirmationTimeout = real;
    case final PosixProcessTreeKiller posix:
      posix.skipTerminateForTesting = skip;
      if (!skip) posix.confirmationTimeout = real;
  }
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('hive_pty_lifecycle_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  // T1: spawn failure for reader, writer, and waiter.
  for (final role in <String>[
    PtyIsolateSpawner.reader,
    PtyIsolateSpawner.writer,
    PtyIsolateSpawner.waiter,
  ]) {
    test(
      'T1: $role isolate spawn failure returns named FailureResult and kills '
      'child',
      () async {
        final managed = currentProcessTreeKiller();
        final tracker = _RecordingTracker(managed.tracker);
        final spawner = _FaultySpawner(
          modes: <String, _FaultMode>{role: _FaultMode.spawnThrows},
        );
        addTearDown(spawner.dispose);
        final runId = 'run-t1-$role';
        addTearDown(() => managed.killer.killTree(runId: runId));

        final runner = _buildRunner(
          processTracker: tracker,
          processTreeKiller: managed.killer,
          isolateSpawner: spawner,
        );

        final sw = Stopwatch()..start();
        final result = await runner.run(
          _sleepInvocation(tempDir.path, runId: runId, nodeId: 'n1'),
        );
        sw.stop();

        expect(result.isFailure, isTrue);
        final failure = result.failureOrNull;
        expect(failure, isA<NodeExecutionFailure>());
        expect(failure!.message.toLowerCase(), contains(role));
        expect(tracker.trackedPid, isNotNull);
        expect(_isChildGone(tracker.trackedPid!), isTrue);

        var exitCompleted = false;
        await tracker.trackedExitCode!
            .timeout(const Duration(seconds: 2))
            .then((_) => exitCompleted = true);
        expect(exitCompleted, isTrue);
        expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );
  }

  // T2: reader or writer dies before ready with default 10s startup timeout.
  for (final role in <String>[
    PtyIsolateSpawner.reader,
    PtyIsolateSpawner.writer,
  ]) {
    test('T2: $role isolate dying before ready fails fast under default 10s '
        'timeout', () async {
      final managed = currentProcessTreeKiller();
      final tracker = _RecordingTracker(managed.tracker);
      final spawner = _FaultySpawner(
        modes: <String, _FaultMode>{role: _FaultMode.diesBeforeReady},
      );
      addTearDown(spawner.dispose);
      final runId = 'run-t2-$role';
      addTearDown(() => managed.killer.killTree(runId: runId));

      final runner = _buildRunner(
        processTracker: tracker,
        processTreeKiller: managed.killer,
        isolateSpawner: spawner,
      );
      expect(runner.isolateStartupTimeout, const Duration(seconds: 10));
      expect(
        PosixPtyRunner.defaultIsolateStartupTimeout,
        const Duration(seconds: 10),
      );

      final sw = Stopwatch()..start();
      final result = await runner.run(
        _sleepInvocation(tempDir.path, runId: runId, nodeId: 'n1'),
      );
      sw.stop();

      expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
      expect(result.isFailure, isTrue);
      expect(result.failureOrNull, isA<NodeExecutionFailure>());
      expect(result.failureOrNull!.message.toLowerCase(), contains(role));
      expect(_isChildGone(tracker.trackedPid!), isTrue);
    }, timeout: const Timeout(Duration(seconds: 30)));
  }

  // T3: writer never ready with 500ms isolateStartupTimeout.
  test(
    'T3: writer isolate never ready times out cleanly and kills hung isolate',
    () async {
      final managed = currentProcessTreeKiller();
      final tracker = _RecordingTracker(managed.tracker);
      final spawner = _FaultySpawner(
        modes: const <String, _FaultMode>{
          PtyIsolateSpawner.writer: _FaultMode.neverReady,
        },
      );
      addTearDown(spawner.dispose);
      const runId = 'run-t3';
      addTearDown(() => managed.killer.killTree(runId: runId));

      final runner = _buildRunner(
        processTracker: tracker,
        processTreeKiller: managed.killer,
        isolateStartupTimeout: const Duration(milliseconds: 500),
        isolateSpawner: spawner,
      );

      final sw = Stopwatch()..start();
      final result = await runner.run(
        _sleepInvocation(tempDir.path, runId: runId, nodeId: 'n1'),
      );
      sw.stop();

      expect(
        sw.elapsed,
        greaterThanOrEqualTo(const Duration(milliseconds: 450)),
      );
      expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
      expect(result.isFailure, isTrue);
      expect(result.failureOrNull, isA<NodeExecutionFailure>());
      expect(result.failureOrNull!.message, contains('not ready within'));
      expect(_isChildGone(tracker.trackedPid!), isTrue);

      final hungExited =
          spawner.spawnedExitCompleters[PtyIsolateSpawner.writer];
      expect(hungExited, isNotNull);
      await hungExited!.future.timeout(const Duration(seconds: 2));
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  // T4: waiter spawn failure on both OSes (also verifies POSIX WNOHANG < 5s).
  test(
    'T4: waiter spawn failure names waiter, kills child, and returns quickly',
    () async {
      final managed = currentProcessTreeKiller();
      final tracker = _RecordingTracker(managed.tracker);
      final spawner = _FaultySpawner(
        modes: const <String, _FaultMode>{
          PtyIsolateSpawner.waiter: _FaultMode.spawnThrows,
        },
      );
      addTearDown(spawner.dispose);
      const runId = 'run-t4';
      addTearDown(() => managed.killer.killTree(runId: runId));

      final runner = _buildRunner(
        processTracker: tracker,
        processTreeKiller: managed.killer,
        isolateSpawner: spawner,
      );

      final sw = Stopwatch()..start();
      final result = await runner.run(
        _sleepInvocation(tempDir.path, runId: runId, nodeId: 'n1'),
      );
      sw.stop();

      expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
      expect(result.isFailure, isTrue);
      expect(result.failureOrNull, isA<NodeExecutionFailure>());
      expect(result.failureOrNull!.message, contains('waiter'));
      expect(_isChildGone(tracker.trackedPid!), isTrue);
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  // T4b: waiter runtime failure (non-IsolateSpawnException) still kills tree.
  test(
    'T4b: waiter runtime failure returns waiter-named failure and kills tree',
    () async {
      late final ProcessTreeKiller baseKiller;
      late final ProcessTreeTracker baseTracker;
      if (Platform.isWindows) {
        final impl = WindowsProcessTreeKiller(
          confirmationTimeout: const Duration(milliseconds: 300),
        );
        baseKiller = impl;
        baseTracker = impl;
      } else {
        final impl = PosixProcessTreeKiller(
          gracePeriod: const Duration(milliseconds: 100),
          confirmationTimeout: const Duration(milliseconds: 300),
        );
        baseKiller = impl;
        baseTracker = impl;
      }
      final killer = _RecordingKiller(baseKiller);
      final tracker = _RecordingTracker(baseTracker);
      final spawner = _FaultySpawner(
        modes: const <String, _FaultMode>{
          PtyIsolateSpawner.waiter: _FaultMode.runtimeError,
        },
      );
      addTearDown(spawner.dispose);
      const runId = 'run-t4b';
      addTearDown(() => baseKiller.killTree(runId: runId));

      final runner = _buildRunner(
        processTracker: tracker,
        processTreeKiller: killer,
        drainTimeout: const Duration(milliseconds: 200),
        isolateSpawner: spawner,
      );

      final result = await runner.run(
        _sleepInvocation(tempDir.path, runId: runId, nodeId: 'n1'),
      );

      expect(result.isFailure, isTrue);
      expect(result.failureOrNull, isA<NodeExecutionFailure>());
      final msg = result.failureOrNull!.message;
      expect(msg, contains('waiter'));
      expect(msg, contains('exit unconfirmed'));
      expect(killer.killCalls, greaterThanOrEqualTo(1));
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  // T5: POSIX no fd leak across waiter and writer spawn failures.
  test(
    'T5: repeated waiter and writer spawn failures do not leak file '
    'descriptors',
    () async {
      if (Platform.environment[_t5ChildEnv] != '1') {
        await _runT5InOwnProcess();
        return;
      }
      final managed = currentProcessTreeKiller();
      final spawnerWaiter = _FaultySpawner(
        modes: const <String, _FaultMode>{
          PtyIsolateSpawner.waiter: _FaultMode.spawnThrows,
        },
      );
      final spawnerWriter = _FaultySpawner(
        modes: const <String, _FaultMode>{
          PtyIsolateSpawner.writer: _FaultMode.spawnThrows,
        },
      );
      addTearDown(() {
        spawnerWaiter.dispose();
        spawnerWriter.dispose();
      });

      Future<void> runPair(String suffix) async {
        await _buildRunner(
          processTracker: managed.tracker,
          processTreeKiller: managed.killer,
          isolateSpawner: spawnerWaiter,
        ).run(
          _sleepInvocation(
            tempDir.path,
            runId: 'run-t5-w-$suffix',
            nodeId: 'n1',
          ),
        );
        await _buildRunner(
          processTracker: managed.tracker,
          processTreeKiller: managed.killer,
          isolateSpawner: spawnerWriter,
        ).run(
          _sleepInvocation(
            tempDir.path,
            runId: 'run-t5-wr-$suffix',
            nodeId: 'n1',
          ),
        );
      }

      // Warm-up so lazily allocated one-time fds are not counted.
      await runPair('warmup');
      final before = _openFdCount();
      for (var i = 0; i < 5; i++) {
        await runPair('$i');
      }
      final after = _openFdCount();
      // A real per-run leak gives >= 5 over 5 iterations; concurrent-test
      // noise stays below that.
      expect(
        after - before,
        lessThan(5),
        reason: 'fd count grew from $before to $after',
      );
    },
    testOn: 'posix',
    tags: 'flaky',
    // Covers the nested `dart test` compile in the parent run.
    timeout: const Timeout(Duration(minutes: 5)),
  );

  // T6: exit unconfirmed leaves exitCode pending and pid tracked.
  test('T6: unconfirmed exit returns exit unconfirmed failure and keeps pid '
      'tracked', () async {
    late final ProcessTreeKiller killer;
    late final ProcessTreeTracker baseTracker;
    late final void Function(bool) setSkipTerminate;
    if (Platform.isWindows) {
      final impl = WindowsProcessTreeKiller(
        confirmationTimeout: const Duration(milliseconds: 300),
        skipTerminateForTesting: true,
      );
      killer = impl;
      baseTracker = impl;
      setSkipTerminate = (value) => _setSkipTerminate(impl, value);
    } else {
      final impl = PosixProcessTreeKiller(
        gracePeriod: const Duration(milliseconds: 100),
        confirmationTimeout: const Duration(milliseconds: 300),
        skipTerminateForTesting: true,
      );
      killer = impl;
      baseTracker = impl;
      setSkipTerminate = (value) => _setSkipTerminate(impl, value);
    }
    final tracker = _RecordingTracker(baseTracker);
    final waiterGate = Completer<void>();
    final spawner = _FaultySpawner(
      modes: const <String, _FaultMode>{
        PtyIsolateSpawner.writer: _FaultMode.spawnThrows,
      },
      waiterGate: waiterGate,
    );
    addTearDown(spawner.dispose);
    const runId = 'run-t6';
    addTearDown(() async {
      setSkipTerminate(false);
      if (!waiterGate.isCompleted) waiterGate.complete();
      final cleanup = await killer.killTree(runId: runId);
      expect(cleanup.isSuccess, isTrue);
    });

    final runner = _buildRunner(
      processTracker: tracker,
      processTreeKiller: killer,
      drainTimeout: const Duration(milliseconds: 200),
      isolateSpawner: spawner,
    );

    final result = await runner.run(
      _sleepInvocation(tempDir.path, runId: runId, nodeId: 'n1'),
    );

    expect(result.isFailure, isTrue);
    final msg = result.failureOrNull!.message;
    expect(msg, contains('writer'));
    expect(msg, contains('exit unconfirmed'));

    var exitCompleted = false;
    unawaited(tracker.trackedExitCode!.then((_) => exitCompleted = true));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(exitCompleted, isFalse);

    final secondKill = await killer.killTree(runId: runId);
    expect(secondKill.isFailure, isTrue);
  }, timeout: const Timeout(Duration(seconds: 30)));

  // T7: POSIX cancel right after spawn completes well under 8s.
  test(
    'T7: POSIX cancel right after spawn finishes well under 8s',
    () async {
      final managed = currentProcessTreeKiller();
      const runId = 'run-t7';
      Future<void>? killFuture;
      final tracker = _RecordingTracker(
        managed.tracker,
        onTrackPid: (_) {
          killFuture = Future<void>(
            () => managed.killer.killTree(runId: runId).then((res) {
              expect(res.isSuccess, isTrue);
            }),
          );
        },
      );
      addTearDown(() => managed.killer.killTree(runId: runId));

      final runner = _buildRunner(
        processTracker: tracker,
        processTreeKiller: managed.killer,
      );

      final sw = Stopwatch()..start();
      final result = await runner.run(
        _sleepInvocation(tempDir.path, runId: runId, nodeId: 'n1'),
      );
      sw.stop();

      expect(killFuture, isNotNull);
      await killFuture!.timeout(const Duration(seconds: 2));
      expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
      expect(result.isSuccess || result.isFailure, isTrue);
    },
    testOn: 'posix',
    timeout: const Timeout(Duration(seconds: 30)),
  );

  // T8: successful short run with explicit default PtyIsolateSpawner.
  test(
    'T8: successful short run with explicit PtyIsolateSpawner returns exitCode '
    '0',
    () async {
      final managed = currentProcessTreeKiller();
      final spawner = _FaultySpawner();
      addTearDown(spawner.dispose);
      final runner = _buildRunner(
        processTracker: managed.tracker,
        processTreeKiller: managed.killer,
        isolateSpawner: spawner,
      );

      final exe = Platform.isWindows ? 'cmd.exe' : '/bin/sh';
      final args = Platform.isWindows
          ? <String>['/c', 'echo HELLO_PTY_LIFECYCLE']
          : <String>['-c', 'echo HELLO_PTY_LIFECYCLE'];

      final result = await runner.run(
        PtyInvocation(
          executable: exe,
          arguments: args,
          workingDirectory: tempDir.path,
          runId: 'run-t8',
          nodeId: 'n1',
        ),
      );

      expect(result.isSuccess, isTrue);
      expect(result.valueOrNull!.exitCode, 0);
      expect(result.valueOrNull!.stdout, contains('HELLO_PTY_LIFECYCLE'));
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  // T10a: node timeout kills child and returns Success with timedOut=true.
  test(
    'T10a: node timeout kills child, confirms exit, and returns timedOut true',
    () async {
      final managed = currentProcessTreeKiller();
      final tracker = _RecordingTracker(managed.tracker);
      const runId = 'run-t10a';
      addTearDown(() => managed.killer.killTree(runId: runId));

      final runner = _buildRunner(
        processTracker: tracker,
        processTreeKiller: managed.killer,
      );

      final result = await runner.run(
        _sleepInvocation(
          tempDir.path,
          runId: runId,
          nodeId: 'n1',
          timeout: const Duration(seconds: 1),
        ),
      );

      expect(result.isSuccess, isTrue);
      expect(result.valueOrNull!.timedOut, isTrue);
      expect(tracker.trackedPid, isNotNull);
      expect(_isChildGone(tracker.trackedPid!), isTrue);

      var exitCompleted = false;
      await tracker.trackedExitCode!
          .timeout(const Duration(seconds: 2))
          .then((_) => exitCompleted = true);
      expect(exitCompleted, isTrue);
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  // T10b: node timeout with unconfirmed exit returns failure and keeps exit
  // pending.
  test('T10b: node timeout with unconfirmed exit returns did not exit and exit '
      'unconfirmed failure', () async {
    late final ProcessTreeKiller killer;
    late final ProcessTreeTracker baseTracker;
    late final void Function(bool) setSkipTerminate;
    if (Platform.isWindows) {
      final impl = WindowsProcessTreeKiller(
        confirmationTimeout: const Duration(milliseconds: 300),
        skipTerminateForTesting: true,
      );
      killer = impl;
      baseTracker = impl;
      setSkipTerminate = (value) => _setSkipTerminate(impl, value);
    } else {
      final impl = PosixProcessTreeKiller(
        gracePeriod: const Duration(milliseconds: 100),
        confirmationTimeout: const Duration(milliseconds: 300),
        skipTerminateForTesting: true,
      );
      killer = impl;
      baseTracker = impl;
      setSkipTerminate = (value) => _setSkipTerminate(impl, value);
    }
    final tracker = _RecordingTracker(baseTracker);
    final waiterGate = Completer<void>();
    final spawner = _FaultySpawner(waiterGate: waiterGate);
    addTearDown(spawner.dispose);
    const runId = 'run-t10b';
    addTearDown(() async {
      setSkipTerminate(false);
      if (!waiterGate.isCompleted) waiterGate.complete();
      final cleanup = await killer.killTree(runId: runId);
      expect(cleanup.isSuccess, isTrue);
    });

    final runner = _buildRunner(
      processTracker: tracker,
      processTreeKiller: killer,
      drainTimeout: const Duration(milliseconds: 200),
      isolateSpawner: spawner,
    );

    final result = await runner.run(
      _sleepInvocation(
        tempDir.path,
        runId: runId,
        nodeId: 'n1',
        timeout: const Duration(milliseconds: 300),
      ),
    );

    expect(result.isFailure, isTrue);
    expect(result.failureOrNull, isA<NodeExecutionFailure>());
    final msg = result.failureOrNull!.message;
    expect(msg, contains('did not exit within'));
    expect(msg, contains('exit unconfirmed'));

    var exitCompleted = false;
    unawaited(tracker.trackedExitCode!.then((_) => exitCompleted = true));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(exitCompleted, isFalse);
  }, timeout: const Timeout(Duration(seconds: 30)));
}
