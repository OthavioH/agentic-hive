import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_context_usage_merge.dart';
import 'package:agentic_hive_backend/src/domain/nodes/antigravity_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/claude_code_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/codex_node.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';

void main() {
  final t1 = DateTime.utc(2026, 12, 27, 12);
  final t2 = DateTime.utc(2026, 12, 27, 12, 1);

  AcpUsageUpdate usageUpdate(Map<String, Object?> raw) =>
      AcpSessionUpdate.fromParams(<String, Object?>{
        'sessionId': 's-1',
        'update': <String, Object?>{'sessionUpdate': 'usage_update', ...raw},
      }) as AcpUsageUpdate;

  group('modelFromUsageUpdate', () {
    final launcher = RedirectingDuplexLauncher('');
    final claude = ClaudeCodeAcpNode(
      processLauncher: launcher,
      resultContract: const FileResultContract(),
      agentPromptResolver: const ToolAgentResolver(),
    );
    final codex = CodexAcpNode(
      processLauncher: launcher,
      resultContract: const FileResultContract(),
      agentPromptResolver: const ToolAgentResolver(),
    );
    final agy = AntigravityNode(
      processLauncher: launcher,
      resultContract: const FileResultContract(),
      agentPromptResolver: const ToolAgentResolver(),
    );

    test(
      'Claude reads _meta._claude/model; Codex and Antigravity return null',
      () {
        final update = usageUpdate(<String, Object?>{
          'used': 39557,
          'size': 1000000,
          '_meta': <String, Object?>{'_claude/model': 'claude-haiku-5-5'},
        });
        expect(claude.modelFromUsageUpdate(update), 'claude-haiku-5-5');
        expect(codex.modelFromUsageUpdate(update), isNull);
        expect(agy.modelFromUsageUpdate(update), isNull);

        final blank = usageUpdate(<String, Object?>{
          'used': 100,
          '_meta': <String, Object?>{'_claude/model': '   '},
        });
        expect(claude.modelFromUsageUpdate(blank), isNull);
      },
    );
  });

  group('modelFromConfigOptions', () {
    test('returns currentValue for category model only', () {
      final options = AcpConfigOption.listFromJson(<Object?>[
        <String, Object?>{
          'id': 'effort',
          'name': 'Effort',
          'category': 'thought_level',
          'currentValue': 'high',
          'options': <Object?>[],
        },
        <String, Object?>{
          'id': 'model',
          'name': 'Model',
          'category': 'model',
          'currentValue': 'gpt-6-luna',
          'options': <Object?>[],
        },
      ]);
      expect(modelFromConfigOptions(options), 'gpt-6-luna');
      expect(modelFromConfigOptions(const <AcpConfigOption>[]), isNull);
    });
  });

  group('mergeContextUsageUpdate', () {
    test('records used, limit, and model with precedence', () {
      final merged = mergeContextUsageUpdate(
        previous: null,
        update: usageUpdate(<String, Object?>{'used': 19781, 'size': 1048576}),
        now: t1,
        updateModel: 'claude-haiku-5-5',
        configModel: 'haiku',
        selectedModel: 'default',
      );
      expect(merged, isNotNull);
      expect(merged!.usedTokens, 19781);
      expect(merged.limitTokens, 1048576);
      expect(merged.model, 'claude-haiku-5-5');
      expect(merged.updatedAt, t1);
    });

    test(
      'falls back to configModel then selectedModel then previous model',
      () {
        final fromConfig = mergeContextUsageUpdate(
          previous: null,
          update: usageUpdate(<String, Object?>{'used': 100, 'size': 1000}),
          now: t1,
          configModel: 'gpt-6-luna',
          selectedModel: 'fallback',
        );
        expect(fromConfig!.model, 'gpt-6-luna');

        final fromSelected = mergeContextUsageUpdate(
          previous: null,
          update: usageUpdate(<String, Object?>{'used': 100, 'size': 1000}),
          now: t1,
          selectedModel: 'selected-model',
        );
        expect(fromSelected!.model, 'selected-model');

        final fromPrev = mergeContextUsageUpdate(
          previous: fromSelected,
          update: usageUpdate(<String, Object?>{'used': 200, 'size': 1000}),
          now: t2,
        );
        expect(fromPrev!.model, 'selected-model');
      },
    );

    test('omits negative used and non-positive or missing size, preserving '
        'prior turn token counts', () {
      final prior = ChatContextUsage(
        usedTokens: 500,
        limitTokens: 1000,
        inputTokens: 10,
        outputTokens: 20,
        updatedAt: t1,
      );
      final partial = mergeContextUsageUpdate(
        previous: prior,
        update: usageUpdate(<String, Object?>{'used': 600, 'size': 0}),
        now: t2,
      );
      expect(partial!.usedTokens, 600);
      expect(partial.limitTokens, isNull);
      expect(partial.inputTokens, 10);
      expect(partial.outputTokens, 20);

      expect(
        mergeContextUsageUpdate(
          previous: null,
          update: usageUpdate(<String, Object?>{'used': -1, 'size': 0}),
          now: t1,
        ),
        isNull,
      );
    });
  });

  group('mergePromptTokenUsage', () {
    test('keeps window occupancy separate from turn token totals', () {
      final prior = ChatContextUsage(
        usedTokens: 41928,
        limitTokens: 1000000,
        thoughtTokens: 99,
        model: 'claude-haiku-5-5',
        updatedAt: t1,
      );
      final merged = mergePromptTokenUsage(
        previous: prior,
        usage: const AcpTokenUsage(
          inputTokens: 4,
          outputTokens: 192,
          cachedReadTokens: 56957,
          cachedWriteTokens: 24519,
          totalTokens: 81672,
        ),
        now: t2,
        configModel: 'haiku',
      );
      expect(merged!.usedTokens, 41928);
      expect(merged.limitTokens, 1000000);
      expect(merged.inputTokens, 4);
      expect(merged.outputTokens, 192);
      expect(merged.cachedReadTokens, 56957);
      expect(merged.cachedWriteTokens, 24519);
      expect(merged.thoughtTokens, isNull);
      expect(merged.totalTokens, 81672);
      expect(merged.model, 'claude-haiku-5-5');
    });

    test('keeps explicitly reported zeros and returns null when empty', () {
      final zeros = mergePromptTokenUsage(
        previous: null,
        usage: const AcpTokenUsage(
          inputTokens: 0,
          outputTokens: 0,
          cachedReadTokens: 0,
          cachedWriteTokens: 0,
          totalTokens: 0,
        ),
        now: t1,
      );
      expect(zeros!.inputTokens, 0);
      expect(zeros.totalTokens, 0);
      expect(zeros.thoughtTokens, isNull);

      expect(
        mergePromptTokenUsage(previous: null, usage: null, now: t1),
        isNull,
      );
      expect(
        mergePromptTokenUsage(
          previous: null,
          usage: const AcpTokenUsage(inputTokens: -5),
          now: t1,
        ),
        isNull,
      );
    });
  });
}
