import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  group('WsMessageType.usageUpdated', () {
    test(
      'matches usage.updated and round-trips HarnessUsageReport payload',
      () {
        expect(WsMessageType.usageUpdated, 'usage.updated');

        final report = HarnessUsageReport(
          anyRefreshing: true,
          harnesses: [
            HarnessUsage(
              harnessId: HarnessId.codex,
              checkedAt: DateTime.utc(2026, 12, 8, 12),
              groups: const [],
              isRefreshing: true,
            ),
          ],
        );

        final decoded = HarnessUsageReport.fromJson(report.toJson());
        expect(decoded, report);
      },
    );
  });
}
