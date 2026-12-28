import 'dart:async';

import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/lifecycle/desktop_notifier.dart';
import 'package:agentic_hive_frontend/core/lifecycle/notification_sound_player.dart';
import 'package:agentic_hive_frontend/core/lifecycle/window_lifecycle_service.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/watch_chat_events.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/routes/app_routes.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Zero-size host that listens for live chat permission/question requests and
/// usage-limit turn failures, showing desktop notifications (ADR 0038).
class ChatNotificationHost extends ConsumerStatefulWidget {
  /// Creates a [ChatNotificationHost].
  const new({super.key});

  @override
  ConsumerState<ChatNotificationHost> createState() =>
      _ChatNotificationHostState();
}

class _ChatNotificationHostState extends ConsumerState<ChatNotificationHost> {
  StreamSubscription<ChatEventPayload>? _eventsSub;
  StreamSubscription<NotificationTarget?>? _activationSub;

  @override
  void initState() {
    super.initState();
    _subscribeEvents(ref.read(watchChatEventsProvider));
    _activationSub = ref.read(desktopNotifierProvider).activations.listen((
      target,
    ) {
      if (target case ChatNotificationTarget(:final chatId)) {
        unawaited(_onActivated(chatId));
      }
    });
  }

  void _subscribeEvents(WatchChatEvents useCase) {
    unawaited(_eventsSub?.cancel());
    _eventsSub = useCase().listen((event) {
      unawaited(_onChatEvent(event));
    });
  }

  bool _isChatOnScreen(String chatId) {
    final location = GoRouter.of(context)
        .routerDelegate
        .currentConfiguration
        .uri
        .toString();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final active =
        lifecycle == AppLifecycleState.resumed ||
        lifecycle == AppLifecycleState.inactive;
    return active && location == ChatRoute(id: chatId).location;
  }

  String _truncateBody(String raw) {
    final collapsed = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    final chars = collapsed.characters;
    return chars.length <= 120 ? collapsed : '${chars.take(119)}…';
  }

  Future<void> _onChatEvent(ChatEventPayload event) async {
    switch (event) {
      case ChatEventPermissionRequested(:final chatId, :final toolTitle):
        if (_isChatOnScreen(chatId)) return;
        final settingsResult = await ref.read(getSettingsProvider)();
        if (!mounted || settingsResult is! Success<AppSettings>) return;
        if (!settingsResult.value.permissionRequestedNotifications) return;

        final l10n = AppLocalizations.of(context)!;
        await ref
            .read(desktopNotifierProvider)
            .show(
              title: l10n.permissionRequestedNotificationTitle,
              body: _truncateBody(toolTitle),
              openLabel: l10n.runNotificationOpenAction,
              silent: true,
              target: ChatNotificationTarget(chatId),
            );
      case ChatEventQuestionRequested(:final chatId) ||
          ChatEventFormRequested(:final chatId):
        if (_isChatOnScreen(chatId)) return;
        final settingsResult = await ref.read(getSettingsProvider)();
        if (!mounted || settingsResult is! Success<AppSettings>) return;
        if (!settingsResult.value.humanAskedNotifications) return;

        final l10n = AppLocalizations.of(context)!;
        await ref
            .read(desktopNotifierProvider)
            .show(
              title: l10n.humanAskedNotificationTitle,
              body: _truncateBody(switch (event) {
                ChatEventQuestionRequested(:final questions) =>
                  questions.firstOrNull?.question ?? '',
                ChatEventFormRequested(:final message) => message,
                _ => '',
              }),
              openLabel: l10n.runNotificationOpenAction,
              silent: true,
              target: ChatNotificationTarget(chatId),
            );
        unawaited(
          ref
              .read(notificationSoundPlayerProvider)
              .play(NotificationSound.humanAsked),
        );
      case ChatEventTurnFinished(
        :final chatId,
        :final turn,
        usageLimitReached: true,
      ):
        final settingsResult = await ref.read(getSettingsProvider)();
        if (!mounted || settingsResult is! Success<AppSettings>) return;
        if (!settingsResult.value.usageNotifications) return;

        final detailResult = await ref.read(getChatProvider)(chatId);
        if (!mounted) return;
        final harnessName = switch (detailResult) {
          Success<ChatDetail>(:final value) => value.chat.harnessId.displayName,
          FailureResult<ChatDetail>() => 'Harness',
        };
        final l10n = AppLocalizations.of(context)!;
        await ref
            .read(desktopNotifierProvider)
            .show(
              title: l10n.chatUsageLimitNotificationTitle(harnessName),
              body: _truncateBody(turn.errorMessage ?? ''),
              openLabel: l10n.runNotificationOpenAction,
              target: const UsageLimitsNotificationTarget(),
            );
      default:
        break;
    }
  }

  Future<void> _onActivated(String chatId) async {
    await ref.read(windowLifecycleServiceProvider).showAndFocus();
    if (!mounted) return;
    ChatRoute(id: chatId).go(context);
  }

  @override
  void dispose() {
    unawaited(_eventsSub?.cancel());
    unawaited(_activationSub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<WatchChatEvents>(
      watchChatEventsProvider,
      (_, next) => _subscribeEvents(next),
    );
    return const SizedBox.shrink();
  }
}
