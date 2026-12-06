import 'dart:async';

import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/lifecycle/desktop_notifier.dart';
import 'package:agentic_hive_frontend/core/lifecycle/window_lifecycle_service.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/harnesses/watch_usage_limit_threshold_crossings_use_case.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/overview/controllers/overview_controller.dart';
import 'package:agentic_hive_frontend/presentation/overview/utils/usage_limits_l10n.dart';
import 'package:agentic_hive_frontend/routes/app_routes.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Zero-size host that listens for usage limit threshold crossings and shows
/// desktop notifications when enabled in Settings.
class UsageNotificationHost extends ConsumerStatefulWidget {
  /// Creates a [UsageNotificationHost].
  const new({super.key});

  @override
  ConsumerState<UsageNotificationHost> createState() =>
      _UsageNotificationHostState();
}

class _UsageNotificationHostState extends ConsumerState<UsageNotificationHost> {
  StreamSubscription<UsageLimitThresholdCrossed>? _crossingSub;
  StreamSubscription<NotificationTarget?>? _activationSub;

  @override
  void initState() {
    super.initState();
    _subscribeCrossings(
      ref.read(watchUsageLimitThresholdCrossingsUseCaseProvider),
    );
    _activationSub = ref.read(desktopNotifierProvider).activations.listen((
      target,
    ) {
      if (target is UsageLimitsNotificationTarget) {
        unawaited(_onActivated());
      }
    });
  }

  void _subscribeCrossings(WatchUsageLimitThresholdCrossingsUseCase useCase) {
    unawaited(_crossingSub?.cancel());
    _crossingSub = useCase().listen((event) => unawaited(_onCrossed(event)));
  }

  Future<void> _onCrossed(UsageLimitThresholdCrossed event) async {
    final result = await ref.read(getSettingsProvider)();
    if (!mounted) return;
    if (result case Success(:final value) when value.usageNotifications) {
      final l10n = AppLocalizations.of(context)!;
      final now = ref.read(overviewClockConfigProvider).now();
      final harness = event.harnessId.displayName;
      final percent = UsageLimitsL10n.percentUsed(event.usedFraction);
      final window = UsageLimitsL10n.windowLabel(l10n, event.durationMinutes);
      final resetsAt = event.resetsAt;
      final body = resetsAt == null
          ? l10n.usageNotificationBodyNoReset(window)
          : l10n.usageNotificationBody(
              window,
              UsageLimitsL10n.resetRelative(l10n, resetsAt, now),
            );
      await ref
          .read(desktopNotifierProvider)
          .show(
            title: l10n.usageNotificationTitle(harness, percent),
            body: body,
            openLabel: l10n.usageNotificationOpenAction,
            target: const UsageLimitsNotificationTarget(),
          );
    }
  }

  Future<void> _onActivated() async {
    await ref.read(windowLifecycleServiceProvider).showAndFocus();
    if (!mounted) return;
    const OverviewRoute().go(context);
  }

  @override
  void dispose() {
    unawaited(_crossingSub?.cancel());
    unawaited(_activationSub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<WatchUsageLimitThresholdCrossingsUseCase>(
      watchUsageLimitThresholdCrossingsUseCaseProvider,
      (_, next) => _subscribeCrossings(next),
    );
    return const SizedBox.shrink();
  }
}
