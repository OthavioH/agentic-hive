import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 27, 12);

  test('ChatContextUsage round-trips full and partial snapshots', () {
    final full = ChatContextUsage(
      usedTokens: 41928,
      limitTokens: 1000000,
      inputTokens: 4,
      outputTokens: 192,
      cachedReadTokens: 56957,
      cachedWriteTokens: 24519,
      thoughtTokens: 116,
      totalTokens: 81672,
      model: 'claude-haiku-5-5',
      updatedAt: now,
    );
    expect(ChatContextUsage.fromJson(full.toJson()), full);
    expect(full.usedFraction, closeTo(0.041928, 1e-9));
    expect(full.hasMetrics, isTrue);

    final partial = ChatContextUsage.fromJson(const <String, Object?>{
      'usedTokens': 512,
    });
    expect(partial.usedTokens, 512);
    expect(partial.limitTokens, isNull);
    expect(partial.usedFraction, isNull);
    expect(partial.hasMetrics, isTrue);

    const zeroLimit = ChatContextUsage(usedTokens: 100, limitTokens: 0);
    expect(zeroLimit.usedFraction, isNull);

    const modelOnly = ChatContextUsage(model: 'claude-haiku-5-5');
    expect(modelOnly.hasMetrics, isFalse);
  });

  test('stored Chat JSON without contextUsage decodes cleanly', () {
    final chat = Chat.fromJson(<String, Object?>{
      'id': 'c-1',
      'title': 'Legacy',
      'targetKind': 'scratch',
      'targetPath': '/tmp/c-1',
      'harnessId': 'claude_code',
      'fullPermissions': false,
      'createdAt': now.toIso8601String(),
      'updatedAt': now.toIso8601String(),
      'lastUsedAt': now.toIso8601String(),
    });
    expect(chat.contextUsage, isNull);
  });

  test(
    'ChatEventPayload.contextUsageUpdated round-trips with value and null',
    () {
      final withUsage = ChatEventPayload.contextUsageUpdated(
        chatId: 'c-1',
        contextUsage: ChatContextUsage(
          usedTokens: 1200,
          limitTokens: 200000,
          updatedAt: now,
        ),
      );
      expect(ChatEventPayload.fromJson(withUsage.toJson()), withUsage);

      const cleared = ChatEventPayload.contextUsageUpdated(chatId: 'c-1');
      expect(ChatEventPayload.fromJson(cleared.toJson()), cleared);
    },
  );
}
