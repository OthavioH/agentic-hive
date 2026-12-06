import 'dart:async';

import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/lifecycle/desktop_notifier.dart';
import 'package:agentic_hive_frontend/core/lifecycle/notification_sound_player.dart';
import 'package:agentic_hive_frontend/core/lifecycle/window_lifecycle_service.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/overview/overview_event.dart';
import 'package:agentic_hive_frontend/domain/overview/use_cases/watch_overview_events_use_case.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/routes/app_routes.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Zero-size host that listens for live top-level run completions and shows
/// silent desktop notifications with the matching notification sound.
class RunNotificationHost extends ConsumerStatefulWidget {
  /// Creates a [RunNotificationHost].
  const new({super.key});

  @override
  ConsumerState<RunNotificationHost> createState() =>
      _RunNotificationHostState();
}

class _RunNotificationHostState extends ConsumerState<RunNotificationHost> {
  StreamSubscription<OverviewEvent>? _eventsSub;
  StreamSubscription<NotificationTarget?>? _activationSub;

  @override
  void initState() {
    super.initState();
    _subscribeEvents(ref.read(watchOverviewEventsUseCaseProvider));
    _activationSub = ref.read(desktopNotifierProvider).activations.listen((
      target,
    ) {
      if (target case RunNotificationTarget(:final runId)) {
        unawaited(_onActivated(runId));
      }
    });
  }

  void _subscribeEvents(WatchOverviewEventsUseCase useCase) {
    unawaited(_eventsSub?.cancel());
    _eventsSub = useCase().listen((event) {
      if (event case OverviewRunEventReceived(event: final runEvent)) {
        unawaited(_onRunEvent(runEvent));
      }
    });
  }

  Future<void> _onRunEvent(RunEvent event) async {
    final kind = switch (event.type) {
      RunEventType.runSucceeded => (
        sound: NotificationSound.runSucceeded,
        isEnabled: (AppSettings s) => s.runSucceededNotifications,
        title: (AppLocalizations l10n) => l10n.runSucceededNotificationTitle,
      ),
      RunEventType.runFailed => (
        sound: NotificationSound.runFailed,
        isEnabled: (AppSettings s) => s.runFailedNotifications,
        title: (AppLocalizations l10n) => l10n.runFailedNotificationTitle,
      ),
      _ => null,
    };
    if (kind == null) return;

    final settingsResult = await ref.read(getSettingsProvider)();
    if (!mounted) return;
    if (settingsResult is! Success<AppSettings> ||
        !kind.isEnabled(settingsResult.value)) {
      return;
    }

    final runResult = await ref.read(getRunProvider)(event.runId);
    if (!mounted) return;
    if (runResult case Success(value: final run) when run.parentRunId == null) {
      final l10n = AppLocalizations.of(context)!;
      final notifier = ref.read(desktopNotifierProvider);
      final soundPlayer = ref.read(notificationSoundPlayerProvider);
      await notifier.show(
        title: kind.title(l10n),
        body: run.workflowName,
        openLabel: l10n.runNotificationOpenAction,
        silent: true,
        target: RunNotificationTarget(run.id),
      );
      unawaited(soundPlayer.play(kind.sound));
    }
  }

  Future<void> _onActivated(String runId) async {
    await ref.read(windowLifecycleServiceProvider).showAndFocus();
    if (!mounted) return;
    RunDetailRoute(id: runId).go(context);
  }

  @override
  void dispose() {
    unawaited(_eventsSub?.cancel());
    unawaited(_activationSub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<WatchOverviewEventsUseCase>(
      watchOverviewEventsUseCaseProvider,
      (_, next) => _subscribeEvents(next),
    );
    return const SizedBox.shrink();
  }
}
