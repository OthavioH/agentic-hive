import 'dart:async';
import 'dart:convert';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_repository.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_trace.dart';
import 'package:agentic_hive_backend/src/domain/nodes/antigravity_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:fake_async/fake_async.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';

void main() {
  group('AntigravityNode native model listing', () {
    late List<LogRecord> logs;
    late StreamSubscription<LogRecord> logSub;

    setUp(() {
      logs = <LogRecord>[];
      Logger.root.level = Level.ALL;
      logSub = Logger.root.onRecord.listen(logs.add);
    });

    tearDown(() async {
      await logSub.cancel();
    });

    AntigravityNode buildNode(DuplexProcessLauncher launcher) =>
        AntigravityNode(
          processLauncher: launcher,
          resultContract: const FileResultContract(),
          agentPromptResolver: const ToolAgentResolver(),
        );

    test(
      'returns native catalog on exit 0 with valid stdout and kills tree',
      () async {
        final nativeProcess = _FakeDuplexProcess()
          ..sendStdout(
            'Fetching available models...\n'
            'gemini-4-neon-low\tGemini 4 Neon (Low)\n'
            'gemini-4-neon-high\tGemini 4 Neon (High)\n'
            'gemini-pro-orchestrator-neon\tOrchestrator (Neon)\n',
          )
          ..finish(0);
        final launcher = _ScriptedLauncher([
          Success<DuplexProcess>(nativeProcess),
          const FailureResult(NodeExecutionFailure('acp should not run')),
        ]);
        final node = buildNode(launcher);
        final trace = ModelCatalogTrace();

        final response = await node.readModelCatalog(
          workingDirectory: '/tmp/ws',
          trace: trace,
        );

        expect(response, isA<ModelCatalogAvailable>());
        final catalog = (response as ModelCatalogAvailable).catalog;
        expect(catalog.nodeType, NodeTypeId.antigravity);
        expect(catalog.models.map((m) => m.id).toList(), [
          'gemini-4-neon',
          'gemini-pro-orchestrator-neon',
        ]);
        expect(trace.source, ModelCatalogSource.native);
        expect(trace.phasesMs.containsKey('spawnMs'), isTrue);
        expect(trace.phasesMs.containsKey('listMs'), isTrue);
        expect(launcher.invocations.length, 1);
        expect(launcher.invocations.single.executable, 'agy');
        expect(launcher.invocations.single.arguments, ['models']);
        expect(launcher.invocations.single.workingDirectory, '/tmp/ws');
        expect(nativeProcess.killed, isTrue);
      },
    );

    test('falls back to ACP and logs exit_code on non-zero exit even with '
        'valid stdout', () async {
      final nativeProcess = _FakeDuplexProcess()
        ..sendStdout('gemini-4-neon-low\tGemini 4 Neon (Low)\n')
        ..sendStderr('auth warning\nfatal error')
        ..finish(2);
      final launcher = _ScriptedLauncher([
        Success<DuplexProcess>(nativeProcess),
        const FailureResult(NodeExecutionFailure('acp')),
      ]);
      final node = buildNode(launcher);
      final trace = ModelCatalogTrace();

      final response = await node.readModelCatalog(
        workingDirectory: '/tmp/ws',
        trace: trace,
      );

      expect(
        response,
        isA<ModelCatalogUnavailable>().having(
          (r) => r.reason,
          'reason',
          ModelCatalogUnavailableReason.probeFailed,
        ),
      );
      expect(trace.source, ModelCatalogSource.acp);
      expect(launcher.invocations.length, 2);
      expect(launcher.invocations[1].arguments, ['acp']);
      expect(nativeProcess.killed, isTrue);
      expect(
        logs.any(
          (r) =>
              r.loggerName == 'model_catalog' &&
              r.level == Level.INFO &&
              r.message.contains('exit_code=2') &&
              r.message.contains('fatal error'),
        ),
        isTrue,
      );
    });

    test('falls back to ACP and logs timeout when process never exits', () {
      fakeAsync((async) {
        final nativeProcess = _FakeDuplexProcess();
        final launcher = _ScriptedLauncher([
          Success<DuplexProcess>(nativeProcess),
          const FailureResult(NodeExecutionFailure('acp')),
        ]);
        final node = buildNode(launcher);
        final trace = ModelCatalogTrace();

        ModelCatalogResponse? response;
        unawaited(
          node
              .readModelCatalog(workingDirectory: '/tmp/ws', trace: trace)
              .then((value) => response = value),
        );

        async
          ..flushMicrotasks()
          ..elapse(AntigravityNode.nativeListingTimeout)
          ..flushMicrotasks();

        expect(response, isA<ModelCatalogUnavailable>());
        expect(trace.source, ModelCatalogSource.acp);
        expect(launcher.invocations.length, 2);
        expect(launcher.invocations[1].arguments, ['acp']);
        expect(nativeProcess.killed, isTrue);
        expect(
          logs.any(
            (r) =>
                r.loggerName == 'model_catalog' &&
                r.level == Level.INFO &&
                r.message.contains('timeout'),
          ),
          isTrue,
        );
      });
    });

    test(
      'falls back to ACP and logs no_models when output has only banner',
      () async {
        final nativeProcess = _FakeDuplexProcess()
          ..sendStdout('Fetching available models...\n\n')
          ..finish(0);
        final launcher = _ScriptedLauncher([
          Success<DuplexProcess>(nativeProcess),
          const FailureResult(NodeExecutionFailure('acp')),
        ]);
        final node = buildNode(launcher);
        final trace = ModelCatalogTrace();

        final response = await node.readModelCatalog(
          workingDirectory: '/tmp/ws',
          trace: trace,
        );

        expect(response, isA<ModelCatalogUnavailable>());
        expect(trace.source, ModelCatalogSource.acp);
        expect(launcher.invocations.length, 2);
        expect(launcher.invocations[1].arguments, ['acp']);
        expect(nativeProcess.killed, isTrue);
        expect(
          logs.any(
            (r) =>
                r.loggerName == 'model_catalog' &&
                r.level == Level.INFO &&
                r.message.contains('no_models'),
          ),
          isTrue,
        );
      },
    );

    test(
      'falls back to ACP and logs spawn_failed when launcher fails',
      () async {
        final launcher = _ScriptedLauncher([
          const FailureResult(NodeExecutionFailure('missing executable')),
          const FailureResult(NodeExecutionFailure('acp')),
        ]);
        final node = buildNode(launcher);
        final trace = ModelCatalogTrace();

        final response = await node.readModelCatalog(
          workingDirectory: '/tmp/ws',
          trace: trace,
        );

        expect(response, isA<ModelCatalogUnavailable>());
        expect(trace.source, ModelCatalogSource.acp);
        expect(launcher.invocations.length, 2);
        expect(launcher.invocations[1].arguments, ['acp']);
        expect(
          logs.any(
            (r) =>
                r.loggerName == 'model_catalog' &&
                r.level == Level.INFO &&
                r.message.contains('spawn_failed'),
          ),
          isTrue,
        );
      },
    );
  });
}

