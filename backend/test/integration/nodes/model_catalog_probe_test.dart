@Timeout(Duration(seconds: 60))
library;

import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_harness_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_session_gate.dart';
import 'package:agentic_hive_backend/src/domain/nodes/antigravity_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/claude_code_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/codex_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';
import '../../unit/acp/acp_capture.dart';

final class _FailingLauncher implements DuplexProcessLauncher {
  const new(this.message);

  final String message;

  @override
  Future<Result<DuplexProcess>> start(ProcessInvocation invocation) async =>
      FailureResult(NodeExecutionFailure(message));
}

void main() {
  late Directory workspace;
  late Directory side;

  setUp(() {
    workspace = Directory.systemTemp.createTempSync('hive_catalog_ws_');
    side = Directory.systemTemp.createTempSync('hive_catalog_side_');
  });

  tearDown(() async {
    await deleteFolder(workspace);
    await deleteFolder(side);
  });

  AcpHarnessNode buildNode(String harness, DuplexProcessLauncher launcher) =>
      switch (harness) {
        'antigravity' => AntigravityNode(
          sessionGate: AcpSessionGate(),
          processLauncher: launcher,
          resultContract: const FileResultContract(),
          agentPromptResolver: const ToolAgentResolver(),
        ),
        'claude_code' => ClaudeCodeAcpNode(
          processLauncher: launcher,
          resultContract: const FileResultContract(),
          agentPromptResolver: const ToolAgentResolver(),
        ),
        'codex' => CodexAcpNode(
          processLauncher: launcher,
          resultContract: const FileResultContract(),
          agentPromptResolver: const ToolAgentResolver(),
        ),
        _ => throw ArgumentError('Unknown harness: $harness'),
      };

  int? recordedPid() {
    final file = File(p.join(workspace.path, 'agent.pid'));
    if (!file.existsSync()) return null;
    return jsonDecode(file.readAsStringSync()) as int;
  }

  List<Map<String, Object?>> recordedSetConfigs() =>
      File(p.join(workspace.path, 'set_config.jsonl'))
          .readAsLinesSync()
          .map((l) => jsonDecode(l) as Map<String, Object?>)
          .toList();

  for (final harness in ['antigravity', 'claude_code', 'codex']) {
    test(
      'probes $harness fixture catalog without prompt and kills tree',
      () async {
        final cfg = acpFixtureConfig(harness);
        final launcher = RedirectingDuplexLauncher(
          writeScenario(side, {
            'configOptions': cfg.configOptions,
            'configOptionsAfter': cfg.configOptionsAfter,
          }),
        );
        final node = buildNode(harness, launcher);

        final response = await node.readModelCatalog(
          workingDirectory: workspace.path,
        );

        expect(response, isA<ModelCatalogAvailable>());
        final catalog = (response as ModelCatalogAvailable).catalog;
        expect(catalog.nodeType, node.typeId);
        expect(
          File(p.join(workspace.path, 'prompt.json')).existsSync(),
          isFalse,
        );
        expect(
          recordedSetConfigs().length,
          catalog.models.length,
          reason: 'Must call set_config_option once per model',
        );
        final pid = recordedPid();
        expect(pid, isNotNull);
        expect(isProcessAlive(pid!), isFalse);

        if (harness == 'antigravity') {
          expect(catalog.defaultModelId, 'gemini-4-neon');
          expect(catalog.models.map((m) => m.id).toList(), [
            'gemini-4-neon',
            'gemini-4-carbon',
            'gemini-4-hydrogen',
            'gemini-4-orchestrator',
            'claude-opus-5-5',
            'claude-sonnet-5-5',
          ]);
          expect(catalog.models.first.label, 'Gemini 4 Neon');
          expect(catalog.levelsFor('gemini-4-orchestrator'), isEmpty);
          expect(catalog.levelsFor('gemini-4-neon').map((l) => l.id).toList(), [
            'low',
            'medium',
            'high',
            'xhigh',
          ]);
        } else if (harness == 'claude_code') {
          expect(catalog.defaultModelId, 'default');
          expect(catalog.levelsFor('default').map((l) => l.id).toList(), [
            'default',
            'low',
            'medium',
            'high',
            'xhigh',
            'max',
          ]);
        } else if (harness == 'codex') {
          expect(catalog.defaultModelId, 'gpt-6.1-sol');
          expect(catalog.levelsFor('gpt-5.6-terra').map((l) => l.id).toList(), [
            'low',
            'medium',
            'high',
            'xhigh',
            'max',
            'ultra',
          ]);
        }
      },
    );
  }

  test('maps initialize auth error to notSignedIn and kills tree', () async {
    final launcher = RedirectingDuplexLauncher(
      writeScenario(side, {
        'initializeError': {
          'code': -32000,
          'message': 'Authentication required',
        },
      }),
    );
    final node = buildNode('claude_code', launcher);

    final response = await node.readModelCatalog(
      workingDirectory: workspace.path,
    );

    expect(
      response,
      isA<ModelCatalogUnavailable>().having(
        (r) => r.reason,
        'reason',
        ModelCatalogUnavailableReason.notSignedIn,
      ),
    );
    expect(isProcessAlive(recordedPid()!), isFalse);
  });

  test(
    'maps setConfigOption error to probeFailed with message and kills tree',
    () async {
      final cfg = acpFixtureConfig('codex');
      final launcher = RedirectingDuplexLauncher(
        writeScenario(side, {
          'configOptions': cfg.configOptions,
          'setConfigErrors': {
            'gpt-6.1-sol': {'code': -32602, 'message': 'boom'},
          },
        }),
      );
      final node = buildNode('codex', launcher);

      final response = await node.readModelCatalog(
        workingDirectory: workspace.path,
      );

      expect(
        response,
        isA<ModelCatalogUnavailable>()
            .having(
              (r) => r.reason,
              'reason',
              ModelCatalogUnavailableReason.probeFailed,
            )
            .having((r) => r.message, 'message', contains('boom')),
      );
      expect(isProcessAlive(recordedPid()!), isFalse);
    },
  );

  test('maps empty configOptions to empty and kills tree', () async {
    final launcher = RedirectingDuplexLauncher(
      writeScenario(side, {'configOptions': <Object?>[]}),
    );
    final node = buildNode('antigravity', launcher);

    final response = await node.readModelCatalog(
      workingDirectory: workspace.path,
    );

    expect(
      response,
      isA<ModelCatalogUnavailable>().having(
        (r) => r.reason,
        'reason',
        ModelCatalogUnavailableReason.empty,
      ),
    );
    expect(isProcessAlive(recordedPid()!), isFalse);
  });

  test('maps launcher start failure to probeFailed with message', () async {
    final node = buildNode(
      'antigravity',
      const _FailingLauncher('agy not found'),
    );

    final response = await node.readModelCatalog(
      workingDirectory: workspace.path,
    );

    expect(
      response,
      const ModelCatalogResponse.unavailable(
        nodeType: NodeTypeId.antigravity,
        reason: ModelCatalogUnavailableReason.probeFailed,
        message: 'agy not found',
      ),
    );
  });

  test('Antigravity probe is not blocked by a held AcpSessionGate', () async {
    final gate = AcpSessionGate();
    final release = await gate.acquire();
    try {
      final cfg = acpFixtureConfig('antigravity');
      final launcher = RedirectingDuplexLauncher(
        writeScenario(side, {
          'configOptions': cfg.configOptions,
          'configOptionsAfter': cfg.configOptionsAfter,
        }),
      );
      final node = AntigravityNode(
        sessionGate: gate,
        processLauncher: launcher,
        resultContract: const FileResultContract(),
        agentPromptResolver: const ToolAgentResolver(),
      );

      final response = await node
          .readModelCatalog(workingDirectory: workspace.path)
          .timeout(const Duration(seconds: 30));

      expect(response, isA<ModelCatalogAvailable>());
    } finally {
      release?.call();
    }
  });
}
