import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/antigravity_mcp_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/claude_code_mcp_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/codex_mcp_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_sign_in_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/runs/process_tree_killer.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('HarnessMcpManager sign-in capability', () {
    test(
      'Claude Code and Codex expose mcp login; Antigravity explains honestly',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('mcp_cap_');
        addTearDown(() async {
          if (tempDir.existsSync()) await tempDir.delete(recursive: true);
        });
        final claudeFile = File(p.join(tempDir.path, '.claude.json'));
        final codexFile = File(p.join(tempDir.path, 'config.toml'));
        final agyFile = File(p.join(tempDir.path, 'mcp_config.json'));

        final runner = _UnusedProcessRunner();
        final claude = ClaudeCodeMcpManager(
          processRunner: runner,
          configPathOverride: claudeFile.path,
        );
        final codex = CodexMcpManager(
          processRunner: runner,
          configPathOverride: codexFile.path,
        );
        final agy = AntigravityMcpManager(
          processRunner: runner,
          configPathOverride: agyFile.path,
        );

        expect(claude.supportsSignIn, isTrue);
        expect(claude.signInInstructions, isNull);
        expect(claude.signInArguments('docs'), <String>[
          'mcp',
          'login',
          'docs',
        ]);

        expect(codex.supportsSignIn, isTrue);
        expect(codex.signInInstructions, isNull);
        expect(codex.signInArguments('linear'), <String>[
          'mcp',
          'login',
          'linear',
        ]);

        expect(agy.supportsSignIn, isFalse);
        expect(agy.signInArguments('docs'), isNull);
        expect(agy.signInInstructions, contains('Antigravity'));

        final claudeConfigs = (await claude.listServerConfigs()).valueOrNull!;
        final codexConfigs = (await codex.listServerConfigs()).valueOrNull!;
        final agyConfigs = (await agy.listServerConfigs()).valueOrNull!;
        expect(claudeConfigs.supportsSignIn, isTrue);
        expect(codexConfigs.supportsSignIn, isTrue);
        expect(agyConfigs.supportsSignIn, isFalse);
        expect(agyConfigs.signInInstructions, agy.signInInstructions);

        final claudeList = (await claude.listServers(
          executablePath: null,
          folderPath: tempDir.path,
        )).valueOrNull!;
        final codexList = (await codex.listServers(
          executablePath: null,
          folderPath: tempDir.path,
        )).valueOrNull!;
        final agyList = (await agy.listServers(
          executablePath: null,
          folderPath: tempDir.path,
        )).valueOrNull!;
        expect(claudeList.supportsSignIn, isTrue);
        expect(codexList.supportsSignIn, isTrue);
        expect(agyList.supportsSignIn, isFalse);
        expect(agyList.signInInstructions, agy.signInInstructions);
      },
    );
  });

  group('DefaultHarnessMcpSignInService', () {
    late _FakeLauncher launcher;
    late _FakeKiller killer;
    late List<HarnessId> succeededHarnesses;
    late List<LogRecord> logs;
    late HarnessMcpManagerRegistry managers;
    var seq = 0;
    final now = DateTime.utc(2026, 12, 27, 15);

    setUp(() {
      launcher = _FakeLauncher();
      killer = _FakeKiller();
      succeededHarnesses = <HarnessId>[];
      seq = 0;
      final runner = _UnusedProcessRunner();
      managers = HarnessMcpManagerRegistry([
        ClaudeCodeMcpManager(processRunner: runner),
        CodexMcpManager(processRunner: runner),
        AntigravityMcpManager(processRunner: runner),
      ]);
      logs = <LogRecord>[];
      final sub = Logger.root.onRecord.listen(logs.add);
      addTearDown(sub.cancel);
    });

    DefaultHarnessMcpSignInService buildService({
      Duration timeout = const Duration(minutes: 5),
      Future<String?> Function(HarnessId id)? resolveExecutable,
      Future<Result<String>> Function(String chatId)? resolveChatFolder,
    }) => DefaultHarnessMcpSignInService(
      mcpManagers: managers,
      processLauncher: launcher,
      processTreeKiller: killer,
      resolveExecutable:
          resolveExecutable ?? (id) async => '/bin/${id.wireName}',
      resolveChatFolder: resolveChatFolder,
      onSignInSucceeded: (id) async => succeededHarnesses.add(id),
      signInTimeout: timeout,
      defaultWorkingDirectory: Directory.current.path,
      generateId: () => 'sess-${++seq}',
      now: () => now,
    );

    test('runs login, closes stdin, scrubs OAuth secrets, notifies on success, '
        'and prevents duplicate active starts', () async {
      final service = buildService();
      addTearDown(service.dispose);
      final events = <McpSignInState>[];
      final sub = service.updates.listen(events.add);
      addTearDown(sub.cancel);

      final startRes = await service.startSignIn(HarnessId.claudeCode, 'docs');
      expect(startRes.isSuccess, isTrue);
      expect(startRes.valueOrNull!.status, McpSignInStatus.inProgress);

      final inv = launcher.invocations.single;
      expect(inv.executable, '/bin/claude_code');
      expect(inv.arguments, <String>['mcp', 'login', 'docs']);
      await pumpEventQueue();
      expect(launcher.lastProcess.stdinClosed, isTrue);

      final dup = await service.startSignIn(HarnessId.claudeCode, 'docs');
      expect(dup, isA<FailureResult<McpSignInState>>());
      expect(
        (dup as FailureResult<McpSignInState>).failure,
        isA<ConflictFailure>(),
      );

      launcher.lastProcess
        ..emitStdout(
          'Open https://auth.example.com/authorize?code=SECRET_CODE_123&state=XYZ\n',
        )
        ..emitStderr('access_token=SECRET_TOKEN_456\n')
        ..complete(0);
      await pumpEventQueue();

      expect(events.map((e) => e.status), <McpSignInStatus>[
        McpSignInStatus.inProgress,
        McpSignInStatus.succeeded,
      ]);
      expect(events.last.message, isNull);
      expect(succeededHarnesses, <HarnessId>[HarnessId.claudeCode]);
      expect(
        service.listStates(HarnessId.claudeCode).single.status,
        McpSignInStatus.succeeded,
      );

      for (final record in logs) {
        final line = '${record.message} ${record.object} ${record.error}';
        expect(line, isNot(contains('SECRET_CODE_123')));
        expect(line, isNot(contains('SECRET_TOKEN_456')));
        expect(line, isNot(contains('auth.example.com')));
      }
    });

    test('classifies failure output into static safe messages without leaking '
        'OAuth URLs or tokens', () async {
      final service = buildService();
      addTearDown(service.dispose);
      final events = <McpSignInState>[];
      final sub = service.updates.listen(events.add);
      addTearDown(sub.cancel);

      final res = await service.startSignIn(HarnessId.codex, 'linear');
      expect(res.isSuccess, isTrue);

      launcher.lastProcess
        ..emitStderr(
          'OAuth access_denied for https://oauth.example.com/cb?code=LEAK_999 '
          'Bearer BEARER_LEAK_888\n',
        )
        ..complete(1);
      await pumpEventQueue();

      expect(events.last.status, McpSignInStatus.failed);
      expect(
        events.last.message,
        'Sign-in was denied or cancelled in the browser.',
      );
      expect(events.last.message, isNot(contains('LEAK_999')));
      expect(events.last.message, isNot(contains('BEARER_LEAK_888')));
      expect(events.last.message, isNot(contains('oauth.example.com')));
      expect(succeededHarnesses, isEmpty);
    });

    test('cancel reports cancelled only after killer confirms exit, and '
        'cancelUncertain otherwise', () async {
      final service = buildService();
      addTearDown(service.dispose);
      final events = <McpSignInState>[];
      final sub = service.updates.listen(events.add);
      addTearDown(sub.cancel);

      await service.startSignIn(HarnessId.claudeCode, 'srv-ok');
      final cancelled = await service.cancelSignIn(
        HarnessId.claudeCode,
        'srv-ok',
      );
      await pumpEventQueue();
      expect(cancelled.valueOrNull!.status, McpSignInStatus.cancelled);
      expect(killer.killedRunIds, <String>['mcp-sign-in-sess-1']);
      expect(events.map((e) => e.status), <McpSignInStatus>[
        McpSignInStatus.inProgress,
        McpSignInStatus.cancelling,
        McpSignInStatus.cancelled,
      ]);

      events.clear();
      killer.nextResult = const FailureResult(
        NodeExecutionFailure('Could not confirm process exit'),
      );
      await service.startSignIn(HarnessId.claudeCode, 'srv-stuck');
      final uncertain = await service.cancelSignIn(
        HarnessId.claudeCode,
        'srv-stuck',
      );
      await pumpEventQueue();
      expect(uncertain.valueOrNull!.status, McpSignInStatus.cancelUncertain);
      expect(events.map((e) => e.status), <McpSignInStatus>[
        McpSignInStatus.inProgress,
        McpSignInStatus.cancelling,
        McpSignInStatus.cancelUncertain,
      ]);
    });

    test(
      'timeout kills process tree and emits failed or cancelUncertain',
      () async {
        final service = buildService(timeout: const Duration(milliseconds: 30));
        addTearDown(service.dispose);
        final events = <McpSignInState>[];
        final sub = service.updates.listen(events.add);
        addTearDown(sub.cancel);

        await service.startSignIn(HarnessId.claudeCode, 'slow-srv');
        await Future<void>.delayed(const Duration(milliseconds: 80));

        expect(events.last.status, McpSignInStatus.failed);
        expect(events.last.message, contains('timed out'));
        expect(killer.killedRunIds, hasLength(1));
      },
    );

    test(
      'rejects unsupported harnesses, missing CLI, and resolves chatId',
      () async {
        final service = buildService(
          resolveExecutable: (id) async =>
              id == HarnessId.codex ? null : '/bin/${id.wireName}',
          resolveChatFolder: (chatId) async => chatId == 'c1'
              ? Success(Directory.systemTemp.path)
              : const FailureResult(NotFoundFailure('Chat not found')),
        );
        addTearDown(service.dispose);

        final agyRes = await service.startSignIn(HarnessId.antigravity, 'docs');
        expect(
          (agyRes as FailureResult<McpSignInState>).failure,
          isA<ConflictFailure>().having(
            (f) => f.message,
            'message',
            contains('Antigravity'),
          ),
        );

        final geminiRes = await service.startSignIn(
          HarnessId.geminiCli,
          'docs',
        );
        expect(
          (geminiRes as FailureResult<McpSignInState>).failure,
          isA<ConflictFailure>(),
        );

        final codexRes = await service.startSignIn(HarnessId.codex, 'docs');
        expect(
          (codexRes as FailureResult<McpSignInState>).failure,
          isA<ConflictFailure>().having(
            (f) => f.message,
            'message',
            contains('not installed'),
          ),
        );

        final badChat = await service.startSignIn(
          HarnessId.claudeCode,
          'docs',
          chatId: 'missing',
        );
        expect(
          (badChat as FailureResult<McpSignInState>).failure,
          isA<NotFoundFailure>(),
        );

        final okWithChat = await service.startSignIn(
          HarnessId.claudeCode,
          'docs',
          chatId: 'c1',
        );
        expect(okWithChat.isSuccess, isTrue);
        expect(
          launcher.invocations.single.workingDirectory,
          Directory.systemTemp.path,
        );
      },
    );
  });
}

