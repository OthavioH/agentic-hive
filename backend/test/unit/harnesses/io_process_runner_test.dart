import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_backend/src/data/harnesses/io_process_runner.dart';
import 'package:agentic_hive_backend/src/data/nodes/os_process_platform.dart';
import 'package:test/test.dart';

void main() {
  group('IoProcessRunner', () {
    test(
      'forwards workingDirectory and environment to OsProcessPlatform.start',
      () async {
        final platform = _FakeOsProcessPlatform();
        final runner = IoProcessRunner(platform);
        final process = _FakeProcess()..exitCodeCompleter.complete(0);
        platform.nextProcess = process;

        final result = await runner.run(
          'claude',
          const ['-p', '/usage'],
          timeout: const Duration(seconds: 5),
          workingDirectory: 'x',
          environment: const {'A': '1'},
        );

        expect(result.exitCode, 0);
        expect(platform.lastExecutable, 'claude');
        expect(platform.lastArguments, const ['-p', '/usage']);
        expect(platform.lastWorkingDirectory, 'x');
        expect(platform.lastEnvironment, const {'A': '1'});
      },
    );

    test('calls OsProcessPlatform.terminateTree on timeout without calling '
        'Process.kill', () async {
      final platform = _FakeOsProcessPlatform();
      final runner = IoProcessRunner(platform);
      final process = _FakeProcess();
      platform.nextProcess = process;

      final result = await runner.run(
        'slow-cmd',
        const [],
        timeout: const Duration(milliseconds: 10),
      );

      await Future<void>.delayed(Duration.zero);

      expect(result.timedOut, isTrue);
      expect(result.exitCode, -1);
      expect(platform.terminatedProcesses, [process]);
      expect(process.killCalled, isFalse);
    });

    test('maps ProcessException from start to launchError', () async {
      final platform = _FakeOsProcessPlatform()
        ..startError = const ProcessException('missing', [], 'No such file');
      final runner = IoProcessRunner(platform);

      final result = await runner.run(
        'missing',
        const [],
        timeout: const Duration(seconds: 5),
      );

      expect(result.exitCode, -1);
      expect(result.launchError, 'No such file');
    });
  });
}

final class _FakeOsProcessPlatform implements OsProcessPlatform {
  _FakeProcess? nextProcess;
  ProcessException? startError;
  String? lastExecutable;
  List<String>? lastArguments;
  String? lastWorkingDirectory;
  Map<String, String>? lastEnvironment;
  final List<Process> terminatedProcesses = [];

  @override
  Future<Process> start(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) async {
    lastExecutable = executable;
    lastArguments = arguments;
    lastWorkingDirectory = workingDirectory;
    lastEnvironment = environment;
    final error = startError;
    if (error != null) throw error;
    return nextProcess ?? _FakeProcess();
  }

  @override
  Future<void> terminateTree(Process process) async {
    terminatedProcesses.add(process);
    if (process is _FakeProcess && !process.exitCodeCompleter.isCompleted) {
      process.exitCodeCompleter.complete(-1);
    }
  }
}

final class _FakeProcess implements Process {
  new() {
    _stdinController.stream.listen((_) {});
  }

  final Completer<int> exitCodeCompleter = Completer<int>();
  final StreamController<List<int>> _stdinController =
      StreamController<List<int>>();
  @override
  late final IOSink stdin = IOSink(_stdinController.sink);
  bool killCalled = false;

  @override
  Future<int> get exitCode => exitCodeCompleter.future;

  @override
  int get pid => 1;

  @override
  Stream<List<int>> get stdout => const Stream<List<int>>.empty();

  @override
  Stream<List<int>> get stderr => const Stream<List<int>>.empty();

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    killCalled = true;
    return true;
  }
}
