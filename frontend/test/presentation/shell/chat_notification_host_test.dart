import 'dart:async';

import 'package:agentic_hive_frontend/core/lifecycle/desktop_notifier.dart';
import 'package:agentic_hive_frontend/core/lifecycle/notification_sound_player.dart';
import 'package:agentic_hive_frontend/core/lifecycle/window_lifecycle_service.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/chats/chat_providers.dart';
import 'package:agentic_hive_frontend/data/settings/settings_repository_impl.dart';
import 'package:agentic_hive_frontend/domain/settings/settings_repository.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/shell/widgets/chat_notification_host.dart';
import 'package:agentic_hive_frontend/routes/app_routes.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_chat_repository.dart';

final class _FakeDesktopNotifier implements DesktopNotifier {
  final List<
    ({
      String title,
      String body,
      String openLabel,
      bool silent,
      NotificationTarget? target,
    })
  >
  shown =
      <
        ({
          String title,
          String body,
          String openLabel,
          bool silent,
          NotificationTarget? target,
        })
      >[];
  final StreamController<NotificationTarget?> activationsController =
      StreamController<NotificationTarget?>.broadcast();

  @override
  Stream<NotificationTarget?> get activations => activationsController.stream;

  @override
  Future<void> show({
    required String title,
    required String body,
    required String openLabel,
    bool silent = false,
    NotificationTarget? target,
  }) async {
    shown.add((
      title: title,
      body: body,
      openLabel: openLabel,
      silent: silent,
      target: target,
    ));
  }

  @override
  Future<void> dispose() => activationsController.close();
}

final class _FakeNotificationSoundPlayer implements NotificationSoundPlayer {
  final List<NotificationSound> played = <NotificationSound>[];

  @override
  Future<void> play(NotificationSound sound) async {
    played.add(sound);
  }

  @override
  Future<void> dispose() async {}
}

final class _FakeWindowLifecycleService implements WindowLifecycleService {
  int showAndFocusCalls = 0;

  @override
  bool get hasCustomTitleBar => false;

  @override
  bool get showSystemMenuOnRelease => false;

  @override
  ValueListenable<bool> get isMaximized => ValueNotifier<bool>(false);

  @override
  void configureTitleBar() {}

  @override
  Future<void> initialize({
    required VoidCallback onCloseRequested,
    VoidCallback? onQuitRequested,
  }) async {}

  @override
  Future<Result<void>> setTitle(String title) async => const Success(null);

  @override
  Future<void> minimize() async {}

  @override
  Future<void> toggleMaximize() async {}

  @override
  Future<void> startDragging() async {}

  @override
  Future<void> showSystemMenu(Offset globalPosition) async {}

  @override
  Future<void> hideToTray() async {}

  @override
  Future<void> showAndFocus() async {
    showAndFocusCalls++;
  }

  @override
  Future<void> exitApplication() async {}

  @override
  Future<void> dispose() async {}
}

final class _FakeSettingsRepository implements SettingsRepository {
  Result<AppSettings> getResult = const Success(
    AppSettings(
      effectiveAgentsDir: '/default/agents',
      defaultAgentsDir: '/default/agents',
    ),
  );

  @override
  Future<Result<AppSettings>> getSettings() async => getResult;

  @override
  Future<Result<AppSettings>> updateSettings(UpdateSettingsRequest request) =>
      throw UnimplementedError();

  @override
  Future<Result<ExecutionSettings>> getExecutionSettings() =>
      throw UnimplementedError();

  @override
  Future<Result<ExecutionSettings>> updateExecutionSettings(
    ExecutionSettings settings,
  ) => throw UnimplementedError();

  @override
  Stream<AppSettings> watchSettingsUpdates() =>
      const Stream<AppSettings>.empty();
}

