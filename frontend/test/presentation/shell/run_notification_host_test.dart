import 'dart:async';

import 'package:agentic_hive_frontend/core/lifecycle/desktop_notifier.dart';
import 'package:agentic_hive_frontend/core/lifecycle/notification_sound_player.dart';
import 'package:agentic_hive_frontend/core/lifecycle/window_lifecycle_service.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/overview/overview_providers.dart';
import 'package:agentic_hive_frontend/data/runs/run_providers.dart';
import 'package:agentic_hive_frontend/data/settings/settings_repository_impl.dart';
import 'package:agentic_hive_frontend/domain/runs/run_repository.dart';
import 'package:agentic_hive_frontend/domain/settings/settings_repository.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/shell/widgets/run_notification_host.dart';
import 'package:agentic_hive_frontend/routes/app_routes.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../overview/fake_overview_repository.dart';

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

final class _FakeRunRepository implements RunRepository {
  final Map<String, Result<Run>> runsById = <String, Result<Run>>{};
  int getRunCalls = 0;

  @override
  Future<Result<Run>> getRun(String id) async {
    getRunCalls++;
    return runsById[id] ??
        FailureResult<Run>(NotFoundFailure('Run $id not found'));
  }

  @override
  Future<Result<RunsListResponse>> listRuns({
    RunStatus? status,
    String? workflowId,
    String? workspaceId,
    int? limit,
    int? offset,
  }) => throw UnimplementedError();

  @override
  Future<Result<RunEventsResponse>> getRunEvents(
    String id, {
    int? afterSequence,
    int? limit,
  }) => throw UnimplementedError();

  @override
  Future<Result<List<Checkpoint>>> getRunCheckpoints(String id) =>
      throw UnimplementedError();

  @override
  Future<Result<Run>> startRun(StartRunRequest request) =>
      throw UnimplementedError();

  @override
  Future<Result<Run>> cancelRun(String id) => throw UnimplementedError();

  @override
  Future<Result<Run>> resumeRun(String id) => throw UnimplementedError();

  @override
  Future<Result<RunNodeLogsResponse>> getNodeLogs(
    String id,
    String nodeId, {
    int? attempt,
    int? tail,
  }) => throw UnimplementedError();

  @override
  Future<Result<void>> deleteRun(String id) => throw UnimplementedError();
}

