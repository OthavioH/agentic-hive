@Timeout(Duration(seconds: 60))
library;

import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_harness_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/cancel_signal.dart';
import 'package:agentic_hive_backend/src/domain/nodes/claude_code_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/codex_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_execution_context.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_outcome.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';

const Map<String, Object?> _report = {
  'report': {'status': 'success'},
};
const Map<String, Object?> _respond = {
  'respond': {'stopReason': 'end_turn'},
};

Map<String, Object?> _permission(String title, String kind) => {
  'request': {
    'method': 'session/request_permission',
    'params': {
      'sessionId': 'sess-1',
      'toolCall': {'toolCallId': 'c', 'title': title, 'kind': kind},
      'options': [
        {'optionId': 'once', 'name': 'Once', 'kind': 'allow_once'},
        {'optionId': 'no', 'name': 'No', 'kind': 'reject_once'},
      ],
    },
  },
};

Map<String, Object?> _option(String category, List<String> values) => {
  'id': category,
  'name': category,
  'category': category,
  'options': [
    for (final value in values) {'value': value, 'name': value},
  ],
};

typedef _Adapter = ({
  String name,
  AcpHarnessNode Function({
    required DuplexProcessLauncher processLauncher,
    required ResultContract resultContract,
    required AgentPromptResolver agentPromptResolver,
    void Function(ModelCatalog)? onSessionCatalog,
  })
  build,
  String typeId,
  String bypass,
});