final class _UnusedProcessRunner implements ProcessRunner {
  @override
  Future<ProcessRunResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
    String? workingDirectory,
    Map<String, String>? environment,
  }) => throw StateError('Must not run short-lived CLI');
}

final class _FakeLauncher implements DuplexProcessLauncher {
  final List<ProcessInvocation> invocations = <ProcessInvocation>[];
  late _FakeDuplexProcess lastProcess;

  @override
  Future<Result<DuplexProcess>> start(ProcessInvocation invocation) async {
    invocations.add(invocation);
    lastProcess = _FakeDuplexProcess();
    return Success(lastProcess);
  }
}

final class _FakeDuplexProcess implements DuplexProcess {
  new() {
    unawaited(_stdin.stream.drain<void>());
    unawaited(_stdin.done.then((_) => stdinClosed = true));
  }

  final StreamController<List<int>> _stdout = StreamController<List<int>>();
  final StreamController<List<int>> _stderr = StreamController<List<int>>();
  final StreamController<List<int>> _stdin = StreamController<List<int>>();
  final Completer<int> _exit = Completer<int>();
  bool stdinClosed = false;

  void emitStdout(String text) => _stdout.add(utf8.encode(text));

  void emitStderr(String text) => _stderr.add(utf8.encode(text));

  void complete(int code) {
    if (!_exit.isCompleted) {
      _exit.complete(code);
      unawaited(_stdout.close());
      unawaited(_stderr.close());
    }
  }

  @override
  Stream<List<int>> get stdout => _stdout.stream;

  @override
  Stream<List<int>> get stderr => _stderr.stream;

  @override
  StreamSink<List<int>> get stdin => _stdin.sink;

  @override
  Future<int> get exitCode => _exit.future;

  @override
  Future<Result<void>> killTree() async {
    complete(-1);
    return const Success(null);
  }
}

final class _FakeKiller implements ProcessTreeKiller {
  final List<String> killedRunIds = <String>[];
  Result<void> nextResult = const Success(null);

  @override
  Future<Result<void>> killTree({required String runId, String? nodeId}) async {
    killedRunIds.add(runId);
    return nextResult;
  }
}
