import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  group('UsageLimitThresholdCrossed', () {
    test('round-trips full payload and matches WsMessageType constant', () {
      expect(
        WsMessageType.usageLimitThresholdCrossed,
        'usage.threshold_crossed',
      );

      final payload = UsageLimitThresholdCrossed(
        harnessId: HarnessId.antigravity,
        windowId: 'gemini-5h',
        durationMinutes: 300,
        groupName: 'Gemini Models',
        threshold: 90,
        usedFraction: 0.95,
        resetsAt: DateTime.utc(2026, 12, 4, 15, 30),
      );

      final decoded = UsageLimitThresholdCrossed.fromJson(payload.toJson());
      expect(decoded, payload);
    });

    test('round-trips payload with null groupName and resetsAt', () {
      const payload = UsageLimitThresholdCrossed(
        harnessId: HarnessId.codex,
        windowId: 'five-hour',
        durationMinutes: 300,
        threshold: 70,
        usedFraction: 0.72,
      );

      final decoded = UsageLimitThresholdCrossed.fromJson(payload.toJson());
      expect(decoded, payload);
      expect(decoded.groupName, isNull);
      expect(decoded.resetsAt, isNull);
    });
  });
}