void main() {
  final now = DateTime.utc(2026, 12, 6, 1);

  late _FakeDesktopNotifier notifier;
  late _FakeNotificationSoundPlayer soundPlayer;
  late _FakeWindowLifecycleService windowService;
  late _FakeSettingsRepository settingsRepo;
  late FakeOverviewRepository overviewRepo;
  late _FakeRunRepository runRepo;

  Run makeRun(
    String id, {
    String workflowName = 'Deploy workflow',
    RunStatus status = RunStatus.succeeded,
    String? parentRunId,
  }) => Run(
    id: id,
    workflowName: workflowName,
    workflowDefinition: Workflow(
      id: 'wf-1',
      name: workflowName,
      nodes: const <WorkflowNode>[],
      edges: const <WorkflowEdge>[],
      createdAt: now,
      updatedAt: now,
    ),
    workspaceRoot: '/tmp',
    status: status,
    startedAt: now,
    parentRunId: parentRunId,
  );

  RunEvent ev(RunEventType type, String runId, {int sequence = 1}) => RunEvent(
    id: 'ev-$runId-$sequence',
    runId: runId,
    sequence: sequence,
    type: type,
    createdAt: now,
  );

  Pause pause(
    PauseKind kind,
    String runId, {
    String? parentRunId,
    List<Question> questions = const <Question>[],
    String? title,
    String? instructions,
    Object? proposal,
    PermissionRequest? permissionRequest,
    String workflowName = 'Flow',
  }) => Pause(
    id: 'pause-$runId',
    runId: runId,
    nodeId: 'n1',
    kind: kind,
    status: PauseStatus.pending,
    workflowName: workflowName,
    nodeLabel: 'Node 1',
    createdAt: now,
    parentRunId: parentRunId,
    questions: questions,
    title: title,
    instructions: instructions,
    proposal: proposal,
    permissionRequest: permissionRequest,
  );

  setUp(() {
    notifier = _FakeDesktopNotifier();
    soundPlayer = _FakeNotificationSoundPlayer();
    windowService = _FakeWindowLifecycleService();
    settingsRepo = _FakeSettingsRepository();
    overviewRepo = FakeOverviewRepository();
    runRepo = _FakeRunRepository();
  });

  tearDown(() async {
    await overviewRepo.dispose();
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
              const RunNotificationHost(),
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
            GoRoute(
              path: '${RunsRoute.path}/${RunDetailRoute.subPath}',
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
          notificationSoundPlayerProvider.overrideWithValue(soundPlayer),
          windowLifecycleServiceProvider.overrideWithValue(windowService),
          settingsRepositoryProvider.overrideWithValue(settingsRepo),
          overviewRepositoryProvider.overrideWithValue(overviewRepo),
          runRepositoryProvider.overrideWithValue(runRepo),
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

  testWidgets('notifies silently and plays sound for top-level runSucceeded', (
    tester,
  ) async {
    runRepo.runsById['r1'] = Success(
      makeRun('r1', workflowName: 'Release pipeline'),
    );
    await pumpHost(tester);

    overviewRepo.emitRunEvent(ev(RunEventType.runSucceeded, 'r1'));
    await tester.pumpAndSettle();

    expect(notifier.shown, hasLength(1));
    expect(notifier.shown.single.title, 'Run succeeded');
    expect(notifier.shown.single.body, 'Release pipeline');
    expect(notifier.shown.single.openLabel, 'Open run');
    expect(notifier.shown.single.silent, isTrue);
    expect(notifier.shown.single.target, const RunNotificationTarget('r1'));
    expect(soundPlayer.played, <NotificationSound>[
      NotificationSound.runSucceeded,
    ]);
  });

  testWidgets('notifies silently and plays sound for top-level runFailed', (
    tester,
  ) async {
    runRepo.runsById['r2'] = Success(
      makeRun('r2', workflowName: 'Nightly build', status: RunStatus.failed),
    );
    await pumpHost(tester);

    overviewRepo.emitRunEvent(ev(RunEventType.runFailed, 'r2'));
    await tester.pumpAndSettle();

    expect(notifier.shown, hasLength(1));
    expect(notifier.shown.single.title, 'Run failed');
    expect(notifier.shown.single.body, 'Nightly build');
    expect(notifier.shown.single.openLabel, 'Open run');
    expect(notifier.shown.single.silent, isTrue);
    expect(notifier.shown.single.target, const RunNotificationTarget('r2'));
    expect(soundPlayer.played, <NotificationSound>[
      NotificationSound.runFailed,
    ]);
  });

  testWidgets('ignores child run completions', (tester) async {
    runRepo.runsById['c1'] = Success(makeRun('c1', parentRunId: 'p1'));
    runRepo.runsById['c2'] = Success(
      makeRun('c2', status: RunStatus.failed, parentRunId: 'p1'),
    );
    await pumpHost(tester);

    overviewRepo
      ..emitRunEvent(ev(RunEventType.runSucceeded, 'c1'))
      ..emitRunEvent(ev(RunEventType.runFailed, 'c2', sequence: 2));
    await tester.pumpAndSettle();

    expect(notifier.shown, isEmpty);
    expect(soundPlayer.played, isEmpty);
  });

  testWidgets(
    'ignores non-completion and non-terminal events without calling getRun',
    (tester) async {
      await pumpHost(tester);

      overviewRepo
        ..emitRunEvent(ev(RunEventType.runCancelled, 'r1'))
        ..emitRunEvent(ev(RunEventType.runInterrupted, 'r2', sequence: 2))
        ..emitRunEvent(
          ev(RunEventType.runCancellationUncertain, 'r3', sequence: 3),
        )
        ..emitRunEvent(ev(RunEventType.runCancelling, 'r4', sequence: 4))
        ..emitRunEvent(ev(RunEventType.runStarted, 'r5', sequence: 5))
        ..emitRunEvent(ev(RunEventType.nodeCompleted, 'r6', sequence: 6));
      await tester.pumpAndSettle();

      expect(notifier.shown, isEmpty);
      expect(soundPlayer.played, isEmpty);
      expect(runRepo.getRunCalls, 0);
    },
  );

  testWidgets('gates each completion kind independently via settings', (
    tester,
  ) async {
    runRepo.runsById['r1'] = Success(makeRun('r1'));
    runRepo.runsById['r2'] = Success(makeRun('r2', status: RunStatus.failed));
    settingsRepo.getResult = const Success(
      AppSettings(
        effectiveAgentsDir: '/default/agents',
        defaultAgentsDir: '/default/agents',
        runSucceededNotifications: false,
      ),
    );
    await pumpHost(tester);

    overviewRepo
      ..emitRunEvent(ev(RunEventType.runSucceeded, 'r1'))
      ..emitRunEvent(ev(RunEventType.runFailed, 'r2', sequence: 2));
    await tester.pumpAndSettle();

    expect(notifier.shown, hasLength(1));
    expect(notifier.shown.single.title, 'Run failed');
    expect(soundPlayer.played, <NotificationSound>[
      NotificationSound.runFailed,
    ]);

    settingsRepo.getResult = const Success(
      AppSettings(
        effectiveAgentsDir: '/default/agents',
        defaultAgentsDir: '/default/agents',
        runFailedNotifications: false,
      ),
    );

    overviewRepo
      ..emitRunEvent(ev(RunEventType.runSucceeded, 'r1', sequence: 3))
      ..emitRunEvent(ev(RunEventType.runFailed, 'r2', sequence: 4));
    await tester.pumpAndSettle();

    expect(notifier.shown, hasLength(2));
    expect(notifier.shown.last.title, 'Run succeeded');
    expect(soundPlayer.played, <NotificationSound>[
      NotificationSound.runFailed,
      NotificationSound.runSucceeded,
    ]);
  });

  testWidgets('does nothing when GetSettings or GetRun fails', (tester) async {
    await pumpHost(tester);

    settingsRepo.getResult = const FailureResult<AppSettings>(
      NetworkFailure('offline'),
    );
    overviewRepo.emitRunEvent(ev(RunEventType.runSucceeded, 'r1'));
    await tester.pumpAndSettle();

    expect(notifier.shown, isEmpty);
    expect(soundPlayer.played, isEmpty);

    settingsRepo.getResult = const Success(
      AppSettings(
        effectiveAgentsDir: '/default/agents',
        defaultAgentsDir: '/default/agents',
      ),
    );
    overviewRepo.emitRunEvent(ev(RunEventType.runFailed, 'missing-run'));
    await tester.pumpAndSettle();

    expect(notifier.shown, isEmpty);
    expect(soundPlayer.played, isEmpty);
  });

  testWidgets('ignores reconnect sync and emits nothing on mount', (
    tester,
  ) async {
    await pumpHost(tester);
    expect(notifier.shown, isEmpty);
    expect(soundPlayer.played, isEmpty);

    overviewRepo.emitReconnectSync();
    await tester.pumpAndSettle();

    expect(notifier.shown, isEmpty);
    expect(soundPlayer.played, isEmpty);
  });

  testWidgets(
    'clicking run notification focuses window and navigates to /runs/:id; ignores other targets',
    (tester) async {
      final router = await pumpHost(tester);
      expect(
        router.routeInformationProvider.value.uri.path,
        SettingsRoute.path,
      );

      notifier.activationsController
        ..add(const UsageLimitsNotificationTarget())
        ..add(null);
      await tester.pumpAndSettle();
      expect(windowService.showAndFocusCalls, 0);
      expect(
        router.routeInformationProvider.value.uri.path,
        SettingsRoute.path,
      );

      notifier.activationsController.add(const RunNotificationTarget('r1'));
      await tester.pumpAndSettle();
      expect(windowService.showAndFocusCalls, 1);
      expect(router.routeInformationProvider.value.uri.path, '/runs/r1');
    },
  );

  testWidgets('activation after dispose does not crash', (tester) async {
    await pumpHost(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    notifier.activationsController.add(const RunNotificationTarget('r1'));
    await tester.pump();
    expect(windowService.showAndFocusCalls, 0);
  });

  testWidgets(
    'notifies silently with humanAsked sound for askHuman on top-level and '
    'child runs',
    (tester) async {
      await pumpHost(tester);

      overviewRepo
        ..emitPauseCreated(
          pause(
            PauseKind.askHuman,
            'r1',
            questions: const <Question>[Question(question: 'What now?')],
          ),
        )
        ..emitPauseCreated(
          pause(
            PauseKind.askHuman,
            'c1',
            parentRunId: 'p1',
            questions: const <Question>[Question(question: 'What now?')],
          ),
        );
      await tester.pumpAndSettle();

      expect(notifier.shown, hasLength(2));
      for (final (i, runId) in <String>['r1', 'c1'].indexed) {
        expect(notifier.shown[i].title, 'Agentic Hive needs your answer');
        expect(notifier.shown[i].body, 'Flow — What now?');
        expect(notifier.shown[i].openLabel, 'Open run');
        expect(notifier.shown[i].silent, isTrue);
        expect(notifier.shown[i].target, RunNotificationTarget(runId));
      }
      expect(soundPlayer.played, <NotificationSound>[
        NotificationSound.humanAsked,
        NotificationSound.humanAsked,
      ]);
    },
  );

  testWidgets('notifies silently without sound for humanApproval with title, '
      'instructions, or proposal', (tester) async {
    await pumpHost(tester);

    overviewRepo
      ..emitPauseCreated(
        pause(PauseKind.humanApproval, 'r1', title: 'Review plan'),
      )
      ..emitPauseCreated(
        pause(
          PauseKind.humanApproval,
          'c1',
          parentRunId: 'p1',
          instructions: 'Check the diff',
        ),
      )
      ..emitPauseCreated(
        pause(PauseKind.humanApproval, 'r2', proposal: const {'a': 1}),
      );
    await tester.pumpAndSettle();

    expect(notifier.shown, hasLength(3));
    expect(notifier.shown[0].title, 'Agentic Hive needs your answer');
    expect(notifier.shown[0].body, 'Flow — Review plan');
    expect(notifier.shown[0].silent, isTrue);
    expect(notifier.shown[0].target, const RunNotificationTarget('r1'));
    expect(notifier.shown[1].body, 'Flow — Check the diff');
    expect(notifier.shown[1].target, const RunNotificationTarget('c1'));
    expect(notifier.shown[2].body, 'Flow — {"a":1}');
    expect(notifier.shown[2].target, const RunNotificationTarget('r2'));
    expect(soundPlayer.played, isEmpty);
  });

  testWidgets(
    'notifies silently without sound for permissionRequest on top-level and '
    'child runs',
    (tester) async {
      await pumpHost(tester);

      const req = PermissionRequest(
        harness: HarnessId.claudeCode,
        toolTitle: 'Run shell',
        toolKind: 'execute',
      );
      overviewRepo
        ..emitPauseCreated(
          pause(PauseKind.permissionRequest, 'r1', permissionRequest: req),
        )
        ..emitPauseCreated(
          pause(
            PauseKind.permissionRequest,
            'c1',
            parentRunId: 'p1',
            permissionRequest: req,
          ),
        );
      await tester.pumpAndSettle();

      expect(notifier.shown, hasLength(2));
      for (final (i, runId) in <String>['r1', 'c1'].indexed) {
        expect(notifier.shown[i].title, 'Permission requested');
        expect(notifier.shown[i].body, 'Flow — Run shell');
        expect(notifier.shown[i].openLabel, 'Open run');
        expect(notifier.shown[i].silent, isTrue);
        expect(notifier.shown[i].target, RunNotificationTarget(runId));
      }
      expect(soundPlayer.played, isEmpty);
    },
  );

  testWidgets(
    'collapses whitespace, truncates at 120 chars, and omits blank detail',
    (tester) async {
      await pumpHost(tester);

      overviewRepo
        ..emitPauseCreated(
          pause(
            PauseKind.askHuman,
            'r1',
            questions: <Question>[
              Question(question: 'line1\n\n   line2\t${'x' * 300}'),
            ],
          ),
        )
        ..emitPauseCreated(
          pause(
            PauseKind.askHuman,
            'r2',
            questions: const <Question>[Question(question: '   ')],
          ),
        )
        ..emitPauseCreated(
          pause(
            PauseKind.permissionRequest,
            'r3',
            permissionRequest: const PermissionRequest(
              harness: HarnessId.codex,
              toolTitle: '',
              toolKind: 'execute',
            ),
          ),
        )
        ..emitPauseCreated(pause(PauseKind.humanApproval, 'r4'));
      await tester.pumpAndSettle();

      expect(notifier.shown, hasLength(4));
      expect(notifier.shown[0].body, startsWith('Flow — line1 line2'));
      expect(notifier.shown[0].body, isNot(contains('\n')));
      expect(notifier.shown[0].body.characters.length, 120);
      expect(notifier.shown[0].body, endsWith('…'));
      expect(notifier.shown[1].body, 'Flow');
      expect(notifier.shown[2].body, 'Flow');
      expect(notifier.shown[3].body, 'Flow');
    },
  );

  testWidgets(
    'gates humanAsked and permissionRequested toggles independently',
    (tester) async {
      settingsRepo.getResult = const Success(
        AppSettings(
          effectiveAgentsDir: '/default/agents',
          defaultAgentsDir: '/default/agents',
          humanAskedNotifications: false,
        ),
      );
      await pumpHost(tester);

      overviewRepo
        ..emitPauseCreated(
          pause(
            PauseKind.askHuman,
            'r1',
            questions: const <Question>[Question(question: 'Q?')],
          ),
        )
        ..emitPauseCreated(
          pause(PauseKind.humanApproval, 'r2', title: 'Approve'),
        )
        ..emitPauseCreated(
          pause(
            PauseKind.permissionRequest,
            'r3',
            permissionRequest: const PermissionRequest(
              harness: HarnessId.claudeCode,
              toolTitle: 'Run shell',
              toolKind: 'execute',
            ),
          ),
        );
      await tester.pumpAndSettle();

      expect(notifier.shown, hasLength(1));
      expect(notifier.shown.single.title, 'Permission requested');
      expect(soundPlayer.played, isEmpty);

      settingsRepo.getResult = const Success(
        AppSettings(
          effectiveAgentsDir: '/default/agents',
          defaultAgentsDir: '/default/agents',
          permissionRequestedNotifications: false,
        ),
      );
      overviewRepo
        ..emitPauseCreated(
          pause(
            PauseKind.permissionRequest,
            'r4',
            permissionRequest: const PermissionRequest(
              harness: HarnessId.claudeCode,
              toolTitle: 'Run shell',
              toolKind: 'execute',
            ),
          ),
        )
        ..emitPauseCreated(
          pause(
            PauseKind.askHuman,
            'r5',
            questions: const <Question>[Question(question: 'Q2?')],
          ),
        );
      await tester.pumpAndSettle();

      expect(notifier.shown, hasLength(2));
      expect(notifier.shown.last.title, 'Agentic Hive needs your answer');
      expect(soundPlayer.played, <NotificationSound>[
        NotificationSound.humanAsked,
      ]);
    },
  );

  testWidgets('ignores reconnect sync and pause resolved events', (
    tester,
  ) async {
    await pumpHost(tester);

    overviewRepo
      ..emitReconnectSync()
      ..emitPauseResolved(
        pause(
          PauseKind.askHuman,
          'r1',
          questions: const <Question>[Question(question: 'Q?')],
        ),
      );
    await tester.pumpAndSettle();

    expect(notifier.shown, isEmpty);
    expect(soundPlayer.played, isEmpty);
  });

  testWidgets('clicking askHuman notification focuses window and opens run', (
    tester,
  ) async {
    final router = await pumpHost(tester);
    overviewRepo.emitPauseCreated(
      pause(
        PauseKind.askHuman,
        'r1',
        questions: const <Question>[Question(question: 'What now?')],
      ),
    );
    await tester.pumpAndSettle();

    notifier.activationsController.add(const RunNotificationTarget('r1'));
    await tester.pumpAndSettle();

    expect(windowService.showAndFocusCalls, 1);
    expect(router.routeInformationProvider.value.uri.path, '/runs/r1');
  });

  testWidgets('does nothing on pauseCreated when GetSettings fails', (
    tester,
  ) async {
    await pumpHost(tester);
    settingsRepo.getResult = const FailureResult<AppSettings>(
      NetworkFailure('offline'),
    );

    overviewRepo.emitPauseCreated(
      pause(
        PauseKind.askHuman,
        'r1',
        questions: const <Question>[Question(question: 'What now?')],
      ),
    );
    await tester.pumpAndSettle();

    expect(notifier.shown, isEmpty);
    expect(soundPlayer.played, isEmpty);
  });
}
