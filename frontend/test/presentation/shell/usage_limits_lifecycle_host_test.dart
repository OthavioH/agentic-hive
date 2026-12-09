import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/harnesses/usage_limits_repository_impl.dart';
import 'package:agentic_hive_frontend/presentation/overview/controllers/overview_controller.dart';
import 'package:agentic_hive_frontend/presentation/overview/controllers/usage_limits_controller.dart';
import 'package:agentic_hive_frontend/presentation/shell/widgets/usage_limits_lifecycle_host.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../overview/fake_usage_limits_repository.dart';

void main() {
  testWidgets(
    'window resume triggers silent refresh when cached usage is > 5m old',
    (tester) async {
      final checkedAt = DateTime.utc(2026, 12, 4, 12);
      final now = DateTime.utc(2026, 12, 4, 12, 6);
      final report = HarnessUsageReport(
        harnesses: <HarnessUsage>[
          HarnessUsage(
            harnessId: HarnessId.codex,
            checkedAt: checkedAt,
            groups: const <UsageLimitGroup>[],
          ),
        ],
      );
      final repo = FakeUsageLimitsRepository(
        nextResult: Success<HarnessUsageReport>(report),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            usageLimitsRepositoryProvider.overrideWithValue(repo),
            overviewClockConfigProvider.overrideWithValue(
              OverviewClockConfig(now: () => now),
            ),
          ],
          child: const Directionality(
            textDirection: TextDirection.ltr,
            child: UsageLimitsLifecycleHost(),
          ),
        ),
      );
      // Ensure UsageLimitsController has completed its initial load.
      final element = tester.element(find.byType(UsageLimitsLifecycleHost));
      ProviderScope.containerOf(element).read(usageLimitsControllerProvider);
      await tester.pump();
      await tester.pump();

      expect(repo.refreshCalls, <bool>[false]);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();

      expect(repo.refreshCalls, <bool>[false, false]);
    },
  );
}
