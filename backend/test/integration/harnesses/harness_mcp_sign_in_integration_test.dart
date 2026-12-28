@Timeout(Duration(seconds: 60))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/api/harnesses/harnesses_handler.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/antigravity_mcp_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/claude_code_mcp_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/codex_mcp_manager.dart';
import 'package:agentic_hive_backend/src/data/nodes/dart_duplex_process_launcher.dart';
import 'package:agentic_hive_backend/src/data/runs/process_tree_killer_factory.dart';
import 'package:agentic_hive_backend/src/db/database_health_check.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_detector.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_sign_in_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/http/api_handler.dart';
import 'package:agentic_hive_backend/src/http/handlers/shutdown_handler.dart';
import 'package:agentic_hive_backend/src/http/handlers/status_handler.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  late Directory tempDir;
  late File fakeCliScript;
  late File childPidFile;
  late Handler app;
  late DefaultHarnessMcpSignInService signInService;
  late List<McpSignInState> streamedUpdates;
  late List<LogRecord> logs;
  late List<HarnessId> succeededHarnesses;
  final now = DateTime.utc(2026, 12, 27, 15);

  const authUrlSecret = 'https://auth.example.com/oauth?code=INT_SECRET_CODE';
  const tokenSecret = 'INT_BEARER_TOKEN_777';

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('mcp_sign_in_int_');
    childPidFile = File(p.join(tempDir.path, 'child.pid'));
    fakeCliScript = File(p.join(tempDir.path, 'fake_cli.dart'))
      ..writeAsStringSync('''
import 'dart:io';

Future<void> main(List<String> args) async {
  // Usage: fake_cli.dart mcp login <name>
  final name = args.length >= 3 ? args[2] : '';
  if (name == 'ok:docs') {
    stdout.writeln('Open $authUrlSecret');
    stderr.writeln('Bearer $tokenSecret');
    await Future<void>.delayed(const Duration(milliseconds: 120));
    exit(0);
  }
  if (name == 'fail-auth') {
    stdout.writeln('Open $authUrlSecret');
    stderr.writeln('OAuth access_denied Bearer $tokenSecret');
    exit(1);
  }
  if (name == 'hang-tree') {
    stdout.writeln('Open $authUrlSecret');
    final child = await Process.start(
      Platform.resolvedExecutable,
      ['-e', 'Future.delayed(Duration(seconds: 60))'],
    );
    File(r'${childPidFile.path}').writeAsStringSync('\${child.pid}');
    await Future<void>.delayed(const Duration(seconds: 60));
  }
  stderr.writeln('unknown server');
  exit(2);
}
''');

    final managedKiller = currentProcessTreeKiller();
    final launcher = DartDuplexProcessLauncher(
      processTracker: managedKiller.tracker,
    );
    final runner = _UnusedRunner();
    final managers = HarnessMcpManagerRegistry([
      ClaudeCodeMcpManager(processRunner: runner),
      CodexMcpManager(processRunner: runner),
      AntigravityMcpManager(processRunner: runner),
    ]);

    succeededHarnesses = <HarnessId>[];
    signInService = DefaultHarnessMcpSignInService(
      mcpManagers: managers,
      processLauncher: _ScriptPrefixLauncher(launcher, fakeCliScript.path),
      processTreeKiller: managedKiller.killer,
      resolveExecutable: (id) async => Platform.resolvedExecutable,
      onSignInSucceeded: (id) async => succeededHarnesses.add(id),
      defaultWorkingDirectory: tempDir.path,
    );
    streamedUpdates = <McpSignInState>[];
    final updatesSub = signInService.updates.listen(streamedUpdates.add);
    addTearDown(() async {
      await updatesSub.cancel();
      await signInService.dispose();
    });

    final harnessService = DefaultHarnessService(
      detectors: <HarnessDetector>[
        _StubDetector(HarnessId.claudeCode, now),
        _StubDetector(HarnessId.codex, now),
        _StubDetector(HarnessId.antigravity, now),
        _StubDetector(HarnessId.geminiCli, now),
      ],
      mcpManagers: managers,
      now: () => now,
    );
    addTearDown(harnessService.dispose);

    app = buildApiHandler(
      statusHandler: StatusHandler(
        databaseHealthCheck: _OkDb(),
        version: '0.1.0',
        dataDir: tempDir.path,
        startedAt: now,
      ),
      shutdownHandler: ShutdownHandler(onShutdown: () async {}),
      webSocketHandler: (_) => Response.notFound('ws'),
      harnessesHandler: HarnessesHandler(
        harnessService: harnessService,
        mcpSignInService: signInService,
      ),
    );

    logs = <LogRecord>[];
    final logSub = Logger.root.onRecord.listen(logs.add);
    addTearDown(logSub.cancel);
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  void assertNoSecrets(String text) {
    expect(text, isNot(contains('INT_SECRET_CODE')));
    expect(text, isNot(contains('INT_BEARER_TOKEN_777')));
    expect(text, isNot(contains('auth.example.com')));
  }

  test('runs fake CLI sign-in to success, failure, and confirmed process-tree '
      'cancel without leaking secrets', () async {
    // 1. Success flow with encoded server name (`ok:docs`).
    final startOk = await app(
      Request(
        'POST',
        Uri.parse(
          'http://localhost/api/v1/harnesses/claude_code/mcp/servers/'
          'ok%3Adocs/sign-in',
        ),
      ),
    );
    expect(startOk.statusCode, 202);
    final okBody = await startOk.readAsString();
    assertNoSecrets(okBody);

    final okDone = await signInService.updates.firstWhere(
      (s) => s.serverName == 'ok:docs' && s.status.isTerminal,
    );
    expect(okDone.status, McpSignInStatus.succeeded);
    expect(succeededHarnesses, <HarnessId>[HarnessId.claudeCode]);

    final listedRes = await app(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/harnesses/claude_code/mcp/sign-in'),
      ),
    );
    expect(listedRes.statusCode, 200);
    final listedBody = await listedRes.readAsString();
    assertNoSecrets(listedBody);
    final listed = HarnessMcpSignInListResponse.fromJson(
      jsonDecode(listedBody) as Map<String, Object?>,
    );
    expect(
      listed.sessions.singleWhere((s) => s.serverName == 'ok:docs').status,
      McpSignInStatus.succeeded,
    );

    // 2. Failure flow with OAuth secrets on stdout/stderr.
    final startFail = await app(
      Request(
        'POST',
        Uri.parse(
          'http://localhost/api/v1/harnesses/codex/mcp/servers/'
          'fail-auth/sign-in',
        ),
      ),
    );
    expect(startFail.statusCode, 202);
    final failDone = await signInService.updates.firstWhere(
      (s) => s.serverName == 'fail-auth' && s.status.isTerminal,
    );
    expect(failDone.status, McpSignInStatus.failed);
    assertNoSecrets(failDone.message ?? '');
    expect(failDone.message, contains('denied'));

    // 3. Cancel flow kills spawned child process and confirms exit.
    final startHang = await app(
      Request(
        'POST',
        Uri.parse(
          'http://localhost/api/v1/harnesses/claude_code/mcp/servers/'
          'hang-tree/sign-in',
        ),
      ),
    );
    expect(startHang.statusCode, 202);

    // Wait until the fake CLI spawns its child process and writes its PID.
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (!childPidFile.existsSync() && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    expect(childPidFile.existsSync(), isTrue);
    final childPid = int.parse(childPidFile.readAsStringSync().trim());

    final cancelRes = await app(
      Request(
        'POST',
        Uri.parse(
          'http://localhost/api/v1/harnesses/claude_code/mcp/servers/'
          'hang-tree/sign-in/cancel',
        ),
      ),
    );
    expect(cancelRes.statusCode, 200);
    final cancelBody = await cancelRes.readAsString();
    assertNoSecrets(cancelBody);
    final cancelState = McpSignInState.fromJson(
      jsonDecode(cancelBody) as Map<String, Object?>,
    );
    expect(cancelState.status, McpSignInStatus.cancelled);

    // Confirm the child process is actually gone on the OS.
    expect(_isPidRunning(childPid), isFalse);

    for (final state in streamedUpdates) {
      assertNoSecrets(state.message ?? '');
    }
    for (final record in logs) {
      assertNoSecrets('${record.message} ${record.object} ${record.error}');
    }
  });

  test(
    'returns 409 for unsupported harnesses and 400/404 on invalid requests',
    () async {
      final agyRes = await app(
        Request(
          'POST',
          Uri.parse(
            'http://localhost/api/v1/harnesses/antigravity/mcp/servers/'
            'docs/sign-in',
          ),
        ),
      );
      expect(agyRes.statusCode, 409);
      expect(await agyRes.readAsString(), contains('Antigravity'));

      final geminiRes = await app(
        Request(
          'POST',
          Uri.parse(
            'http://localhost/api/v1/harnesses/gemini_cli/mcp/servers/'
            'docs/sign-in',
          ),
        ),
      );
      expect(geminiRes.statusCode, 409);

      final badJson = await app(
        Request(
          'POST',
          Uri.parse(
            'http://localhost/api/v1/harnesses/claude_code/mcp/servers/'
            'docs/sign-in',
          ),
          body: '{invalid',
        ),
      );
      expect(badJson.statusCode, 400);

      final unknownHarness = await app(
        Request(
          'POST',
          Uri.parse(
            'http://localhost/api/v1/harnesses/unknown/mcp/servers/'
            'docs/sign-in',
          ),
        ),
      );
      expect(unknownHarness.statusCode, 404);
    },
  );
}