void main() {
  final now = DateTime.utc(2026, 12, 7, 10);

  Future<GoRouter> mountHost(
    WidgetTester tester, {
    required FakeChatRepository chatRepo,
    required _FakeDesktopNotifier notifier,
    required _FakeNotificationSoundPlayer soundPlayer,
    required _FakeWindowLifecycleService lifecycle,
    required _FakeSettingsRepository settingsRepo,
    String initialLocation = '/',
  }) async {
    final router = GoRouter(
      initialLocation: initialLocation,
      routes: [
        ShellRoute(
          builder: (_, _, child) => Column(
            children: [
              const ChatNotificationHost(),
              Expanded(child: child),
            ],
          ),
          routes: [
            GoRoute(path: '/', builder: (_, _) => const SizedBox.shrink()),
            GoRoute(
              path: '/chats/:id',
              builder: (_, state) => Text('Chat ${state.pathParameters['id']}'),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          chatRepositoryProvider.overrideWithValue(chatRepo),
          desktopNotifierProvider.overrideWithValue(notifier),
          notificationSoundPlayerProvider.overrideWithValue(soundPlayer),
          windowLifecycleServiceProvider.overrideWithValue(lifecycle),
          settingsRepositoryProvider.overrideWithValue(settingsRepo),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          theme: HiveTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  group('ChatNotificationHost', () {
    late FakeChatRepository chatRepo;
    late _FakeDesktopNotifier notifier;
    late _FakeNotificationSoundPlayer soundPlayer;
    late _FakeWindowLifecycleService lifecycle;
    late _FakeSettingsRepository settingsRepo;

    setUp(() {
      final chat = Chat(
        id: 'c-1',
        title: 'My Chat',
        targetKind: ChatTargetKind.scratch,
        targetPath: '/tmp/c-1',
        harnessId: HarnessId.claudeCode,
        fullPermissions: false,
        createdAt: now,
        updatedAt: now,
        lastUsedAt: now,
      );
      chatRepo = FakeChatRepository(
        initialChats: [chat],
        initialDetails: {
          'c-1': ChatDetail(
            chat: chat,
            turns: const [],
            blocks: const [],
            attachments: const [],
          ),
        },
      );
      notifier = _FakeDesktopNotifier();
      soundPlayer = _FakeNotificationSoundPlayer();
      lifecycle = _FakeWindowLifecycleService();
      settingsRepo = _FakeSettingsRepository();
    });

    tearDown(() async {
      await chatRepo.dispose();
      await notifier.dispose();
      await soundPlayer.dispose();
    });

    testWidgets(
      'off-screen permissionRequested shows silent notification with no sound',
      (tester) async {
        await mountHost(
          tester,
          chatRepo: chatRepo,
          notifier: notifier,
          soundPlayer: soundPlayer,
          lifecycle: lifecycle,
          settingsRepo: settingsRepo,
        );

        chatRepo.eventsController.add(
          const ChatEventPayload.permissionRequested(
            chatId: 'c-1',
            turnId: 't-1',
            requestId: 'req-1',
            toolTitle: 'Edit   main.dart',
            options: [
              ChatPermissionOption(
                optionId: 'opt-1',
                name: 'Allow',
                kind: 'allow_once',
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(notifier.shown, hasLength(1));
        expect(notifier.shown.single.silent, isTrue);
        expect(notifier.shown.single.body, 'Edit main.dart');
        expect(
          notifier.shown.single.target,
          const ChatNotificationTarget('c-1'),
        );
        expect(soundPlayer.played, isEmpty);
      },
    );

    testWidgets(
      'off-screen questionRequested shows silent notification and plays '
      'humanAsked sound',
      (tester) async {
        await mountHost(
          tester,
          chatRepo: chatRepo,
          notifier: notifier,
          soundPlayer: soundPlayer,
          lifecycle: lifecycle,
          settingsRepo: settingsRepo,
        );

        chatRepo.eventsController.add(
          const ChatEventPayload.questionRequested(
            chatId: 'c-1',
            turnId: 't-1',
            questionId: 'q-1',
            questions: [Question(question: 'Deploy now?')],
          ),
        );
        await tester.pumpAndSettle();

        expect(notifier.shown, hasLength(1));
        expect(notifier.shown.single.silent, isTrue);
        expect(notifier.shown.single.body, 'Deploy now?');
        expect(
          notifier.shown.single.target,
          const ChatNotificationTarget('c-1'),
        );
        expect(soundPlayer.played, [NotificationSound.humanAsked]);
      },
    );

    testWidgets('on-screen resumed suppresses notification; hidden shows it', (
      tester,
    ) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await mountHost(
        tester,
        chatRepo: chatRepo,
        notifier: notifier,
        soundPlayer: soundPlayer,
        lifecycle: lifecycle,
        settingsRepo: settingsRepo,
        initialLocation: const ChatRoute(id: 'c-1').location,
      );

      chatRepo.eventsController.add(
        const ChatEventPayload.permissionRequested(
          chatId: 'c-1',
          turnId: 't-1',
          requestId: 'req-1',
          toolTitle: 'Suppressed',
          options: [],
        ),
      );
      await tester.pumpAndSettle();
      expect(notifier.shown, isEmpty);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      chatRepo.eventsController.add(
        const ChatEventPayload.permissionRequested(
          chatId: 'c-1',
          turnId: 't-1',
          requestId: 'req-2',
          toolTitle: 'Shown when hidden',
          options: [],
        ),
      );
      await tester.pumpAndSettle();
      expect(notifier.shown, hasLength(1));
      expect(notifier.shown.single.body, 'Shown when hidden');

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });

    testWidgets(
      'settings toggle off suppresses permission and question notifications',
      (tester) async {
        settingsRepo.getResult = const Success(
          AppSettings(
            effectiveAgentsDir: '/default/agents',
            defaultAgentsDir: '/default/agents',
            permissionRequestedNotifications: false,
            humanAskedNotifications: false,
          ),
        );
        await mountHost(
          tester,
          chatRepo: chatRepo,
          notifier: notifier,
          soundPlayer: soundPlayer,
          lifecycle: lifecycle,
          settingsRepo: settingsRepo,
        );

        chatRepo.eventsController
          ..add(
            const ChatEventPayload.permissionRequested(
              chatId: 'c-1',
              turnId: 't-1',
              requestId: 'req-1',
              toolTitle: 'Tool',
              options: [],
            ),
          )
          ..add(
            const ChatEventPayload.questionRequested(
              chatId: 'c-1',
              turnId: 't-1',
              questionId: 'q-1',
              questions: [Question(question: 'Q?')],
            ),
          );
        await tester.pumpAndSettle();

        expect(notifier.shown, isEmpty);
        expect(soundPlayer.played, isEmpty);
      },
    );

    testWidgets(
      'activating ChatNotificationTarget calls showAndFocus and navigates to '
      'ChatRoute',
      (tester) async {
        final router = await mountHost(
          tester,
          chatRepo: chatRepo,
          notifier: notifier,
          soundPlayer: soundPlayer,
          lifecycle: lifecycle,
          settingsRepo: settingsRepo,
        );

        notifier.activationsController.add(const ChatNotificationTarget('c-1'));
        await tester.pumpAndSettle();

        expect(lifecycle.showAndFocusCalls, 1);
        expect(
          router.routerDelegate.currentConfiguration.uri.toString(),
          const ChatRoute(id: 'c-1').location,
        );
      },
    );

    testWidgets(
      'turnFinished with usageLimitReached shows usage notification even '
      'on-screen when enabled, and nothing when off',
      (tester) async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await mountHost(
          tester,
          chatRepo: chatRepo,
          notifier: notifier,
          soundPlayer: soundPlayer,
          lifecycle: lifecycle,
          settingsRepo: settingsRepo,
          initialLocation: const ChatRoute(id: 'c-1').location,
        );

        chatRepo.eventsController.add(
          ChatEventPayload.turnFinished(
            chatId: 'c-1',
            usageLimitReached: true,
            turn: ChatTurn(
              id: 't-1',
              chatId: 'c-1',
              sequence: 1,
              status: ChatTurnStatus.failed,
              startedAt: now,
              finishedAt: now,
              errorMessage: '429 Too Many Requests',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(notifier.shown, hasLength(1));
        expect(notifier.shown.single.silent, isFalse);
        expect(notifier.shown.single.body, '429 Too Many Requests');
        expect(
          notifier.shown.single.target,
          const UsageLimitsNotificationTarget(),
        );

        settingsRepo.getResult = const Success(
          AppSettings(
            effectiveAgentsDir: '/default/agents',
            defaultAgentsDir: '/default/agents',
            usageNotifications: false,
          ),
        );
        chatRepo.eventsController.add(
          ChatEventPayload.turnFinished(
            chatId: 'c-1',
            usageLimitReached: true,
            turn: ChatTurn(
              id: 't-2',
              chatId: 'c-1',
              sequence: 2,
              status: ChatTurnStatus.failed,
              startedAt: now,
              finishedAt: now,
              errorMessage: '429 Too Many Requests',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(notifier.shown, hasLength(1));
      },
    );
  });
}
