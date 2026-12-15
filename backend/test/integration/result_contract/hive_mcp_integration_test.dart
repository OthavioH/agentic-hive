import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/agentic_hive_backend.dart';
import 'package:agentic_hive_backend/src/data/result_contract/hive_result_contract.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_execution_context.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/pauses/human_answer_format.dart';
import 'package:agentic_hive_backend/src/domain/result_contract/human_pause_gateway.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:get_it/get_it.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../http/support/harness.dart';
import '../mcp_tools/support/hive_mcp_kernel.dart';
import '../mcp_tools/support/mcp_stdio_client.dart';

void main() {
  final hiveMcp = useCompiledHiveMcp();
  late Directory tempDir;
  late String targetFolder;
  late GetIt di;
  late Backend backend;

  setUp(() async {
    tempDir = await createTempDir();
    final dataDir = p.join(tempDir.path, 'data');
    targetFolder = p.join(tempDir.path, 'ws');
    await Directory(targetFolder).create(recursive: true);

    di = GetIt.asNewInstance();
    backend = await Backend.start(
      config: configFor(dataDir),
      di: di,
      consoleOut: discardingSink(),
    ).timeout(ioTimeout);
    addTearDown(() => backend.stop().timeout(ioTimeout));
  });

  Future<McpStdioClient> spawnMcp({
    required String runId,
    required String nodeId,
    required int attempt,
  }) async {
    final process = await Process.start(Platform.resolvedExecutable, <String>[
      hiveMcp(),
      '--socket',
      backend.socketPath,
      '--run-id',
      runId,
      '--node-id',
      nodeId,
      '--attempt',
      attempt.toString(),
    ]);
    final client = McpStdioClient(process);
    addTearDown(client.close);
    return client;
  }

  test('hive-mcp stdio proxy handles initialize, tools/list, report_result, and ask_human', () async {
    final contract = di<ResultContract>() as HiveResultContract;
    final gateway = di<HumanPauseGateway>();

    final session = (await contract.openSession(
      NodeExecutionContext(
        runId: 'run-int-1',
        nodeId: 'node-int-1',
        targetFolder: targetFolder,
      ),
    )).valueOrNull!;
    addTearDown(session.dispose);

    final mcp = await spawnMcp(
      runId: 'run-int-1',
      nodeId: 'node-int-1',
      attempt: 1,
    );

    final initResponse = await mcp.sendRequest('initialize', <String, Object?>{
      'protocolVersion': '2025-03-26',
      'capabilities': <String, Object?>{},
      'clientInfo': <String, Object?>{'name': 'test-client', 'version': '1.0'},
    });
    expect(initResponse['error'], isNull);
    await mcp.sendNotification('notifications/initialized');

    final toolsResponse = await mcp.sendRequest('tools/list');
    final toolsResult = toolsResponse['result']! as Map<String, Object?>;
    final tools = (toolsResult['tools']! as List<Object?>)
        .cast<Map<String, Object?>>();
    expect(
      tools.map((t) => t['name']),
      containsAll(<String>['report_result', 'ask_human']),
    );

    // 1. Invalid report_result -> isError: true (retryable)
    final invalidCall = await mcp.sendRequest('tools/call', <String, Object?>{
      'name': 'report_result',
      'arguments': <String, Object?>{
        'status': 'invalid_status',
        'summary': 'Bad status.',
      },
    });
    final invalidResult = invalidCall['result']! as Map<String, Object?>;
    expect(invalidResult['isError'], isTrue);

    // 2. Valid report_result -> accepted and locked
    final validCall = await mcp.sendRequest('tools/call', <String, Object?>{
      'name': 'report_result',
      'arguments': <String, Object?>{
        'status': 'onSuccess',
        'summary': 'All done via MCP.',
        'data': <String, Object?>{'count': 1},
        'artifacts': <String>['lib/out.dart'],
      },
    });
    final validResult = validCall['result']! as Map<String, Object?>;
    expect(validResult['isError'], isNot(true));

    // 3. Duplicate report_result -> isError: true without overwriting
    final duplicateCall = await mcp.sendRequest('tools/call', <String, Object?>{
      'name': 'report_result',
      'arguments': <String, Object?>{
        'status': 'onFailure',
        'summary': 'Should not overwrite.',
      },
    });
    final duplicateResult = duplicateCall['result']! as Map<String, Object?>;
    expect(duplicateResult['isError'], isTrue);

    final locked = await contract.readReport(
      NodeExecutionContext(
        runId: 'run-int-1',
        nodeId: 'node-int-1',
        targetFolder: targetFolder,
      ),
    );
    expect(locked.valueOrNull?.status, ResultContractStatus.success);
    expect(locked.valueOrNull?.summary, 'All done via MCP.');

    // 4. ask_human -> blocks until human submits answer
    final askFuture = mcp.sendRequest('tools/call', <String, Object?>{
      'name': 'ask_human',
      'arguments': <String, Object?>{
        'question': 'Proceed with deployment?',
        'options': <String>['Yes', 'No'],
      },
    });

    while (gateway.pendingForRun('run-int-1').isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    final pending = gateway.pendingForRun('run-int-1').single;
    expect(pending.questions, const [
      Question(
        question: 'Proceed with deployment?',
        suggestions: ['Yes', 'No'],
      ),
    ]);
    gateway.submitAnswer(pauseId: pending.pauseId, answer: 'Yes');

    final askResponse = await askFuture;
    final askResult = askResponse['result']! as Map<String, Object?>;
    expect(askResult['isError'], isNot(true));
    final content = (askResult['content']! as List<Object?>)
        .cast<Map<String, Object?>>();
    expect(content.single['text'], 'Yes');

    // 5. ask_human -> unblocks with error when run is cancelled
    final cancelledAskFuture = mcp.sendRequest('tools/call', <String, Object?>{
      'name': 'ask_human',
      'arguments': <String, Object?>{'question': 'Still there?'},
    });

    while (gateway.pendingForRun('run-int-1').isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    gateway.cancelRun('run-int-1');

    final cancelledResponse = await cancelledAskFuture;
    final cancelledResult =
        cancelledResponse['result']! as Map<String, Object?>;
    expect(cancelledResult['isError'], isTrue);
  });

  test('rejects internal route requests carrying an Origin header', () async {
    final client = openClient(backend.socketPath);
    final response = await client.post(
      '/api/v1/internal/runs/r1/nodes/n1/attempts/1/report-result',
      headers: const <String, String>{'origin': 'https://evil.example'},
      body: jsonEncode(const <String, Object?>{
        'status': 'onSuccess',
        'summary': 'Blocked.',
      }),
    );

    expect(response.statusCode, 403);
    expect(
      ApiError.fromJson(response.json).code,
      ApiErrorCode.originNotAllowed,
    );
  });

  test('ask_human returns 404 when attempt is not registered', () async {
    final client = openClient(backend.socketPath);
    final response = await client.post(
      '/api/v1/internal/runs/unknown-run/nodes/unknown-node/attempts/1/ask-human',
      body: jsonEncode(const <String, Object?>{'question': 'Anyone there?'}),
    );

    expect(response.statusCode, 404);
    expect(ApiError.fromJson(response.json).code, ApiErrorCode.notFound);
  });

  group('ask_human questions validation and boundaries', () {
    Future<void> openRunSession(String runId, String nodeId) async {
      final contract = di<ResultContract>() as HiveResultContract;
      final session = (await contract.openSession(
        NodeExecutionContext(
          runId: runId,
          nodeId: nodeId,
          targetFolder: targetFolder,
        ),
      )).valueOrNull!;
      addTearDown(session.dispose);
    }

    test('rejects invalid ask_human payloads with 400 and no pause', () async {
      const runId = 'run-val-1';
      const nodeId = 'node-val-1';
      await openRunSession(runId, nodeId);
      final gateway = di<HumanPauseGateway>();
      final client = openClient(backend.socketPath);
      const path =
          '/api/v1/internal/runs/$runId/nodes/$nodeId/attempts/1/ask-human';

      final invalidCases =
          <({String name, Map<String, Object?> body, String field})>[
            (
              name: 'both shapes',
              body: {
                'questions': [
                  {'question': 'Q1'},
                ],
                'question': 'Legacy?',
              },
              field: 'questions',
            ),
            (
              name: 'neither shape',
              body: <String, Object?>{},
              field: 'questions',
            ),
            (
              name: 'empty questions list',
              body: {'questions': <Object?>[]},
              field: 'questions',
            ),
            (
              name: '11 questions',
              body: {
                'questions': [
                  for (var i = 1; i <= 11; i++) {'question': 'Q$i'},
                ],
              },
              field: 'questions',
            ),
            (
              name: '11 suggestions',
              body: {
                'questions': [
                  {
                    'question': 'Q1',
                    'suggestions': [for (var i = 1; i <= 11; i++) 'S$i'],
                  },
                ],
              },
              field: 'suggestions',
            ),
            (
              name: 'blank question',
              body: {
                'questions': [
                  {'question': '   '},
                ],
              },
              field: 'questions[1].question',
            ),
            (
              name: 'blank suggestion',
              body: {
                'questions': [
                  {
                    'question': 'Q1',
                    'suggestions': ['ok', ' '],
                  },
                ],
              },
              field: 'questions[1].suggestions[2]',
            ),
            (
              name: 'legacy options with 11 items',
              body: {
                'question': 'Legacy?',
                'options': [for (var i = 1; i <= 11; i++) 'O$i'],
              },
              field: 'options',
            ),
            (
              name: 'legacy options with blank entry',
              body: {
                'question': 'Legacy?',
                'options': ['Yes', '   '],
              },
              field: 'options[2]',
            ),
            (
              name: 'questions not a list',
              body: {'questions': 'not a list'},
              field: 'questions',
            ),
            (
              name: 'question item not a map',
              body: {
                'questions': ['not a map'],
              },
              field: 'questions[1]',
            ),
            (
              name: 'suggestions not a list of strings',
              body: {
                'questions': [
                  {
                    'question': 'Q1',
                    'suggestions': [123],
                  },
                ],
              },
              field: 'questions[1].suggestions[1]',
            ),
          ];

      for (final c in invalidCases) {
        final response = await client.post(path, body: jsonEncode(c.body));
        expect(response.statusCode, 400, reason: c.name);
        final err = ApiError.fromJson(response.json);
        expect(err.code, ApiErrorCode.badRequest, reason: c.name);
        expect(err.message, contains(c.field), reason: c.name);
        expect(gateway.pendingForRun(runId), isEmpty, reason: c.name);
      }
    });

    test(
      'accepts boundary of 10 questions with 10 suggestions and duplicates',
      () async {
        const runId = 'run-bound-1';
        const nodeId = 'node-bound-1';
        await openRunSession(runId, nodeId);
        final gateway = di<HumanPauseGateway>();
        final client = openClient(backend.socketPath);

        final responseFuture = client.post(
          '/api/v1/internal/runs/$runId/nodes/$nodeId/attempts/1/ask-human',
          body: jsonEncode({
            'questions': [
              for (var i = 0; i < 10; i++)
                {
                  'question': 'Same question?',
                  'suggestions': [for (var j = 0; j < 10; j++) 'Same opt'],
                },
            ],
          }),
        );

        while (gateway.pendingForRun(runId).isEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        final pending = gateway.pendingForRun(runId).single;
        expect(pending.questions, hasLength(10));
        expect(pending.questions.first.suggestions, hasLength(10));

        gateway.submitAnswer(pauseId: pending.pauseId, answer: 'done');
        final response = await responseFuture;
        expect(response.statusCode, 200);
      },
    );

    test('multi-question round trip via MCP stdio delivers ordered questions '
        'and formatted Markdown', () async {
      const runId = 'run-multi-1';
      const nodeId = 'node-multi-1';
      await openRunSession(runId, nodeId);
      final gateway = di<HumanPauseGateway>();
      final mcp = await spawnMcp(runId: runId, nodeId: nodeId, attempt: 1);

      final initResponse = await mcp.sendRequest(
        'initialize',
        <String, Object?>{
          'protocolVersion': '2025-03-26',
          'capabilities': <String, Object?>{},
          'clientInfo': <String, Object?>{
            'name': 'test-client',
            'version': '1.0',
          },
        },
      );
      expect(initResponse['error'], isNull);
      await mcp.sendNotification('notifications/initialized');

      final askFuture = mcp.sendRequest('tools/call', <String, Object?>{
        'name': 'ask_human',
        'arguments': <String, Object?>{
          'questions': <Map<String, Object?>>[
            <String, Object?>{
              'question': 'Q one',
              'suggestions': <String>['a', 'b'],
            },
            <String, Object?>{'question': 'Q two'},
            <String, Object?>{
              'question': 'Q three',
              'suggestions': <String>['x'],
            },
          ],
        },
      });

      while (gateway.pendingForRun(runId).isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final pending = gateway.pendingForRun(runId).single;
      expect(pending.questions, const <Question>[
        Question(question: 'Q one', suggestions: <String>['a', 'b']),
        Question(question: 'Q two'),
        Question(question: 'Q three', suggestions: <String>['x']),
      ]);

      gateway.submitAnswer(
        pauseId: pending.pauseId,
        answer: formatHumanAnswer(
          questions: pending.questions,
          answers: const <String>['a', '', 'my own'],
        ),
      );

      final askResponse = await askFuture;
      final askResult = askResponse['result']! as Map<String, Object?>;
      expect(askResult['isError'], isNot(true));
      final content = (askResult['content']! as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(
        content.single['text'],
        '**Q1. Q one**\na\n\n'
        '**Q2. Q two**\n_(skipped)_\n\n'
        '**Q3. Q three**\nmy own',
      );
    });
  });
}
