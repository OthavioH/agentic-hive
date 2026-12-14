import 'dart:async';
import 'dart:convert';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_adapter_detector.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_repository.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_trace.dart';
import 'package:agentic_hive_backend/src/domain/nodes/codex_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/harness_mode_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_execution_context.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_outcome.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/nodes/transcript_interpreter.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';

void main() {
  late List<LogRecord> logs;
  late StreamSubscription<LogRecord> logSub;

  setUp(() {
    hierarchicalLoggingEnabled = true;
    logs = [];
    final logger = Logger('model_catalog')..level = Level.ALL;
    logSub = logger.onRecord.listen(logs.add);
  });

  tearDown(() async {
    await logSub.cancel();
  });

  CodexNode buildNode(DuplexProcessLauncher? launcher) => CodexNode(
    processRunner: const _UnusedRunner(),
    resultContract: const FileResultContract(),
    agentPromptResolver: const ToolAgentResolver(),
    modelListLauncher: launcher,
  );

  group('CodexNode.readModelCatalog', () {
    test(
      'lists models, skips notifications/non-JSON, records trace, kills tree',
      () async {
        late _FakeDuplexProcess process;
        process = _FakeDuplexProcess(
          onMessage: (msg, proc) {
            switch (msg['method']) {
              case 'initialize':
                proc
                  ..sendJson({
                    'method': 'configWarning',
                    'params': {'message': 'ignored'},
                  })
                  ..sendLine('not json at all')
                  ..sendJson({'id': msg['id'], 'result': <String, Object?>{}});
              case 'model/list':
                proc
                  ..sendJson({
                    'method': 'remoteControl/status/changed',
                    'params': <String, Object?>{},
                  })
                  ..sendJson({
                    'id': msg['id'],
                    'result': {
                      'data': [
                        {
                          'id': 'gpt-6-luna',
                          'model': 'gpt-6-luna',
                          'displayName': 'GPT-6-Luna',
                          'supportedReasoningEfforts': [
                            {'reasoningEffort': 'low', 'description': 'Fast'},
                            {'reasoningEffort': 'max', 'description': 'Max'},
                          ],
                          'isDefault': true,
                        },
                      ],
                      'nextCursor': null,
                    },
                  });
            }
          },
        );
        final launcher = _FakeLauncher(Success(process));
        final node = buildNode(launcher);
        final trace = ModelCatalogTrace();

        final response = await node.readModelCatalog(
          workingDirectory: '/tmp/work',
          trace: trace,
        );

        expect(launcher.lastInvocation?.executable, 'codex');
        expect(launcher.lastInvocation?.arguments, const ['app-server']);
        expect(launcher.lastInvocation?.workingDirectory, '/tmp/work');
        expect(process.sent.map((m) => m['method']).toList(), [
          'initialize',
          'initialized',
          'model/list',
        ]);
        expect(
          (process.sent[0]['params'] as Map<String, Object?>?)?['clientInfo'],
          isA<Map<String, Object?>>()
              .having((c) => c['name'], 'name', 'agentic_hive')
              .having((c) => c['title'], 'title', 'Agentic Hive')
              .having((c) => c['version'], 'version', isNotEmpty),
        );
        expect(
          (process.sent[2]['params'] as Map<String, Object?>?)?.containsKey(
            'includeHidden',
          ),
          isFalse,
        );
        expect(trace.source, ModelCatalogSource.native);
        expect(trace.executable, 'codex');
        expect(trace.phasesMs.containsKey('spawnMs'), isTrue);
        expect(trace.phasesMs.containsKey('initializeMs'), isTrue);
        expect(trace.phasesMs.containsKey('listMs'), isTrue);
        expect(process.killed, isTrue);
        expect(
          response,
          const ModelCatalogResponse.available(
            catalog: ModelCatalog(
              nodeType: NodeTypeId.codex,
              defaultModelId: 'gpt-6-luna',
              models: [
                CatalogModel(
                  id: 'gpt-6-luna',
                  label: 'GPT-6-Luna',
                  levels: [
                    EffortLevel(id: 'low', label: 'Low'),
                    EffortLevel(id: 'max', label: 'Max'),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );

    test(
      'paginates with cursor, deduplicates ids, keeps catalog if kill fails',
      () async {
        late _FakeDuplexProcess process;
        process = _FakeDuplexProcess(
          killResult: const FailureResult(NodeExecutionFailure('kill failed')),
          onMessage: (msg, proc) {
            switch (msg['method']) {
              case 'initialize':
                proc.sendJson({'id': msg['id'], 'result': <String, Object?>{}});
              case 'model/list':
                final params = msg['params'] as Map<String, Object?>? ?? {};
                if (params['cursor'] == null) {
                  proc.sendJson({
                    'id': msg['id'],
                    'result': {
                      'data': [
                        {'id': 'm1', 'displayName': 'M1'},
                      ],
                      'nextCursor': 'c1',
                    },
                  });
                } else {
                  proc.sendJson({
                    'id': msg['id'],
                    'result': {
                      'data': [
                        {'id': 'm1', 'displayName': 'Duplicate M1'},
                        {'id': 'm2', 'displayName': 'M2', 'isDefault': true},
                      ],
                      'nextCursor': null,
                    },
                  });
                }
            }
          },
        );
        final node = buildNode(_FakeLauncher(Success(process)));

        final response = await node.readModelCatalog(workingDirectory: '.');

        expect(
          (process.sent[3]['params'] as Map<String, Object?>?)?['cursor'],
          'c1',
        );
        expect(process.killed, isTrue);
        expect(
          response,
          const ModelCatalogResponse.available(
            catalog: ModelCatalog(
              nodeType: NodeTypeId.codex,
              defaultModelId: 'm2',
              models: [
                CatalogModel(id: 'm1', label: 'M1'),
                CatalogModel(id: 'm2', label: 'M2'),
              ],
            ),
          ),
        );
      },
    );

    test('stops pagination if cursor repeats', () async {
      late _FakeDuplexProcess process;
      var listCalls = 0;
      process = _FakeDuplexProcess(
        onMessage: (msg, proc) {
          switch (msg['method']) {
            case 'initialize':
              proc.sendJson({'id': msg['id'], 'result': <String, Object?>{}});
            case 'model/list':
              listCalls++;
              proc.sendJson({
                'id': msg['id'],
                'result': {
                  'data': [
                    {'id': 'm$listCalls', 'displayName': 'M$listCalls'},
                  ],
                  'nextCursor': 'same',
                },
              });
          }
        },
      );
      final node = buildNode(_FakeLauncher(Success(process)));

      final response = await node.readModelCatalog(workingDirectory: '.');

      expect(listCalls, 2);
      expect(response, isA<ModelCatalogAvailable>());
    });

    test('returns unavailable and kills tree on JSON-RPC error', () async {
      late _FakeDuplexProcess process;
      process = _FakeDuplexProcess(
        onMessage: (msg, proc) {
          switch (msg['method']) {
            case 'initialize':
              proc.sendJson({'id': msg['id'], 'result': <String, Object?>{}});
            case 'model/list':
              proc.sendJson({
                'id': msg['id'],
                'error': {'code': -32601, 'message': 'Method not found'},
              });
          }
        },
      );
      final node = buildNode(_FakeLauncher(Success(process)));

      final response = await node.readModelCatalog(workingDirectory: '.');

      expect(process.killed, isTrue);
      expect(
        response,
        const ModelCatalogResponse.unavailable(
          nodeType: NodeTypeId.codex,
          reason: ModelCatalogUnavailableReason.probeFailed,
          message: 'Codex could not list its models. Refresh to try again.',
        ),
      );
      expect(
        logs.map((r) => r.message),
        contains(contains('native_listing_failed reason=JSON-RPC error')),
      );
    });

    test('returns unavailable and kills tree on timeout', () async {
      final process = _FakeDuplexProcess();
      final node = buildNode(_FakeLauncher(Success(process)));

      final response = await node.readModelCatalog(
        workingDirectory: '.',
        timeout: const Duration(milliseconds: 50),
      );

      expect(process.killed, isTrue);
      expect(
        response,
        isA<ModelCatalogUnavailable>().having(
          (r) => r.reason,
          'reason',
          ModelCatalogUnavailableReason.probeFailed,
        ),
      );
      expect(
        logs.map((r) => r.message),
        contains(contains('native_listing_failed reason=timeout')),
      );
    });

    test('returns unavailable when launcher fails to start', () async {
      final node = buildNode(
        _FakeLauncher(
          const FailureResult(NodeExecutionFailure('executable not found')),
        ),
      );

      final response = await node.readModelCatalog(workingDirectory: '.');

      expect(
        response,
        isA<ModelCatalogUnavailable>().having(
          (r) => r.reason,
          'reason',
          ModelCatalogUnavailableReason.probeFailed,
        ),
      );
      expect(
        logs.map((r) => r.message),
        contains(contains('native_listing_failed reason=failed to start')),
      );
    });

    test('returns unavailable when zero models are returned', () async {
      late _FakeDuplexProcess process;
      process = _FakeDuplexProcess(
        onMessage: (msg, proc) {
          switch (msg['method']) {
            case 'initialize':
              proc.sendJson({'id': msg['id'], 'result': <String, Object?>{}});
            case 'model/list':
              proc.sendJson({
                'id': msg['id'],
                'result': {'data': <Object?>[], 'nextCursor': null},
              });
          }
        },
      );
      final node = buildNode(_FakeLauncher(Success(process)));

      final response = await node.readModelCatalog(workingDirectory: '.');

      expect(process.killed, isTrue);
      expect(
        response,
        isA<ModelCatalogUnavailable>().having(
          (r) => r.reason,
          'reason',
          ModelCatalogUnavailableReason.probeFailed,
        ),
      );
      expect(
        logs.map((r) => r.message),
        contains(contains('native_listing_failed reason=no models')),
      );
    });

    test(
      'returns unavailable when app-server exits before responding',
      () async {
        late _FakeDuplexProcess process;
        process = _FakeDuplexProcess(
          onMessage: (msg, proc) {
            if (msg['method'] == 'initialize') {
              proc.closeStdout();
            }
          },
        );
        final node = buildNode(_FakeLauncher(Success(process)));

        final response = await node.readModelCatalog(workingDirectory: '.');

        expect(process.killed, isTrue);
        expect(
          logs.map((r) => r.message),
          contains(contains('app-server exited before responding')),
        );
        expect(response, isA<ModelCatalogUnavailable>());
      },
    );

    test(
      'returns unavailable on malformed response without result or error',
      () async {
        late _FakeDuplexProcess process;
        process = _FakeDuplexProcess(
          onMessage: (msg, proc) {
            if (msg['method'] == 'initialize') {
              proc.sendJson({'id': msg['id'], 'weird': true});
            }
          },
        );
        final node = buildNode(_FakeLauncher(Success(process)));

        final response = await node.readModelCatalog(workingDirectory: '.');

        expect(process.killed, isTrue);
        expect(
          logs.map((r) => r.message),
          contains(contains('malformed response')),
        );
        expect(response, isA<ModelCatalogUnavailable>());
      },
    );
  });

  group('HarnessModeNode with real CodexNode', () {
    test(
      'returns native catalog when codex-acp is notInstalled and skips ACP',
      () async {
        late _FakeDuplexProcess process;
        process = _FakeDuplexProcess(
          onMessage: (msg, proc) {
            switch (msg['method']) {
              case 'initialize':
                proc.sendJson({'id': msg['id'], 'result': <String, Object?>{}});
              case 'model/list':
                proc.sendJson({
                  'id': msg['id'],
                  'result': {
                    'data': [
                      {'id': 'gpt-6-luna', 'displayName': 'GPT-6-Luna'},
                    ],
                  },
                });
            }
          },
        );
        final acp = _FakeAcpNode()
          ..catalogResponse = const ModelCatalogResponse.available(
            catalog: ModelCatalog(
              nodeType: NodeTypeId.codex,
              models: [CatalogModel(id: 'acp-model', label: 'ACP')],
            ),
          );
        final modeNode = HarnessModeNode(
          acp: acp,
          headless: buildNode(_FakeLauncher(Success(process))),
          adapterDetector: _FakeDetector(
            const HarnessAdapterDetection(
              status: HarnessAdapterStatus.notInstalled,
            ),
          ),
        );

        final response = await modeNode.readModelCatalog(workingDirectory: '.');

        expect(acp.catalogCalls, 0);
        expect(
          response,
          const ModelCatalogResponse.available(
            catalog: ModelCatalog(
              nodeType: NodeTypeId.codex,
              models: [CatalogModel(id: 'gpt-6-luna', label: 'GPT-6-Luna')],
            ),
          ),
        );
      },
    );

    test(
      'falls back to ACP on JSON-RPC error when acpInUse and logs reason',
      () async {
        late _FakeDuplexProcess process;
        process = _FakeDuplexProcess(
          onMessage: (msg, proc) {
            switch (msg['method']) {
              case 'initialize':
                proc.sendJson({'id': msg['id'], 'result': <String, Object?>{}});
              case 'model/list':
                proc.sendJson({
                  'id': msg['id'],
                  'error': {'code': -32000, 'message': 'boom'},
                });
            }
          },
        );
        const acpCatalog = ModelCatalogResponse.available(
          catalog: ModelCatalog(
            nodeType: NodeTypeId.codex,
            models: [CatalogModel(id: 'acp-model', label: 'ACP')],
          ),
        );
        final acp = _FakeAcpNode()..catalogResponse = acpCatalog;
        final modeNode = HarnessModeNode(
          acp: acp,
          headless: buildNode(_FakeLauncher(Success(process))),
          adapterDetector: _FakeDetector(
            const HarnessAdapterDetection(
              status: HarnessAdapterStatus.acpInUse,
              version: '0.113.0',
            ),
          ),
        );

        final response = await modeNode.readModelCatalog(workingDirectory: '.');

        expect(acp.catalogCalls, 1);
        expect(response, acpCatalog);
        expect(
          logs.map((r) => r.message),
          contains(contains('native_listing_failed reason=JSON-RPC error')),
        );
      },
    );

    test('falls back to ACP on timeout when acpInUse', () async {
      final process = _FakeDuplexProcess();
      const acpCatalog = ModelCatalogResponse.available(
        catalog: ModelCatalog(
          nodeType: NodeTypeId.codex,
          models: [CatalogModel(id: 'acp-model', label: 'ACP')],
        ),
      );
      final acp = _FakeAcpNode()..catalogResponse = acpCatalog;
      final headless = buildNode(_FakeLauncher(Success(process)));
      final modeNode = HarnessModeNode(
        acp: acp,
        headless: _ShortTimeoutCodexWrapper(headless),
        adapterDetector: _FakeDetector(
          const HarnessAdapterDetection(
            status: HarnessAdapterStatus.acpInUse,
            version: '0.113.0',
          ),
        ),
      );

      final response = await modeNode.readModelCatalog(workingDirectory: '.');

      expect(acp.catalogCalls, 1);
      expect(response, acpCatalog);
      expect(
        logs.map((r) => r.message),
        contains(contains('native_listing_failed reason=timeout')),
      );
    });
  });
}

/// Delegates [readModelCatalog] to [inner] with a short timeout so the
/// [HarnessModeNode] timeout fallback test finishes in milliseconds.
final class _ShortTimeoutCodexWrapper extends Node {
  const new(this.inner);

  final CodexNode inner;

  @override
  String get typeId => inner.typeId;

  @override
  TranscriptInterpreter createTranscriptInterpreter() =>
      inner.createTranscriptInterpreter();

  @override
  Future<ModelCatalogResponse> readModelCatalog({
    required String workingDirectory,
    ModelCatalogTrace? trace,
  }) => inner.readModelCatalog(
    workingDirectory: workingDirectory,
    trace: trace,
    timeout: const Duration(milliseconds: 50),
  );

  @override
  Future<Result<NodeOutcome>> execute(NodeExecutionContext context) =>
      inner.execute(context);
}

final class _FakeDetector implements HarnessAdapterDetector {
  new(this.next);

  @override
  HarnessId get harnessId => HarnessId.codex;

  @override
  String get executableName => 'codex-acp';

  @override
  String get minimumVersion => '0.113.0';

  final HarnessAdapterDetection next;

  @override
  Future<HarnessAdapterDetection> detect() async => next;
}

final class _FakeAcpNode extends Node {
  @override
  String get typeId => NodeTypeId.codex;

  int catalogCalls = 0;
  ModelCatalogResponse? catalogResponse;

  @override
  TranscriptInterpreter createTranscriptInterpreter() =>
      const PlainTextTranscriptInterpreter();

  @override
  Future<ModelCatalogResponse> readModelCatalog({
    required String workingDirectory,
    ModelCatalogTrace? trace,
  }) async {
    catalogCalls++;
    return catalogResponse!;
  }

  @override
  Future<Result<NodeOutcome>> execute(NodeExecutionContext context) =>
      throw UnimplementedError();
}

final class _UnusedRunner implements NodeProcessRunner {
  const new();

  @override
  Future<Result<ProcessExecutionResult>> run(
    ProcessInvocation invocation, {
    NodeOutputCallback? onOutput,
  }) => throw UnimplementedError();
}

final class _FakeLauncher implements DuplexProcessLauncher {
  new(this.result);

  final Result<DuplexProcess> result;
  ProcessInvocation? lastInvocation;

  @override
  Future<Result<DuplexProcess>> start(ProcessInvocation invocation) async {
    lastInvocation = invocation;
    return result;
  }
}

final class _FakeDuplexProcess implements DuplexProcess {
  new({this.onMessage, this.killResult = const Success<void>(null)}) {
    _stdinController.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          if (line.trim().isEmpty) return;
          final msg = jsonDecode(line) as Map<String, Object?>;
          sent.add(msg);
          if (onMessage != null) {
            scheduleMicrotask(() => onMessage!(msg, this));
          }
        });
  }

  final void Function(Map<String, Object?> msg, _FakeDuplexProcess process)?
  onMessage;
  final Result<void> killResult;

  final StreamController<List<int>> _stdoutController =
      StreamController<List<int>>();
  final StreamController<List<int>> _stderrController =
      StreamController<List<int>>();
  final StreamController<List<int>> _stdinController =
      StreamController<List<int>>();
  final Completer<int> _exitCodeCompleter = Completer<int>();

  final List<Map<String, Object?>> sent = [];
  bool killed = false;

  void sendJson(Map<String, Object?> payload) {
    sendLine(jsonEncode(payload));
  }

  void sendLine(String line) {
    if (!_stdoutController.isClosed) {
      _stdoutController.add(utf8.encode('$line\n'));
    }
  }

  void closeStdout() {
    if (!_stdoutController.isClosed) {
      unawaited(_stdoutController.close());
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
      await _stdoutController.close();
    }
    if (!_stderrController.isClosed) {
      await _stderrController.close();
    }
    return killResult;
  }
}
