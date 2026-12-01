@Timeout(Duration(seconds: 60))
library;

import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/data/nodes/dart_duplex_process_launcher.dart';
import 'package:agentic_hive_backend/src/data/nodes/os_process_platform.dart';
import 'package:agentic_hive_backend/src/data/runs/process_tree_killer_factory.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/runs/process_tree_killer.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';

/// Starts real processes but never terminates them.
final class _NoKillPlatform implements OsProcessPlatform {
  Process? last;

  @override
  Future<Process> start(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) async => last = await currentProcessPlatform().start(
    executable,
    arguments,
    workingDirectory: workingDirectory,
    environment: environment,
  );

  @override
  Future<void> terminateTree(Process process) async {}
}

/// Reports runs as cancelling, only from the second check with [afterStart].
final class _CancellingTracker implements ProcessTreeTracker {
  new({this.afterStart = false});

  final bool afterStart;
  int _checks = 0;

  @override
  bool isRunCancelling(String runId) => _checks++ > 0 || !afterStart;

  @override
  void track({
    required String runId,
    required String nodeId,
    required Process process,
  }) {}

  @override
  void untrack(Process process) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory folder;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('hive_duplex_');
  });

  tearDown(() => deleteFolder(folder));

  ProcessInvocation agent(List<String> arguments, {String? runId}) =>
      ProcessInvocation(
        executable: Platform.resolvedExecutable,
        arguments: <String>[
          p.absolute('test', 'support', 'fake_acp_agent.dart'),
          ...arguments,
        ],
        workingDirectory: folder.path,
        runId: runId,
        nodeId: 'n',
      );

  test('a start failure is a NodeExecutionFailure', () async {
    final result = await const DartDuplexProcessLauncher().start(
      ProcessInvocation(
        executable: 'hive-no-such-executable',
        workingDirectory: folder.path,
      ),
    );

    expect(result.failureOrNull, isA<NodeExecutionFailure>());
    expect(result.failureOrNull?.message, contains('Failed to start'));
  });

  test('refuses to start for a run that is cancelling', () async {
    final launcher = DartDuplexProcessLauncher(
      processTracker: _CancellingTracker(),
    );

    final result = await launcher.start(agent(['--sleep'], runId: 'run-x'));

    expect(result.failureOrNull?.message, contains('Refusing to start'));
  });

  test(
    'kills a process whose run started cancelling during the start',
    () async {
      final launcher = DartDuplexProcessLauncher(
        processTracker: _CancellingTracker(afterStart: true),
      );

      final process = (await launcher.start(agent(['--sleep'], runId: 'run-z')))
          .valueOrNull!;
      addTearDown(process.killTree);

      await process.exitCode.timeout(const Duration(seconds: 5));
    },
  );

  test('the run killer reaches a process the launcher started', () async {
    final managed = currentProcessTreeKiller();
    final launcher = DartDuplexProcessLauncher(processTracker: managed.tracker);
    final process = (await launcher.start(agent(['--sleep'], runId: 'run-y')))
        .valueOrNull!;
    addTearDown(process.killTree);

    final killed = await managed.killer.killTree(runId: 'run-y');

    expect(killed.isSuccess, isTrue);
    await process.exitCode.timeout(const Duration(seconds: 5));
  });

  test('killTree ends the children and succeeds again after exit', () async {
    final scenario = writeScenario(folder, {
      'steps': [
        {'spawnChild': true},
        {
          'respond': {'stopReason': 'end_turn'},
        },
      ],
    });
    final process = (await const DartDuplexProcessLauncher().start(
      agent([scenario]),
    )).valueOrNull!;
    addTearDown(process.killTree);
    process.stdin.add(
      utf8.encode('${jsonEncode({'id': 1, 'method': 'session/prompt'})}\n'),
    );
    await process.stdout.first;
    final child = int.parse(
      File(p.join(folder.path, 'child.pid')).readAsStringSync(),
    );
    expect(isProcessAlive(child), isTrue);

    expect((await process.killTree()).isSuccess, isTrue);

    expect(isProcessAlive(child), isFalse);
    expect((await process.killTree()).isSuccess, isTrue);
  });

  test('killTree ends the whole tree behind an npm-style .cmd shim', () async {
    final scenario = writeScenario(folder, {
      'steps': [
        {'spawnChild': true},
        {
          'respond': {'stopReason': 'end_turn'},
        },
      ],
    });
    final shim = File(p.join(folder.path, 'fake-agent.cmd'))
      ..writeAsStringSync(
        '@echo off\r\n'
        '"${Platform.resolvedExecutable}" '
        '"${p.absolute('test', 'support', 'fake_acp_agent.dart')}" %*\r\n',
      );
    final process = (await const DartDuplexProcessLauncher().start(
      ProcessInvocation(
        executable: shim.path,
        arguments: <String>[scenario],
        workingDirectory: folder.path,
        nodeId: 'n',
      ),
    )).valueOrNull!;
    addTearDown(process.killTree);
    process.stdin.add(
      utf8.encode('${jsonEncode({'id': 1, 'method': 'session/prompt'})}\n'),
    );
    await process.stdout.first;
    final child = int.parse(
      File(p.join(folder.path, 'child.pid')).readAsStringSync(),
    );
    expect(isProcessAlive(child), isTrue);

    expect((await process.killTree()).isSuccess, isTrue);

    await process.exitCode;
    expect(isProcessAlive(child), isFalse);
  }, testOn: 'windows');

  test('killTree fails when the exit cannot be confirmed', () async {
    final platform = _NoKillPlatform();
    final process = (await DartDuplexProcessLauncher(
      platform: platform,
      exitConfirmTimeout: const Duration(milliseconds: 100),
    ).start(agent(['--sleep']))).valueOrNull!;

    final result = await process.killTree();

    expect(result.failureOrNull?.message, contains('Could not confirm'));
    await currentProcessPlatform().terminateTree(platform.last!);
    await process.exitCode;
  });
}
