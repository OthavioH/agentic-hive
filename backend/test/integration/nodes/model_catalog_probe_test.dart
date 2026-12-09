@Timeout(Duration(seconds: 60))
library;

import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_repository.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_trace.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_harness_node.dart';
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

  String firstNonDefaultModelId(List<Object?> configOptions) {
    final modelOption = configOptions.cast<Map<String, Object?>>().firstWhere(
      (o) => o['category'] == 'model',
    );
    final current = modelOption['currentValue'];
    final options = (modelOption['options']! as List<Object?>)
        .cast<Map<String, Object?>>();
    return options.firstWhere((v) => v['value'] != current)['value']! as String;
  }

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
          File(p.join(workspace.path, 'set_config.jsonl')).existsSync(),
          isFalse,
          reason: 'readModelCatalog must not call session/set_config_option',
        );
        final pid = recordedPid();
        expect(pid, isNotNull);
        expect(isProcessAlive(pid!), isFalse);

        for (final model in catalog.models) {
          final isDefault =
              catalog.defaultModelId != null &&
              model.id == catalog.defaultModelId;
          expect(model.levelsKnown, isDefault);
          if (!isDefault) {
            expect(model.levels, isEmpty);
          }
        }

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
          expect(catalog.levelsFor('gemini-4-neon').map((l) => l.id).toList(), [
            'low',
            'medium',
            'high',
            'xhigh',
          ]);
          expect(catalog.levelsFor('claude-opus-5-5'), isEmpty);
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
          expect(catalog.levelsFor('gpt-6.1-sol'), isEmpty);
          expect(catalog.levelsFor('gpt-5.6-terra'), isEmpty);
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
      isA<ModelCatalogUnavailable>()
          .having(
            (r) => r.reason,
            'reason',
            ModelCatalogUnavailableReason.notSignedIn,
          )
          .having(
            (r) => r.message,
            'message',
            'Claude Code is not signed in. Sign in to Claude Code in a '
                'terminal, then refresh.',
          ),
    );
    expect(isProcessAlive(recordedPid()!), isFalse);
  });

  test('readModelEfforts probes a single non-default model with 1 '
      'set_config_option call and records effortMs', () async {
    for (final (harness, targetModel, expectedIds) in [
      (
        'codex',
        'gpt-5.6-terra',
        ['low', 'medium', 'high', 'xhigh', 'max', 'ultra'],
      ),
      ('antigravity', 'claude-opus-5-5', ['low', 'medium', 'high']),
    ]) {
      final cfg = acpFixtureConfig(harness);
      final launcher = RedirectingDuplexLauncher(
        writeScenario(side, {
          'configOptions': cfg.configOptions,
          'configOptionsAfter': cfg.configOptionsAfter,
        }),
      );
      final node = buildNode(harness, launcher);
      final trace = ModelCatalogTrace();

      final response = await node.readModelEfforts(
        modelId: targetModel,
        workingDirectory: workspace.path,
        trace: trace,
      );

      expect(response, isA<ModelEffortsAvailable>());
      final available = response as ModelEffortsAvailable;
      expect(available.nodeType, node.typeId);
      expect(available.modelId, targetModel);
      expect(available.levels.map((l) => l.id).toList(), expectedIds);
      expect(recordedSetConfigs().single['value'], targetModel);
      expect(trace.source, ModelCatalogSource.acp);
      expect(
        trace.phasesMs.keys,
        containsAll(['spawnMs', 'initializeMs', 'sessionNewMs', 'effortMs']),
      );
      expect(isProcessAlive(recordedPid()!), isFalse);
      File(p.join(workspace.path, 'set_config.jsonl')).deleteSync();
    }
  });

  test('readModelEfforts returns available with empty levels when model has no '
      'effort support', () async {
    final cfg = acpFixtureConfig('antigravity');
    final launcher = RedirectingDuplexLauncher(
      writeScenario(side, {
        'configOptions': cfg.configOptions,
        'configOptionsAfter': cfg.configOptionsAfter,
      }),
    );
    final node = buildNode('antigravity', launcher);

    final response = await node.readModelEfforts(
      modelId: 'gemini-4-orchestrator',
      workingDirectory: workspace.path,
    );

    expect(
      response,
      const ModelEffortsResponse.available(
        nodeType: NodeTypeId.antigravity,
        modelId: 'gemini-4-orchestrator',
      ),
    );
    expect(isProcessAlive(recordedPid()!), isFalse);
  });

  test(
    'readModelEfforts maps set_config_option auth error to notSignedIn',
    () async {
      final cfg = acpFixtureConfig('claude_code');
      final failingId = firstNonDefaultModelId(cfg.configOptions);
      final launcher = RedirectingDuplexLauncher(
        writeScenario(side, {
          'configOptions': cfg.configOptions,
          'configOptionsAfter': cfg.configOptionsAfter,
          'setConfigErrors': {
            failingId: {'code': -32000, 'message': 'Authentication required'},
          },
        }),
      );
      final node = buildNode('claude_code', launcher);

      final response = await node.readModelEfforts(
        modelId: failingId,
        workingDirectory: workspace.path,
      );

      expect(
        response,
        ModelEffortsResponse.unavailable(
          nodeType: NodeTypeId.claudeCode,
          modelId: failingId,
          reason: ModelCatalogUnavailableReason.notSignedIn,
          message:
              'Claude Code is not signed in. Sign in to Claude Code in a '
              'terminal, then refresh.',
        ),
      );
      expect(isProcessAlive(recordedPid()!), isFalse);
    },
  );

  for (final harness in ['claude_code', 'codex', 'antigravity']) {
    test(
      'readModelEfforts maps $harness set_config_option non-auth RPC error to '
      'probeFailed and kills tree',
      () async {
        final cfg = acpFixtureConfig(harness);
        final failingId = firstNonDefaultModelId(cfg.configOptions);
        final error = harness == 'claude_code'
            ? {
                'code': -32603,
                'message': 'Internal error',
                'data': {
                  'details':
                      'API error: 429 Usage credits are required for this '
                      'model · model not changed',
                },
              }
            : {'code': -32602, 'message': 'boom'};
        final launcher = RedirectingDuplexLauncher(
          writeScenario(side, {
            'configOptions': cfg.configOptions,
            'configOptionsAfter': cfg.configOptionsAfter,
            'setConfigErrors': {failingId: error},
          }),
        );
        final node = buildNode(harness, launcher);

        final response = await node.readModelEfforts(
          modelId: failingId,
          workingDirectory: workspace.path,
        );

        expect(
          response,
          isA<ModelEffortsUnavailable>().having(
            (r) => r.reason,
            'reason',
            ModelCatalogUnavailableReason.probeFailed,
          ),
        );
        expect(isProcessAlive(recordedPid()!), isFalse);
      },
    );
  }

  test('times out with a plain message and kills tree', () async {
    final launcher = RedirectingDuplexLauncher(
      writeScenario(side, {'hangOnSessionNew': true}),
    );
    final node = buildNode('claude_code', launcher);

    final response = await node.readModelCatalog(
      workingDirectory: workspace.path,
      timeout: const Duration(seconds: 2),
    );

    expect(
      response,
      isA<ModelCatalogUnavailable>()
          .having(
            (r) => r.reason,
            'reason',
            ModelCatalogUnavailableReason.probeFailed,
          )
          .having(
            (r) => r.message,
            'message',
            'Claude Code did not answer within 2 seconds. Refresh to try '
                'again.',
          ),
    );
    expect(isProcessAlive(recordedPid()!), isFalse);
  });

  test('agent exits during the probe returns plain message', () async {
    final launcher = RedirectingDuplexLauncher(
      writeScenario(side, {'exitOnSessionNew': true}),
    );
    final node = buildNode('claude_code', launcher);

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
          .having(
            (r) => r.message,
            'message',
            'Claude Code closed before it listed its models. Check that '
                'Claude Code opens in a terminal, then refresh.',
          ),
    );
    expect(isProcessAlive(recordedPid()!), isFalse);
  });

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
      isA<ModelCatalogUnavailable>()
          .having(
            (r) => r.reason,
            'reason',
            ModelCatalogUnavailableReason.empty,
          )
          .having(
            (r) => r.message,
            'message',
            'Antigravity did not report any models. Type the model and '
                'effort yourself.',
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
        message:
            'Agentic Hive could not start Antigravity. Check that Antigravity '
            'opens in a terminal, then refresh.',
      ),
    );
  });

  test(
    'records acp source and per-phase timings in ModelCatalogTrace',
    () async {
      final cfg = acpFixtureConfig('codex');
      final launcher = RedirectingDuplexLauncher(
        writeScenario(side, {
          'configOptions': cfg.configOptions,
          'configOptionsAfter': cfg.configOptionsAfter,
        }),
      );

      final node = buildNode('codex', launcher);
      final trace = ModelCatalogTrace();
      final response = await node.readModelCatalog(
        workingDirectory: workspace.path,
        trace: trace,
      );

      expect(response, isA<ModelCatalogAvailable>());
      expect(trace.source, ModelCatalogSource.acp);
      expect(
        trace.phasesMs.keys,
        containsAll(['spawnMs', 'initializeMs', 'sessionNewMs']),
      );
      expect(trace.phasesMs.containsKey('effortMs'), isFalse);
      for (final key in ['spawnMs', 'initializeMs', 'sessionNewMs']) {
        expect(trace.phasesMs[key], greaterThanOrEqualTo(0));
      }
      expect(isProcessAlive(recordedPid()!), isFalse);
    },
  );
}
