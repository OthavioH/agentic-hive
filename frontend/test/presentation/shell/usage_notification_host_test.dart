import 'dart:async';

import 'package:agentic_hive_frontend/core/lifecycle/desktop_notifier.dart';
import 'package:agentic_hive_frontend/core/lifecycle/window_lifecycle_service.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/harnesses/usage_limits_repository_impl.dart';
import 'package:agentic_hive_frontend/data/settings/settings_repository_impl.dart';
import 'package:agentic_hive_frontend/domain/settings/settings_repository.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/overview/controllers/overview_controller.dart';
import 'package:agentic_hive_frontend/presentation/shell/widgets/usage_notification_host.dart';
import 'package:agentic_hive_frontend/routes/app_routes.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../overview/fake_usage_limits_repository.dart';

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
  final fixedNow = DateTime.utc(2026, 12, 4, 12);

  late _FakeDesktopNotifier notifier;
  late _FakeWindowLifecycleService windowService;
  late _FakeSettingsRepository settingsRepo;
  late FakeUsageLimitsRepository usageRepo;

  setUp(() {
    notifier = _FakeDesktopNotifier();
    windowService = _FakeWindowLifecycleService();
    settingsRepo = _FakeSettingsRepository();
    usageRepo = FakeUsageLimitsRepository();
  });

  Future<GoRouter> pumpHost(
    WidgetTester tester, {
    String initialLocation = SettingsRoute.path,
  }) async {
    final router = GoRouter(
      initialLocation: initialLocation,
      routes: <RouteBase>[
        ShellRoute(
          builder: (context, state, child) => Column(
            children: <Widget>[
              const UsageNotificationHost(),
              Expanded(child: child),
            ],
          ),
          routes: <RouteBase>[
            GoRoute(
              path: SettingsRoute.path,
              builder: (_, _) => const SizedBox.shrink(),
            ),
            GoRoute(
              path: OverviewRoute.path,
              builder: (_, _) => const SizedBox.shrink(),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          desktopNotifierProvider.overrideWithValue(notifier),
          windowLifecycleServiceProvider.overrideWithValue(windowService),
          settingsRepositoryProvider.overrideWithValue(settingsRepo),
          usageLimitsRepositoryProvider.overrideWith((ref) => usageRepo),
          overviewClockConfigProvider.overrideWithValue(
            OverviewClockConfig(now: () => fixedNow),
          ),
        ],
        child: MaterialApp.router(
          theme: HiveTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pump();
    return router;
  }

  testWidgets('shows notification with formatted copy when toggle is on', (
    tester,
  ) async {
    await pumpHost(tester);

    usageRepo.crossings.add(
      UsageLimitThresholdCrossed(
        harnessId: HarnessId.claudeCode,
        windowId: 'five_hour',
        durationMinutes: 300,
        threshold: 90,
        usedFraction: 0.93,
        resetsAt: DateTime.utc(2026, 12, 4, 14),
      ),
    );
    await tester.pumpAndSettle();

    expect(notifier.shown, hasLength(1));
    expect(notifier.shown.single.title, 'Claude Code usage at 93%');
    expect(notifier.shown.single.body, '5-hour limit, resets in 2 h');
    expect(notifier.shown.single.openLabel, 'Open Overview');
    expect(notifier.shown.single.silent, isFalse);
    expect(notifier.shown.single.target, const UsageLimitsNotificationTarget());
  });

  testWidgets('formats null resetsAt, >100% clamp, weekly, and resets soon', (
    tester,
  ) async {
    await pumpHost(tester);

    usageRepo.crossings
      ..add(
        const UsageLimitThresholdCrossed(
          harnessId: HarnessId.claudeCode,
          windowId: 'five_hour',
          durationMinutes: 300,
          threshold: 100,
          usedFraction: 1.2,
        ),
      )
      ..add(
        UsageLimitThresholdCrossed(
          harnessId: HarnessId.codex,
          windowId: 'weekly',
          durationMinutes: 10080,
          threshold: 70,
          usedFraction: 0.72,
          resetsAt: DateTime.utc(2026, 12, 4, 12, 0, 20),
        ),
      );
    await tester.pumpAndSettle();

    expect(notifier.shown, hasLength(2));
    expect(notifier.shown[0].title, 'Claude Code usage at 100%');
    expect(notifier.shown[0].body, '5-hour limit');
    expect(notifier.shown[1].title, 'Codex usage at 72%');
    expect(notifier.shown[1].body, 'Weekly limit, resets soon');
  });

  testWidgets('drops events when toggle is off and never replays on enable', (
    tester,
  ) async {
    settingsRepo.getResult = const Success(
      AppSettings(
        effectiveAgentsDir: '/default/agents',
        defaultAgentsDir: '/default/agents',
        usageNotifications: false,
      ),
    );
    await pumpHost(tester);

    usageRepo.crossings.add(
      const UsageLimitThresholdCrossed(
        harnessId: HarnessId.claudeCode,
        windowId: 'five_hour',
        durationMinutes: 300,
        threshold: 70,
        usedFraction: 0.75,
      ),
    );
    await tester.pumpAndSettle();
    expect(notifier.shown, isEmpty);

    // Turning toggle back on must not replay earlier events.
    settingsRepo.getResult = const Success(
      AppSettings(
        effectiveAgentsDir: '/default/agents',
        defaultAgentsDir: '/default/agents',
      ),
    );
    await tester.pumpAndSettle();
    expect(notifier.shown, isEmpty);

    // New events after enabling are shown.
    usageRepo.crossings.add(
      const UsageLimitThresholdCrossed(
        harnessId: HarnessId.claudeCode,
        windowId: 'five_hour',
        durationMinutes: 300,
        threshold: 90,
        usedFraction: 0.91,
      ),
    );
    await tester.pumpAndSettle();
    expect(notifier.shown, hasLength(1));
  });

  testWidgets('shows nothing when GetSettings fails', (tester) async {
    settingsRepo.getResult = const FailureResult(NetworkFailure('offline'));
    await pumpHost(tester);

    usageRepo.crossings.add(
      const UsageLimitThresholdCrossed(
        harnessId: HarnessId.claudeCode,
        windowId: 'five_hour',
        durationMinutes: 300,
        threshold: 70,
        usedFraction: 0.75,
      ),
    );
    await tester.pumpAndSettle();
    expect(notifier.shown, isEmpty);
  });

  testWidgets(
    'clicking notification focuses window and navigates to /overview',
    (tester) async {
      final router = await pumpHost(tester);
      expect(
        router.routeInformationProvider.value.uri.path,
        SettingsRoute.path,
      );

      notifier.activationsController.add(const UsageLimitsNotificationTarget());
      await tester.pumpAndSettle();

      expect(windowService.showAndFocusCalls, 1);
      expect(
        router.routeInformationProvider.value.uri.path,
        OverviewRoute.path,
      );
    },
  );

  testWidgets('ignores activations for other targets', (tester) async {
    final router = await pumpHost(tester);
    expect(router.routeInformationProvider.value.uri.path, SettingsRoute.path);

    notifier.activationsController
      ..add(const RunNotificationTarget('r1'))
      ..add(null);
    await tester.pumpAndSettle();

    expect(windowService.showAndFocusCalls, 0);
    expect(router.routeInformationProvider.value.uri.path, SettingsRoute.path);
  });

  testWidgets('activation after dispose does not crash', (tester) async {
    await pumpHost(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    notifier.activationsController.add(const UsageLimitsNotificationTarget());
    await tester.pump();
    expect(windowService.showAndFocusCalls, 0);
  });

  testWidgets('re-subscribes when crossings stream provider rebuilds', (
    tester,
  ) async {
    var activeRepo = usageRepo;
    final router = GoRouter(
      initialLocation: SettingsRoute.path,
      routes: <RouteBase>[
        ShellRoute(
          builder: (context, state, child) => Column(
            children: <Widget>[
              const UsageNotificationHost(),
              Expanded(child: child),
            ],
          ),
          routes: <RouteBase>[
            GoRoute(
              path: SettingsRoute.path,
              builder: (_, _) => const SizedBox.shrink(),
            ),
            GoRoute(
              path: OverviewRoute.path,
              builder: (_, _) => const SizedBox.shrink(),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          desktopNotifierProvider.overrideWithValue(notifier),
          windowLifecycleServiceProvider.overrideWithValue(windowService),
          settingsRepositoryProvider.overrideWithValue(settingsRepo),
          usageLimitsRepositoryProvider.overrideWith((ref) => activeRepo),
          overviewClockConfigProvider.overrideWithValue(
            OverviewClockConfig(now: () => fixedNow),
          ),
        ],
        child: MaterialApp.router(
          theme: HiveTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pump();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(UsageNotificationHost)),
    );
    final nextRepo = FakeUsageLimitsRepository();
    activeRepo = nextRepo;
    container.invalidate(usageLimitsRepositoryProvider);
    await tester.pumpAndSettle();

    nextRepo.crossings.add(
      const UsageLimitThresholdCrossed(
        harnessId: HarnessId.geminiCli,
        windowId: 'five_hour',
        durationMinutes: 300,
        threshold: 90,
        usedFraction: 0.90,
      ),
    );
    await tester.pumpAndSettle();

    expect(notifier.shown, hasLength(1));
    expect(notifier.shown.single.title, 'Gemini CLI usage at 90%');
  });
}
