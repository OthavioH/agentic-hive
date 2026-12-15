import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_repository.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_trace.dart';
import 'package:agentic_hive_backend/src/domain/nodes/claude_code_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/claude_model_list.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_execution_context.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';

final class _FakeProcessRunner implements NodeProcessRunner {
  new(this.next);

  Result<ProcessExecutionResult> next;
  ProcessInvocation? lastInvocation;

  @override
  Future<Result<ProcessExecutionResult>> run(
    ProcessInvocation invocation, {
    NodeOutputCallback? onOutput,
  }) async {
    lastInvocation = invocation;
    return next;
  }
}

void main() {
  const validStdout = '''
{"type":"control_response","response":{"subtype":"success","request_id":"hive-list-models","response":{"models":[{"value":"default","displayName":"Default (recommended)","supportsEffort":true,"supportedEffortLevels":["low","high"]}]}}}
''';

  late _FakeProcessRunner runner;
  late ClaudeCodeNode node;
  late List<LogRecord> logs;

  setUp(() {
    hierarchicalLoggingEnabled = true;
    runner = _FakeProcessRunner(
      const Success(ProcessExecutionResult(exitCode: 0, stdout: validStdout)),
    );
    node = ClaudeCodeNode(
      processRunner: runner,
      resultContract: const FileResultContract(),
      agentPromptResolver: const ToolAgentResolver(),
    );
    logs = <LogRecord>[];
    final logger = Logger('model_catalog')..level = Level.INFO;
    final sub = logger.onRecord.listen(logs.add);
    addTearDown(sub.cancel);
  });

  test('invokes claude -p with exact arguments and returns catalog', () async {
    final trace = ModelCatalogTrace();
    final response = await node.readModelCatalog(
      workingDirectory: '/tmp/work',
      trace: trace,
    );

    final invocation = runner.lastInvocation!;
    expect(invocation.executable, 'claude');
    expect(invocation.arguments, const <String>[
      '-p',
      '--input-format',
      'stream-json',
      '--output-format',
      'stream-json',
      '--verbose',
      '--strict-mcp-config',
      '--settings',
      '{"disableAllHooks":true}',
    ]);
    expect(invocation.workingDirectory, '/tmp/work');
    expect(invocation.stdinContent, claudeListModelsRequestLine());
    expect(invocation.timeout, const Duration(seconds: 15));
    expect(invocation.runId, isNull);

    expect(response, isA<ModelCatalogAvailable>());
    final catalog = (response as ModelCatalogAvailable).catalog;
    expect(catalog.nodeType, NodeTypeId.claudeCode);
    expect(catalog.defaultModelId, 'default');
    expect(catalog.models.single.levels.length, 2);

    expect(trace.source, ModelCatalogSource.native);
    expect(trace.executable, 'claude');
    expect(trace.phasesMs.containsKey('listMs'), isTrue);
    expect(logs, isEmpty);
  });

  test('maps failures to probeFailed and logs reason at INFO', () async {
    final cases =
        <
          ({
            String name,
            Result<ProcessExecutionResult> result,
            String reasonPrefix,
          })
        >[
          (
            name: 'start failure',
            result: const FailureResult(NodeExecutionFailure('not found')),
            reasonPrefix: 'failed to start: not found',
          ),
          (
            name: 'non-zero exit',
            result: const Success(
              ProcessExecutionResult(exitCode: 1, stdout: validStdout),
            ),
            reasonPrefix: 'exit code 1',
          ),
          (
            name: 'timeout',
            result: const Success(
              ProcessExecutionResult(exitCode: -1, timedOut: true),
            ),
            reasonPrefix: 'timeout after 15 s',
          ),
          (
            name: 'malformed stdout',
            result: const Success(
              ProcessExecutionResult(exitCode: 0, stdout: '{"type":"control'),
            ),
            reasonPrefix: 'no control_response',
          ),
          (
            name: 'error control_response',
            result: const Success(
              ProcessExecutionResult(
                exitCode: 0,
                stdout: '''
{"type":"control_response","response":{"subtype":"error","request_id":"hive-list-models","error":"Unsupported"}}
''',
              ),
            ),
            reasonPrefix: 'error control_response: Unsupported',
          ),
        ];

    for (final c in cases) {
      logs.clear();
      runner.next = c.result;

      final response = await node.readModelCatalog(workingDirectory: '.');

      expect(
        response,
        const ModelCatalogResponse.unavailable(
          nodeType: NodeTypeId.claudeCode,
          reason: ModelCatalogUnavailableReason.probeFailed,
          message:
              'Claude Code could not list its models. Refresh to try again.',
        ),
        reason: c.name,
      );
      expect(
        logs.any(
          (r) =>
              r.level == Level.INFO &&
              r.message.contains('nodeType=claude_code') &&
              r.message.contains(
                'native_listing_failed reason=${c.reasonPrefix}',
              ),
        ),
        isTrue,
        reason: '${c.name}: logs were ${logs.map((r) => r.message).toList()}',
      );
    }
  });
}