bool _isPidRunning(int pid) {
  if (Platform.isWindows) {
    final res = Process.runSync('tasklist', <String>[
      '/FI',
      'PID eq $pid',
      '/NH',
    ]);
    return (res.stdout as String).contains('$pid');
  }
  return Process.killPid(pid, ProcessSignal.sigcont);
}

final class _ScriptPrefixLauncher implements DuplexProcessLauncher {
  const new(this._delegate, this._scriptPath);

  final DuplexProcessLauncher _delegate;
  final String _scriptPath;

  @override
  Future<Result<DuplexProcess>> start(ProcessInvocation invocation) =>
      _delegate.start(
        ProcessInvocation(
          executable: invocation.executable,
          arguments: <String>[_scriptPath, ...invocation.arguments],
          workingDirectory: invocation.workingDirectory,
          environment: invocation.environment,
          runId: invocation.runId,
          nodeId: invocation.nodeId,
        ),
      );
}

final class _UnusedRunner implements ProcessRunner {
  @override
  Future<ProcessRunResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
    String? workingDirectory,
    Map<String, String>? environment,
  }) => throw StateError('Must not run short-lived CLI');
}

final class _StubDetector implements HarnessDetector {
  const new(this.id, this._now);

  @override
  final HarnessId id;
  final DateTime _now;

  @override
  Future<String?> locateExecutable() async => Platform.resolvedExecutable;

  @override
  Future<HarnessInfo> detect() async => HarnessInfo(
    id: id,
    displayName: id.displayName,
    status: HarnessStatus.ready,
    executablePath: Platform.resolvedExecutable,
    checkedAt: _now,
  );

  @override
  void setExecutableOverride(String? path) {}
}

final class _OkDb implements DatabaseHealthCheck {
  @override
  Future<DatabaseStatus> check() async =>
      const DatabaseStatus(ok: true, schemaVersion: 1);
}
