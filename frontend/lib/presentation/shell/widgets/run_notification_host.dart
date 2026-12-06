import 'dart:async';
import 'dart:convert';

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

/// Zero-size host that listens for live top-level run completions and live
/// pauses from any run, showing silent desktop notifications with any matching
/// notification sound.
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
      switch (event) {
        case OverviewRunEventReceived(event: final runEvent):
          unawaited(_onRunEvent(runEvent));
        case OverviewPauseCreatedEvent(:final pause):
          unawaited(_onPauseCreated(pause));
        case OverviewPauseResolvedEvent() || OverviewSyncRequestedEvent():
          break;
      }
    });
  }

  Future<void> _onPauseCreated(Pause pause) async {
    final settingsResult = await ref.read(getSettingsProvider)();
    if (!mounted || settingsResult is! Success<AppSettings>) return;

    final s = settingsResult.value;
    final l10n = AppLocalizations.of(context)!;
    final entry = switch (pause.kind) {
      PauseKind.askHuman => (
        enabled: s.humanAskedNotifications,
        title: l10n.humanAskedNotificationTitle,
        detail: pause.questions.firstOrNull?.question,
        sound: NotificationSound.humanAsked,
      ),
      PauseKind.humanApproval => (
        enabled: s.humanAskedNotifications,
        title: l10n.humanAskedNotificationTitle,
        detail:
            <String?>[
              pause.title,
              pause.instructions,
              _stringify(pause.proposal),
            ].firstWhere(
              (v) => v != null && v.trim().isNotEmpty,
              orElse: () => null,
            ),
        sound: null,
      ),
      PauseKind.permissionRequest => (
        enabled: s.permissionRequestedNotifications,
        title: l10n.permissionRequestedNotificationTitle,
        detail: pause.permissionRequest?.toolTitle,
        sound: null,
      ),
    };
    if (!entry.enabled) return;

    final notifier = ref.read(desktopNotifierProvider);
    final soundPlayer = ref.read(notificationSoundPlayerProvider);
    await notifier.show(
      title: entry.title,
      body: _pauseBody(l10n, pause.workflowName, entry.detail),
      openLabel: l10n.runNotificationOpenAction,
      silent: true,
      target: RunNotificationTarget(pause.runId),
    );
    if (entry.sound case final sound?) {
      unawaited(soundPlayer.play(sound));
    }
  }

  String? _stringify(Object? proposal) => proposal == null
      ? null
      : (proposal is String ? proposal : jsonEncode(proposal));

  String _pauseBody(
    AppLocalizations l10n,
    String workflowName,
    String? detail,
  ) {
    final d = (detail ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    final body = d.isEmpty
        ? workflowName
        : l10n.pauseNotificationBody(workflowName, d);
    final chars = body.characters;
    return chars.length <= 120 ? body : '${chars.take(119)}…';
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