final class _ScriptedLauncher implements DuplexProcessLauncher {
  new(this._results);

  final List<Result<DuplexProcess>> _results;
  final List<ProcessInvocation> invocations = <ProcessInvocation>[];

  @override
  Future<Result<DuplexProcess>> start(ProcessInvocation invocation) async {
    invocations.add(invocation);
    return _results[invocations.length - 1];
  }
}

final class _FakeDuplexProcess implements DuplexProcess {
  final StreamController<List<int>> _stdoutController =
      StreamController<List<int>>();
  final StreamController<List<int>> _stderrController =
      StreamController<List<int>>();
  final StreamController<List<int>> _stdinController =
      StreamController<List<int>>();
  final Completer<int> _exitCodeCompleter = Completer<int>();

  bool killed = false;

  void sendStdout(String text) {
    if (!_stdoutController.isClosed) {
      _stdoutController.add(utf8.encode(text));
    }
  }

  void sendStderr(String text) {
    if (!_stderrController.isClosed) {
      _stderrController.add(utf8.encode(text));
    }
  }

  void finish(int code) {
    if (!_stdoutController.isClosed) {
      unawaited(_stdoutController.close());
    }
    if (!_stderrController.isClosed) {
      unawaited(_stderrController.close());
    }
    if (!_exitCodeCompleter.isCompleted) {
      _exitCodeCompleter.complete(code);
    }
  }

  @override
  Stream<List<int>> get stdout => _stdoutController.stream;

  @override
  Stream<List<int>> get stderr => _stderrController.stream;

  @override
  StreamSink<List<int>> get stdin => _stdinController.sink;

  @override
  Future<int> get exitCode => _exitCodeCompleter.future;

  @override
  Future<Result<void>> killTree() async {
    killed = true;
    if (!_exitCodeCompleter.isCompleted) {
      _exitCodeCompleter.complete(0);
    }
    if (!_stdoutController.isClosed) {
      unawaited(_stdoutController.close());
    }
    if (!_stderrController.isClosed) {
      unawaited(_stderrController.close());
    }
    return const Success<void>(null);
  }
}