void main() {
  late Directory workspace;
  late Directory side;
  late RedirectingDuplexLauncher launcher;
  late List<String> output;
  var runs = 0;

  setUp(() {
    workspace = Directory.systemTemp.createTempSync('hive_adapter_ws_');
    side = Directory.systemTemp.createTempSync('hive_adapter_side_');
    output = <String>[];
  });

  tearDown(() async {
    await deleteFolder(workspace);
    await deleteFolder(side);
  });

  Object? recorded(String name) =>
      jsonDecode(File(p.join(workspace.path, name)).readAsStringSync());

  List<Map<String, Object?>> recordedLines(String name) =>
      File(p.join(workspace.path, name))
          .readAsLinesSync()
          .map((line) => jsonDecode(line) as Map<String, Object?>)
          .toList();

  final adapters = <_Adapter>[
    (
      name: 'claude-agent-acp',
      build: ClaudeCodeAcpNode.new,
      typeId: NodeTypeId.claudeCode,
      bypass: 'bypassPermissions',
    ),
    (
      name: 'codex-acp',
      build: CodexAcpNode.new,
      typeId: NodeTypeId.codex,
      bypass: 'agent-full-access',
    ),
  ];

  for (final adapter in adapters) {
    group(adapter.name, () {
      Future<Result<NodeOutcome>> run(
        List<Map<String, Object?>> steps, {
        Map<String, Object?> scenario = const {},
        JsonMap config = const {},
        bool fullPermissions = false,
        List<RunAttachmentFile> attachments = const [],
        CancelSignal? cancelSignal,
        Future<Result<String>> Function(PermissionRequest)? requestPermission,
        void Function(ModelCatalog)? onSessionCatalog,
      }) {
        launcher = RedirectingDuplexLauncher(
          writeScenario(side, {...scenario, 'steps': steps}),
        );
        final node = adapter.build(
          processLauncher: launcher,
          resultContract: const FileResultContract(),
          agentPromptResolver: const ToolAgentResolver(),
          onSessionCatalog: onSessionCatalog,
        );
        return node
            .execute(
              NodeExecutionContext(
                runId: 'adapter-run-${runs++}',
                nodeId: 'node-1',
                targetFolder: workspace.path,
                resultJsonPath: p.join(side.path, 'results', 'r.json'),
                fullPermissions: fullPermissions,
                runAttachments: attachments,
                cancelSignal: cancelSignal,
                requestPermission: requestPermission,
                onOutput: (stream, line) => output.add(line),
                config: {
                  'agentId': 'dev',
                  'additionalInstructions': 'PROMPT MARKER',
                  ...config,
                },
              ),
            )
            .then((result) {
              // Shown only when the test fails, so a CI flake names its cause.
              printOnFailure(
                'run: ${result.failureOrNull?.message ?? 'succeeded'}\n'
                '${output.join('\n')}',
              );
              return result;
            });
      }

      void expectSucceeded(Result<NodeOutcome> result) => expect(
        result.valueOrNull?.outputLabel,
        NodeOutput.onSuccess,
        reason:
            'run failed: ${result.failureOrNull?.message}\n'
            '${output.join('\n')}',
      );

      test(
        'runs the bare adapter, grants the folders through session/new',
        () async {
          final attachment = p.join(side.path, 'attachments', 'a.txt');

          final result = await run(
            [_report, _respond],
            config: {
              'extraArgs': ['--extra'],
            },
            attachments: [
              RunAttachmentFile(path: attachment, fileName: 'a.txt'),
            ],
          );

          expect(result.valueOrNull?.outputLabel, NodeOutput.onSuccess);
          expect(launcher.invocations.single.executable, adapter.name);
          expect(recorded('argv.json'), ['--extra']);
          expect(
            launcher.invocations.single.arguments.join(' '),
            isNot(contains('PROMPT MARKER')),
          );
          expect(
            jsonEncode(recorded('prompt.json')),
            contains('PROMPT MARKER'),
          );
          final created = recorded('session_new.json')! as Map;
          expect(created['additionalDirectories'], [
            p.join(side.path, 'results'),
            p.dirname(attachment),
          ]);
          final server = (created['mcpServers']! as List).single as Map;
          expect(server['name'], 'hive');
        },
      );

      test('grants no folder without paths', () {
        final node = adapter.build(
          processLauncher: RedirectingDuplexLauncher('unused'),
          resultContract: const FileResultContract(),
          agentPromptResolver: const ToolAgentResolver(),
        );

        expect(node.buildAdditionalDirectories(), isEmpty);
        expect(
          node.buildAdditionalDirectories(resultsDir: '', attachmentsDir: ''),
          isEmpty,
        );
      });

      test('grants only the results folder without attachments', () async {
        await run([_report, _respond]);

        expect(
          (recorded('session_new.json')! as Map)['additionalDirectories'],
          [p.join(side.path, 'results')],
        );
      });

      test('Full permissions selects the bypass mode', () async {
        await run(
          [_report, _respond],
          scenario: {
            'configOptions': [
              _option('mode', ['default', adapter.bypass]),
            ],
          },
          fullPermissions: true,
        );

        expect(
          recordedLines('set_config.jsonl').single['value'],
          adapter.bypass,
        );
      });

      test('names its harness in the permission request', () async {
        final asked = <PermissionRequest>[];

        final result = await run(
          [_permission('shell', 'execute'), _report, _respond],
          requestPermission: (request) async {
            asked.add(request);
            return const Success('once');
          },
        );

        expectSucceeded(result);
        expect('harness.${asked.single.harness.wireName}', adapter.typeId);
        expect(
          ((recordedLines('replies.jsonl').single['result']! as Map)['outcome']
              as Map)['optionId'],
          'once',
        );
      });

      test('reports session catalog from session/new configOptions', () async {
        final captured = <ModelCatalog>[];
        final result = await run(
          [_report, _respond],
          scenario: {
            'configOptions': [
              {
                'id': 'model',
                'name': 'Model',
                'category': 'model',
                'type': 'select',
                'currentValue': 'sonnet',
                'options': [
                  {'value': 'sonnet', 'name': 'Sonnet'},
                  {'value': 'opus', 'name': 'Opus'},
                ],
              },
              {
                'id': 'reasoning',
                'name': 'Reasoning',
                'category': 'thought_level',
                'type': 'select',
                'currentValue': 'medium',
                'options': [
                  {'value': 'medium', 'name': 'Medium'},
                  {'value': 'high', 'name': 'High'},
                ],
              },
            ],
          },
          config: {'model': 'opus'},
          onSessionCatalog: captured.add,
        );

        expectSucceeded(result);
        expect(captured, hasLength(1));
        final catalog = captured.single;
        expect(catalog.nodeType, adapter.typeId);
        expect(catalog.defaultModelId, 'sonnet');
        expect(catalog.models.map((m) => m.id), ['sonnet', 'opus']);
        expect(catalog.models.first.levelsKnown, isTrue);
        expect(catalog.models.first.levels.map((l) => l.id), [
          'medium',
          'high',
        ]);
        expect(catalog.models.last.levelsKnown, isFalse);

        final emptyCaptured = <ModelCatalog>[];
        final emptyResult = await run([
          _report,
          _respond,
        ], onSessionCatalog: emptyCaptured.add);
        expectSucceeded(emptyResult);
        expect(emptyCaptured, isEmpty);
      });

      test('answers permissions with Full permissions off', () async {
        final result = await run(
          [
            _permission('shell', 'execute'),
            _permission('report_result', 'other'),
            _report,
            _respond,
          ],
          scenario: {
            'configOptions': [
              _option('mode', ['default', adapter.bypass]),
            ],
          },
        );

        expectSucceeded(result);
        expect(
          [
            for (final reply in recordedLines('replies.jsonl'))
              ((reply['result']! as Map)['outcome'] as Map)['optionId'],
          ],
          ['no', 'once'],
        );
        expect(
          File(p.join(workspace.path, 'set_config.jsonl')).existsSync(),
          isFalse,
        );
      });

      test('maps an authentication error', () async {
        final result = await run([
          {
            'errorResponse': {'code': -32000, 'message': 'login needed'},
          },
        ]);

        expect(
          result.failureOrNull,
          isA<HarnessAuthenticationFailure>().having(
            (f) => f.harnessType,
            'harnessType',
            adapter.typeId,
          ),
        );
      });

      const quota = <String, Object?>{
        'errorResponse': {
          'code': -32603,
          'message': 'Internal error',
          'data': {'reason': 'usage_limit_reached'},
        },
      };

      test('maps a rate limit without a report', () async {
        final result = await run([quota]);

        expect(
          result.failureOrNull,
          isA<HarnessRateLimitFailure>().having(
            (f) => f.harnessType,
            'harnessType',
            adapter.typeId,
          ),
        );
      });

      test('ignores a rate limit after a report', () async {
        final result = await run([_report, quota]);

        expect(result.valueOrNull?.outputLabel, NodeOutput.onSuccess);
      });

      test(
        'sets the model first, then ignores an unoffered effort with a warning',
        () async {
          final modelOption = _option('model', ['model-a']);
          final result = await run(
            [_report, _respond],
            scenario: {
              'configOptions': [
                modelOption,
                _option('thought_level', ['low', 'medium', 'high']),
              ],
            },
            config: {'model': 'model-a', 'effort': 'max'},
          );

          expect(result.isSuccess, isTrue);
          expect(
            [
              for (final line in recordedLines('set_config.jsonl'))
                '${line['configId']}=${line['value']}',
            ],
            ['model=model-a'],
          );
          expect(
            output.join(' '),
            contains('Warning: Effort "max" is not offered'),
          );
        },
      );

      test('cancel sends session/cancel and kills the tree', () async {
        final signal = CancelSignal();
        final result = run([
          {'spawnChild': true},
          {'ignoreCancel': true},
        ], cancelSignal: signal);
        final prompt = File(p.join(workspace.path, 'prompt.json'));
        final child = File(p.join(workspace.path, 'child.pid'));
        for (
          var i = 0;
          !(prompt.existsSync() && child.existsSync()) && i < 200;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }

        await signal.request();

        expect((await result).failureOrNull?.message, 'ACP session cancelled.');
        expect(recorded('cancel.json'), {'sessionId': 'sess-1'});
        expect(isProcessAlive(recorded('child.pid')! as int), isFalse);
      });

      test('a response without a report is a failure', () async {
        final result = await run([_respond]);

        expect(result.failureOrNull?.message, contains('without submitting'));
      });

      test('allows concurrent sessions without queueing', () async {
        final sharedLauncher = RedirectingDuplexLauncher(
          writeScenario(side, {
            'steps': [
              {'hangUntilCancel': true},
            ],
          }),
        );
        final signal = CancelSignal();
        NodeExecutionContext makeContext(String id) => NodeExecutionContext(
          runId: 'adapter-conc-$id',
          nodeId: 'node-$id',
          targetFolder: workspace.path,
          resultJsonPath: p.join(side.path, 'results', '$id.json'),
          cancelSignal: signal,
          config: const {'additionalInstructions': 'x'},
          onOutput: (_, line) => output.add(line),
        );
        final nodeA = adapter.build(
          processLauncher: sharedLauncher,
          resultContract: const FileResultContract(),
          agentPromptResolver: const ToolAgentResolver(),
        );
        final nodeB = adapter.build(
          processLauncher: sharedLauncher,
          resultContract: const FileResultContract(),
          agentPromptResolver: const ToolAgentResolver(),
        );

        final futureA = nodeA.execute(makeContext('a'));
        final futureB = nodeB.execute(makeContext('b'));
        for (var i = 0; sharedLauncher.invocations.length < 2 && i < 200; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }

        expect(sharedLauncher.invocations, hasLength(2));
        expect(output.where((line) => line.contains('Waiting for')), isEmpty);

        await signal.request();
        await Future.wait([futureA, futureB]);
      });
    });
  }
}
