import 'dart:async';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/core/shell/side_rail_expanded_store.dart';
import 'package:agentic_hive_frontend/core/shell/side_rail_pin_store.dart';
import 'package:agentic_hive_frontend/data/chats/chat_providers.dart';
import 'package:agentic_hive_frontend/data/harnesses/harness_repository_impl.dart';
import 'package:agentic_hive_frontend/data/pauses/pause_providers.dart';
import 'package:agentic_hive_frontend/data/runs/run_providers.dart';
import 'package:agentic_hive_frontend/data/settings/settings_repository_impl.dart';
import 'package:agentic_hive_frontend/data/skills/file_outdated_banner_store.dart';
import 'package:agentic_hive_frontend/data/skills/skill_notice_repository_impl.dart';
import 'package:agentic_hive_frontend/data/workflows/workflow_providers.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_providers.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_tree_changes_providers.dart';
import 'package:agentic_hive_frontend/domain/pauses/pause_event.dart';
import 'package:agentic_hive_frontend/domain/pauses/pause_repository.dart';
import 'package:agentic_hive_frontend/domain/runs/run_repository.dart';
import 'package:agentic_hive_frontend/domain/settings/settings_repository.dart';
import 'package:agentic_hive_frontend/domain/workflows/workflow_deletion_update.dart';
import 'package:agentic_hive_frontend/domain/workflows/workflow_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_selection_store.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_tree_changes_source.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/runs/widgets/start_run_dialog.dart';
import 'package:agentic_hive_frontend/presentation/shell/widgets/app_shell.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/side_rail_tree_controller.dart';
import 'package:agentic_hive_frontend/presentation/workspace/widgets/side_rail_tree.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_chat_repository.dart';
import '../harnesses/scripted_harness_repository.dart';
import '../skills/memory_outdated_banner_store.dart';
import '../skills/scripted_skill_notice_repository.dart';
import '../workspace/fake_workspace_repository.dart';

final class _FakePinStore implements SideRailPinStore {
  bool pinned = false;
  final List<bool> saved = <bool>[];

  @override
  Future<bool> load() async => pinned;

  @override
  Future<void> save(bool next) async {
    pinned = next;
    saved.add(next);
  }
}

final class _FakeExpandedStore implements SideRailExpandedStore {
  bool expanded = true;
  final List<bool> saved = <bool>[];

  @override
  Future<bool> load() async => expanded;

  @override
  Future<void> save(bool next) async {
    expanded = next;
    saved.add(next);
  }
}

final class _FakeSelectionStore implements WorkspaceSelectionStore {
  @override
  Future<String?> load() async => null;

  @override
  Future<void> save(String? workspaceId) async {}
}

final class _NoChangesSource implements WorkspaceTreeChangesSource {
  @override
  Stream<WorkspaceTreeChange> get changes =>
      const Stream<WorkspaceTreeChange>.empty();
}

final class _FakeRunsRepo implements RunRepository {
  List<RunSummary> runs = <RunSummary>[];
  int listCalls = 0;

  @override
  Future<Result<RunsListResponse>> listRuns({
    RunStatus? status,
    String? workflowId,
    String? workspaceId,
    int? limit,
    int? offset,
  }) async {
    listCalls++;
    final filtered = workspaceId == null
        ? runs
        : runs.where((r) => r.workspaceId == workspaceId).toList();
    return Success<RunsListResponse>(
      RunsListResponse(items: filtered, total: filtered.length),
    );
  }

  @override
  Future<Result<Run>> cancelRun(String id) => throw UnimplementedError();

  @override
  Future<Result<void>> deleteRun(String id) => throw UnimplementedError();

  @override
  Future<Result<RunNodeLogsResponse>> getNodeLogs(
    String id,
    String nodeId, {
    int? attempt,
    int? tail,
  }) => throw UnimplementedError();

  @override
  Future<Result<Run>> getRun(String id) => throw UnimplementedError();

  @override
  Future<Result<List<Checkpoint>>> getRunCheckpoints(String id) =>
      throw UnimplementedError();

  @override
  Future<Result<RunEventsResponse>> getRunEvents(
    String id, {
    int? afterSequence,
    int? limit,
  }) => throw UnimplementedError();

  @override
  Future<Result<Run>> resumeRun(String id) => throw UnimplementedError();

  @override
  Future<Result<Run>> startRun(StartRunRequest request) =>
      throw UnimplementedError();
}

final class _FakePauseRepo implements PauseRepository {
  @override
  Future<Result<List<Pause>>> listPendingPauses() async =>
      const Success<List<Pause>>(<Pause>[]);

  @override
  Future<Result<Pause>> answerPause(String id, AnswerPauseRequest request) =>
      throw UnimplementedError();

  @override
  Stream<PauseEvent> watchPauseEvents() => const Stream<PauseEvent>.empty();

  @override
  Stream<int> watchPendingPausesCount() => const Stream<int>.empty();
}

final class _FakeWorkflowRepo implements WorkflowRepository {
  @override
  Future<Result<List<WorkflowSummary>>> listWorkflows({
    DefinitionScope scope = const GlobalScope(),
  }) async => const Success<List<WorkflowSummary>>(<WorkflowSummary>[]);

  @override
  Future<Result<WorkflowResponse>> createWorkflow(
    CreateWorkflowRequest request,
  ) => throw UnimplementedError();

  @override
  Stream<WorkflowDeletionUpdate> deleteWorkflow(
    String id, {
    DefinitionScope scope = const GlobalScope(),
    String? revision,
    bool force = false,
  }) => throw UnimplementedError();

  @override
  Future<Result<WorkflowResponse>> duplicateWorkflow(
    String id, {
    String? name,
    DefinitionScope scope = const GlobalScope(),
  }) => throw UnimplementedError();

  @override
  Future<Result<WorkflowResponse>> getWorkflow(
    String id, {
    DefinitionScope scope = const GlobalScope(),
  }) => throw UnimplementedError();

  @override
  Future<Result<WorkflowResponse>> updateWorkflow(
    String id,
    UpdateWorkflowRequest request, {
    DefinitionScope scope = const GlobalScope(),
  }) => throw UnimplementedError();

  @override
  Future<Result<WorkflowValidationResult>> validateWorkflow(
    Workflow workflow,
  ) => throw UnimplementedError();
}

final class _FakeSettingsRepo implements SettingsRepository {
  @override
  Future<Result<ExecutionSettings>> getExecutionSettings() async =>
      const Success(ExecutionSettings());

  @override
  Future<Result<ExecutionSettings>> updateExecutionSettings(
    ExecutionSettings settings,
  ) async => Success(settings);

  @override
  Future<Result<AppSettings>> getSettings() async => const Success<AppSettings>(
    AppSettings(
      defaultAgentsDir: '/tmp/agents',
      effectiveAgentsDir: '/tmp/agents',
    ),
  );

  @override
  Future<Result<AppSettings>> updateSettings(UpdateSettingsRequest request) =>
      throw UnimplementedError();

  @override
  Stream<AppSettings> watchSettingsUpdates() =>
      const Stream<AppSettings>.empty();
}

RunSummary _makeRun({
  required String id,
  required String workspaceId,
  required String workflowName,
  required RunStatus status,
  required DateTime startedAt,
  DateTime? finishedAt,
  String? worktreePath,
}) => RunSummary(
  id: id,
  workflowName: workflowName,
  status: status,
  startedAt: startedAt,
  finishedAt: finishedAt,
  checkpointCount: 1,
  workspaceId: workspaceId,
  worktreePath: worktreePath,
);

Widget _mountShellApp({
  required FakeWorkspaceRepository workspaceRepo,
  required _FakeRunsRepo runsRepo,
  required _FakePinStore pinStore,
  required DateTime fixedNow,
  _FakeExpandedStore? expandedStore,
  FakeChatRepository? chatRepo,
  double textScale = 1.0,
  String initialLocation = '/overview',
  void Function(String path)? onRoute,
}) {
  final harnessRepo = ScriptedHarnessRepository();
  final noticeRepo = ScriptedSkillNoticeRepository();
  addTearDown(harnessRepo.dispose);
  addTearDown(noticeRepo.dispose);

  final container = ProviderContainer.test(
    overrides: [
      sideRailExpandedStoreProvider.overrideWithValue(
        expandedStore ?? _FakeExpandedStore(),
      ),
      sideRailPinStoreProvider.overrideWithValue(pinStore),
      workspaceRepositoryProvider.overrideWithValue(workspaceRepo),
      workspaceSelectionStoreProvider.overrideWithValue(_FakeSelectionStore()),
      runRepositoryProvider.overrideWithValue(runsRepo),
      pauseRepositoryProvider.overrideWithValue(_FakePauseRepo()),
      workflowRepositoryProvider.overrideWithValue(_FakeWorkflowRepo()),
      settingsRepositoryProvider.overrideWithValue(_FakeSettingsRepo()),
      sideRailTreeClockProvider.overrideWithValue(() => fixedNow),
      workspaceTreeChangesSourceProvider.overrideWithValue(_NoChangesSource()),
      sideRailTreeDebounceProvider.overrideWithValue(Duration.zero),
      harnessRepositoryProvider.overrideWithValue(harnessRepo),
      skillNoticeRepositoryProvider.overrideWithValue(noticeRepo),
      outdatedBannerStoreProvider.overrideWithValue(
        MemoryOutdatedBannerStore(),
      ),
      chatRepositoryProvider.overrideWithValue(
        chatRepo ?? FakeChatRepository(),
      ),
    ],
  );

  final router = GoRouter(
    initialLocation: initialLocation,
    routes: <RouteBase>[
      ShellRoute(
        builder: (context, state, child) =>
            AppShell(location: state.uri.path, child: child),
        routes: <RouteBase>[
          GoRoute(
            path: '/overview',
            builder: (context, state) {
              onRoute?.call(state.uri.path);
              return const Center(child: Text('Overview Page'));
            },
          ),
          GoRoute(
            path: '/runs/:id',
            builder: (context, state) {
              onRoute?.call(state.uri.path);
              return Center(child: Text('Run ${state.pathParameters['id']}'));
            },
          ),
          GoRoute(
            path: '/settings',
            builder: (context, state) {
              onRoute?.call(state.uri.path);
              return const Center(child: Text('Settings Page'));
            },
            routes: <RouteBase>[
              GoRoute(
                path: 'general',
                builder: (context, state) {
                  onRoute?.call(state.uri.path);
                  return const Center(child: Text('Settings General Page'));
                },
              ),
            ],
          ),
          GoRoute(
            path: '/settingsx',
            builder: (context, state) {
              onRoute?.call(state.uri.path);
              return const Center(child: Text('SettingsX Page'));
            },
          ),
        ],
      ),
    ],
  );

  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(
      theme: HiveTheme.dark(),
      routerConfig: router,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
    ),
  );
}

void main() {
  const desktopSize = Size(1440, 900);
  final fixedNow = DateTime.utc(2026, 11, 25, 10);

  Future<void> pumpShell(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(HiveMotionTokens.standard.long);
    await tester.pump();
  }

  ({
    FakeWorkspaceRepository workspaceRepo,
    _FakeRunsRepo runsRepo,
    _FakePinStore pinStore,
  })
  buildPopulatedDeps({bool withActiveRuns = true}) {
    final ws1 = makeWorkspace(name: 'hive-core', rootPath: '/repos/hive-core');
    final ws2 = makeWorkspace(
      id: 'ws-2',
      name: 'hive-docs',
      rootPath: '/repos/hive-docs',
    );
    final wt1 = makeWorktree(
      id: 'wt-1',
      name: 'main',
      path: '/repos/hive-core',
    );
    final wt2 = makeWorktree(
      id: 'wt-2',
      name: 'feat-panel',
      path: '/repos/hive-core-wt',
      branch: 'feat/panel',
      isPrimary: false,
    );
    final wt3 = makeWorktree(
      id: 'wt-3',
      name: 'main',
      path: '/repos/hive-docs',
    );
    final workspaceRepo = FakeWorkspaceRepository(workspaces: [ws1, ws2])
      ..worktreesByWorkspaceId = {
        'ws-1': [wt1, wt2],
        'ws-2': [wt3],
      };

    final runsRepo = _FakeRunsRepo()
      ..runs = withActiveRuns
          ? <RunSummary>[
              _makeRun(
                id: 'run-1',
                workspaceId: 'ws-1',
                workflowName: 'CI Pipeline',
                status: RunStatus.running,
                startedAt: DateTime.utc(2026, 11, 25, 9, 59, 30),
                worktreePath: '/repos/hive-core',
              ),
              _makeRun(
                id: 'run-2',
                workspaceId: 'ws-1',
                workflowName: 'Deploy Staging',
                status: RunStatus.paused,
                startedAt: DateTime.utc(2026, 11, 25, 9, 58),
                worktreePath: '/repos/hive-core-wt',
              ),
              _makeRun(
                id: 'run-3',
                workspaceId: 'ws-2',
                workflowName: 'Build Docs',
                status: RunStatus.cancelling,
                startedAt: DateTime.utc(2026, 11, 25, 9, 59, 15),
                worktreePath: '/repos/hive-docs',
              ),
              _makeRun(
                id: 'run-4',
                workspaceId: 'ws-2',
                workflowName: 'Old Check',
                status: RunStatus.succeeded,
                startedAt: DateTime.utc(2026, 11, 25, 9),
                finishedAt: DateTime.utc(2026, 11, 25, 9, 5),
                worktreePath: '/repos/hive-docs',
              ),
            ]
          : <RunSummary>[];

    return (
      workspaceRepo: workspaceRepo,
      runsRepo: runsRepo,
      pinStore: _FakePinStore(),
    );
  }

  group('AppShell side-rail section', () {
    testWidgets(
      'shows Workspaces semantics without badge when zero active runs',
      (tester) async {
        await tester.binding.setSurfaceSize(desktopSize);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final deps = buildPopulatedDeps(withActiveRuns: false);
        await tester.pumpWidget(
          _mountShellApp(
            workspaceRepo: deps.workspaceRepo,
            runsRepo: deps.runsRepo,
            pinStore: deps.pinStore,
            fixedNow: fixedNow,
          ),
        );
        await pumpShell(tester);

        expect(find.bySemanticsLabel('Workspaces'), findsWidgets);
        expect(find.text('0'), findsNothing);
      },
    );

    testWidgets(
      'shows total active runs badge excluded from semantics and l10n label',
      (tester) async {
        await tester.binding.setSurfaceSize(desktopSize);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final deps = buildPopulatedDeps();
        await tester.pumpWidget(
          _mountShellApp(
            workspaceRepo: deps.workspaceRepo,
            runsRepo: deps.runsRepo,
            pinStore: deps.pinStore,
            fixedNow: fixedNow,
          ),
        );
        await pumpShell(tester);

        expect(
          find.bySemanticsLabel('Workspaces, 3 active runs'),
          findsOneWidget,
        );
        expect(find.text('3'), findsOneWidget);
        expect(find.bySemanticsLabel('3'), findsNothing);
      },
    );

    testWidgets('opening panel shows SideRailTree and refresh reloads tree', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(desktopSize);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final deps = buildPopulatedDeps();
      await tester.pumpWidget(
        _mountShellApp(
          workspaceRepo: deps.workspaceRepo,
          runsRepo: deps.runsRepo,
          pinStore: deps.pinStore,
          fixedNow: fixedNow,
        ),
      );
      await pumpShell(tester);

      await tester.tap(find.bySemanticsLabel('Workspaces, 3 active runs'));
      await pumpShell(tester);

      expect(find.byType(SideRailTree), findsOneWidget);
      expect(
        find.byKey(const Key('side_rail_tree_refresh_button')),
        findsOneWidget,
      );

      final beforeCalls = deps.runsRepo.listCalls;
      await tester.tap(find.byKey(const Key('side_rail_tree_refresh_button')));
      await pumpShell(tester);
      expect(deps.runsRepo.listCalls, greaterThan(beforeCalls));
    });

    testWidgets('clicking a run navigates and closes unpinned panel', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(desktopSize);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final routes = <String>[];
      final deps = buildPopulatedDeps();
      await tester.pumpWidget(
        _mountShellApp(
          workspaceRepo: deps.workspaceRepo,
          runsRepo: deps.runsRepo,
          pinStore: deps.pinStore,
          fixedNow: fixedNow,
          onRoute: routes.add,
        ),
      );
      await pumpShell(tester);

      await tester.tap(find.bySemanticsLabel('Workspaces, 3 active runs'));
      await pumpShell(tester);
      expect(find.byType(SideRailTree), findsOneWidget);

      await tester.tap(find.byKey(const Key('tree_run_run-1')));
      await pumpShell(tester);

      expect(routes, contains('/runs/run-1'));
      expect(find.text('Run run-1'), findsOneWidget);
      expect(find.byType(SideRailTree), findsNothing);
    });

    testWidgets(
      'StartRunDialog and Remove worktree dialog keep unpinned panel open',
      (tester) async {
        await tester.binding.setSurfaceSize(desktopSize);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final deps = buildPopulatedDeps();
        await tester.pumpWidget(
          _mountShellApp(
            workspaceRepo: deps.workspaceRepo,
            runsRepo: deps.runsRepo,
            pinStore: deps.pinStore,
            fixedNow: fixedNow,
          ),
        );
        await pumpShell(tester);

        await tester.tap(find.bySemanticsLabel('Workspaces, 3 active runs'));
        await pumpShell(tester);
        expect(find.byType(SideRailTree), findsOneWidget);

        // Open StartRunDialog from tree.
        await tester.tap(find.byKey(const Key('tree_start_run_ws-1_wt-1')));
        await pumpShell(tester);
        expect(find.byType(StartRunDialog), findsOneWidget);
        expect(find.byType(SideRailTree), findsOneWidget);

        // Cancel StartRunDialog: panel remains open.
        await tester.tap(find.byKey(const Key('start_run_cancel_button')));
        await pumpShell(tester);
        expect(find.byType(StartRunDialog), findsNothing);
        expect(find.byType(SideRailTree), findsOneWidget);

        // Open Remove worktree dialog from tree.
        await tester.tap(
          find.byKey(const Key('tree_remove_worktree_ws-1_wt-2')),
        );
        await pumpShell(tester);
        expect(find.byType(HiveConfirmDialog), findsOneWidget);
        expect(find.byType(SideRailTree), findsOneWidget);

        // Cancel Remove worktree dialog: panel remains open.
        await tester.tap(find.text('Cancel'));
        await pumpShell(tester);
        expect(find.byType(HiveConfirmDialog), findsNothing);
        expect(find.byType(SideRailTree), findsOneWidget);
      },
    );

    testWidgets('pinning panel persists state and stays open on run click', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(desktopSize);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final deps = buildPopulatedDeps();
      await tester.pumpWidget(
        _mountShellApp(
          workspaceRepo: deps.workspaceRepo,
          runsRepo: deps.runsRepo,
          pinStore: deps.pinStore,
          fixedNow: fixedNow,
        ),
      );
      await pumpShell(tester);

      await tester.tap(find.bySemanticsLabel('Workspaces, 3 active runs'));
      await pumpShell(tester);

      await tester.tap(find.bySemanticsLabel('Pin panel'));
      await pumpShell(tester);

      expect(deps.pinStore.saved, <bool>[true]);
      expect(find.bySemanticsLabel('Unpin panel'), findsOneWidget);
      expect(find.byType(SideRailTree), findsOneWidget);

      // Clicking a run keeps the pinned panel open.
      await tester.tap(find.byKey(const Key('tree_run_run-1')));
      await pumpShell(tester);
      expect(find.text('Run run-1'), findsOneWidget);
      expect(find.byType(SideRailTree), findsOneWidget);
    });
  });

  group('AppShell side-rail expanded state', () {
    testWidgets('renders HiveSideRail expanded by default', (tester) async {
      await tester.binding.setSurfaceSize(desktopSize);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final deps = buildPopulatedDeps(withActiveRuns: false);
      await tester.pumpWidget(
        _mountShellApp(
          workspaceRepo: deps.workspaceRepo,
          runsRepo: deps.runsRepo,
          pinStore: deps.pinStore,
          fixedNow: fixedNow,
        ),
      );
      await pumpShell(tester);

      expect(find.bySemanticsLabel('Collapse navigation rail'), findsOneWidget);
      expect(find.bySemanticsLabel('Expand navigation rail'), findsNothing);
      expect(
        tester.widget<HiveSideRail>(find.byType(HiveSideRail)).expanded,
        isTrue,
      );
    });

    testWidgets('renders collapsed when the saved value is false', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(desktopSize);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final deps = buildPopulatedDeps(withActiveRuns: false);
      final expandedStore = _FakeExpandedStore()..expanded = false;
      await tester.pumpWidget(
        _mountShellApp(
          workspaceRepo: deps.workspaceRepo,
          runsRepo: deps.runsRepo,
          pinStore: deps.pinStore,
          expandedStore: expandedStore,
          fixedNow: fixedNow,
        ),
      );
      await pumpShell(tester);

      expect(find.bySemanticsLabel('Expand navigation rail'), findsOneWidget);
      expect(find.bySemanticsLabel('Collapse navigation rail'), findsNothing);
      expect(
        tester.widget<HiveSideRail>(find.byType(HiveSideRail)).expanded,
        isFalse,
      );
    });

    testWidgets('toggling the chevron persists the choice', (tester) async {
      await tester.binding.setSurfaceSize(desktopSize);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final deps = buildPopulatedDeps(withActiveRuns: false);
      final expandedStore = _FakeExpandedStore();
      await tester.pumpWidget(
        _mountShellApp(
          workspaceRepo: deps.workspaceRepo,
          runsRepo: deps.runsRepo,
          pinStore: deps.pinStore,
          expandedStore: expandedStore,
          fixedNow: fixedNow,
        ),
      );
      await pumpShell(tester);

      await tester.tap(find.bySemanticsLabel('Collapse navigation rail'));
      await pumpShell(tester);

      expect(expandedStore.saved, <bool>[false]);
      expect(find.bySemanticsLabel('Expand navigation rail'), findsOneWidget);
      expect(
        tester.widget<HiveSideRail>(find.byType(HiveSideRail)).expanded,
        isFalse,
      );
    });
  });

  group('AppShell footer Settings', () {
    testWidgets('places Settings in pinned footer outside the scroll view', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(desktopSize);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final deps = buildPopulatedDeps(withActiveRuns: false);
      await tester.pumpWidget(
        _mountShellApp(
          workspaceRepo: deps.workspaceRepo,
          runsRepo: deps.runsRepo,
          pinStore: deps.pinStore,
          fixedNow: fixedNow,
        ),
      );
      await pumpShell(tester);

      final l10n = AppLocalizations.of(tester.element(find.byType(AppShell)))!;
      final railFinder = find.byType(HiveSideRail);
      final railScrollFinder = find.descendant(
        of: railFinder,
        matching: find.byType(SingleChildScrollView),
      );
      expect(
        find.descendant(
          of: railScrollFinder,
          matching: find.bySemanticsLabel(l10n.navSettings),
        ),
        findsNothing,
      );

      final rail = tester.widget<HiveSideRail>(railFinder);
      expect(rail.destinations.map((d) => d.label).toList(), <String>[
        l10n.navOverview,
        l10n.navNewChat,
        l10n.navWorkflows,
        l10n.navRuns,
        l10n.navPauses,
        l10n.navAgents,
        l10n.navHarnesses,
      ]);
      expect(rail.section?.label, l10n.navWorkspaces);
      expect(rail.footerDestinations, hasLength(1));
      final footer = rail.footerDestinations.single;
      expect(footer.label, l10n.navSettings);
      expect(footer.badgeCount, isNull);
      expect(footer.semanticLabel, isNull);

      final workspacesRect = tester.getRect(
        find.descendant(
          of: railFinder,
          matching: find.bySemanticsLabel(l10n.navWorkspaces),
        ),
      );
      final settingsRect = tester.getRect(
        find.descendant(
          of: railFinder,
          matching: find.bySemanticsLabel(l10n.navSettings),
        ),
      );
      expect(settingsRect.top, greaterThan(workspacesRect.bottom));
    });

    testWidgets('tapping footer Settings navigates to /settings', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(desktopSize);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final deps = buildPopulatedDeps(withActiveRuns: false);
      final recordedRoutes = <String>[];
      await tester.pumpWidget(
        _mountShellApp(
          workspaceRepo: deps.workspaceRepo,
          runsRepo: deps.runsRepo,
          pinStore: deps.pinStore,
          fixedNow: fixedNow,
          onRoute: recordedRoutes.add,
        ),
      );
      await pumpShell(tester);

      final l10n = AppLocalizations.of(tester.element(find.byType(AppShell)))!;
      await tester.tap(
        find.descendant(
          of: find.byType(HiveSideRail),
          matching: find.bySemanticsLabel(l10n.navSettings),
        ),
      );
      await tester.pumpAndSettle();

      expect(recordedRoutes, contains('/settings'));
      expect(recordedRoutes.last, '/settings');
    });

    testWidgets('highlights Settings on /settings and sub-routes only', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(desktopSize);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final deps = buildPopulatedDeps(withActiveRuns: false);
      await tester.pumpWidget(
        _mountShellApp(
          workspaceRepo: deps.workspaceRepo,
          runsRepo: deps.runsRepo,
          pinStore: deps.pinStore,
          fixedNow: fixedNow,
          initialLocation: '/settings',
        ),
      );
      await pumpShell(tester);

      final l10n = AppLocalizations.of(tester.element(find.byType(AppShell)))!;
      expect(
        tester.widget<HiveSideRail>(find.byType(HiveSideRail)).selectedIndex,
        7,
      );
      final settingsItem = tester.widget<HiveRailItem>(
        find.byWidgetPredicate(
          (w) => w is HiveRailItem && w.label == l10n.navSettings,
        ),
      );
      expect(settingsItem.selected, isTrue);
      final otherSelected = tester.widgetList<HiveRailItem>(
        find.byWidgetPredicate(
          (w) => w is HiveRailItem && w.label != l10n.navSettings && w.selected,
        ),
      );
      expect(otherSelected, isEmpty);

      // Sub-route /settings/general also selects Settings.
      await tester.pumpWidget(
        _mountShellApp(
          workspaceRepo: deps.workspaceRepo,
          runsRepo: deps.runsRepo,
          pinStore: deps.pinStore,
          fixedNow: fixedNow,
          initialLocation: '/settings/general',
        ),
      );
      await pumpShell(tester);
      expect(
        tester.widget<HiveSideRail>(find.byType(HiveSideRail)).selectedIndex,
        7,
      );

      // /settingsx must NOT match /settings.
      await tester.pumpWidget(
        _mountShellApp(
          workspaceRepo: deps.workspaceRepo,
          runsRepo: deps.runsRepo,
          pinStore: deps.pinStore,
          fixedNow: fixedNow,
          initialLocation: '/settingsx',
        ),
      );
      await pumpShell(tester);
      expect(
        tester.widget<HiveSideRail>(find.byType(HiveSideRail)).selectedIndex,
        isNull,
      );
    });

    testWidgets(
      'short viewport 1280x480 keeps header and footer pinned while scrolling',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 480));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final deps = buildPopulatedDeps(withActiveRuns: false);
        await tester.pumpWidget(
          _mountShellApp(
            workspaceRepo: deps.workspaceRepo,
            runsRepo: deps.runsRepo,
            pinStore: deps.pinStore,
            fixedNow: fixedNow,
          ),
        );
        await pumpShell(tester);

        final l10n = AppLocalizations.of(
          tester.element(find.byType(AppShell)),
        )!;
        final railFinder = find.byType(HiveSideRail);
        final markFinder = find.descendant(
          of: railFinder,
          matching: find.byType(HiveHexMark),
        );
        final toggleFinder = find.bySemanticsLabel(l10n.railCollapseTooltip);
        final settingsFinder = find.descendant(
          of: railFinder,
          matching: find.bySemanticsLabel(l10n.navSettings),
        );
        final overviewFinder = find.descendant(
          of: railFinder,
          matching: find.bySemanticsLabel(l10n.navOverview),
        );

        final markBefore = tester.getRect(markFinder);
        final toggleBefore = tester.getRect(toggleFinder);
        final settingsBefore = tester.getRect(settingsFinder);
        final overviewBefore = tester.getRect(overviewFinder);

        await tester.drag(
          find
              .descendant(
                of: railFinder,
                matching: find.byType(SingleChildScrollView),
              )
              .first,
          const Offset(0, -200),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(tester.getRect(markFinder), markBefore);
        expect(tester.getRect(toggleFinder), toggleBefore);
        expect(tester.getRect(settingsFinder), settingsBefore);
        expect(settingsBefore.bottom, lessThanOrEqualTo(480));
        expect(
          tester.getRect(overviewFinder).top,
          lessThan(overviewBefore.top),
        );
      },
    );

    testWidgets('Workspaces flyout and pinned panel do not block Settings', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(desktopSize);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final deps = buildPopulatedDeps();
      final recordedRoutes = <String>[];
      await tester.pumpWidget(
        _mountShellApp(
          workspaceRepo: deps.workspaceRepo,
          runsRepo: deps.runsRepo,
          pinStore: deps.pinStore,
          fixedNow: fixedNow,
          onRoute: recordedRoutes.add,
        ),
      );
      await pumpShell(tester);

      final l10n = AppLocalizations.of(tester.element(find.byType(AppShell)))!;
      final settingsFinder = find.descendant(
        of: find.byType(HiveSideRail),
        matching: find.bySemanticsLabel(l10n.navSettings),
      );

      // Unpinned flyout open -> tap Settings.
      await tester.tap(find.bySemanticsLabel('Workspaces, 3 active runs'));
      await pumpShell(tester);
      expect(find.byType(SideRailTree), findsOneWidget);

      await tester.tap(settingsFinder);
      await pumpShell(tester);
      if (recordedRoutes.last != '/settings') {
        await tester.tap(settingsFinder);
        await pumpShell(tester);
      }
      expect(recordedRoutes.last, '/settings');

      // Pinned panel open -> tap Settings navigates to /settings.
      await tester.tap(find.bySemanticsLabel('Workspaces, 3 active runs'));
      await pumpShell(tester);
      await tester.tap(find.bySemanticsLabel('Pin panel'));
      await pumpShell(tester);
      expect(find.byType(SideRailTree), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(HiveSideRail),
          matching: find.bySemanticsLabel(l10n.navOverview),
        ),
      );
      await pumpShell(tester);
      expect(recordedRoutes.last, '/overview');

      await tester.tap(settingsFinder);
      await pumpShell(tester);
      expect(recordedRoutes.last, '/settings');
    });

    testWidgets('toggles rail from top header via keyboard', (tester) async {
      await tester.binding.setSurfaceSize(desktopSize);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final deps = buildPopulatedDeps(withActiveRuns: false);
      final expandedStore = _FakeExpandedStore();
      await tester.pumpWidget(
        _mountShellApp(
          workspaceRepo: deps.workspaceRepo,
          runsRepo: deps.runsRepo,
          pinStore: deps.pinStore,
          expandedStore: expandedStore,
          fixedNow: fixedNow,
        ),
      );
      await pumpShell(tester);

      final l10n = AppLocalizations.of(tester.element(find.byType(AppShell)))!;
      final toggleFinder = find.bySemanticsLabel(l10n.railCollapseTooltip);
      final overviewFinder = find.descendant(
        of: find.byType(HiveSideRail),
        matching: find.bySemanticsLabel(l10n.navOverview),
      );
      expect(
        tester.getRect(toggleFinder).bottom,
        lessThanOrEqualTo(tester.getRect(overviewFinder).top),
      );

      final toggleButton = tester.widget<HiveIconButton>(
        find.ancestor(of: toggleFinder, matching: find.byType(HiveIconButton)),
      );
      toggleButton.focusNode!.requestFocus();
      await tester.pump();
      expect(toggleButton.focusNode!.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await pumpShell(tester);

      expect(expandedStore.saved, <bool>[false]);
      expect(find.bySemanticsLabel(l10n.railExpandTooltip), findsOneWidget);
    });

    for (final spec in const <({Size size, double textScale})>[
      (size: Size(1280, 800), textScale: 1.0),
      (size: Size(1024, 720), textScale: 1.0),
      (size: Size(1024, 720), textScale: 1.5),
    ]) {
      testWidgets(
        'Chats rail section and items are visible inside ${spec.size} '
        '(${spec.textScale}x)',
        (tester) async {
          await tester.binding.setSurfaceSize(spec.size);
          addTearDown(() => tester.binding.setSurfaceSize(null));

          final deps = buildPopulatedDeps(withActiveRuns: false);
          deps.pinStore.pinned = true;
          final chatRepo = FakeChatRepository(
            initialChats: <Chat>[
              Chat(
                id: 'c1',
                title: 'Chat One',
                workspaceId: 'ws-1',
                targetKind: ChatTargetKind.primaryCheckout,
                targetPath: '/repos/hive-core',
                harnessId: HarnessId.claudeCode,
                fullPermissions: false,
                latestTurnStatus: ChatTurnStatus.running,
                createdAt: fixedNow,
                updatedAt: fixedNow,
                lastUsedAt: fixedNow,
              ),
              Chat(
                id: 'c2',
                title: 'Chat Two',
                workspaceId: 'ws-1',
                targetKind: ChatTargetKind.primaryCheckout,
                targetPath: '/repos/hive-core',
                harnessId: HarnessId.claudeCode,
                fullPermissions: false,
                createdAt: fixedNow,
                updatedAt: fixedNow,
                lastUsedAt: fixedNow,
              ),
              Chat(
                id: 'c3',
                title: 'Chat Three',
                workspaceId: 'ws-1',
                targetKind: ChatTargetKind.primaryCheckout,
                targetPath: '/repos/hive-core',
                harnessId: HarnessId.claudeCode,
                fullPermissions: false,
                createdAt: fixedNow,
                updatedAt: fixedNow,
                lastUsedAt: fixedNow,
              ),
            ],
          );
          addTearDown(chatRepo.dispose);

          await tester.pumpWidget(
            _mountShellApp(
              workspaceRepo: deps.workspaceRepo,
              runsRepo: deps.runsRepo,
              pinStore: deps.pinStore,
              expandedStore: _FakeExpandedStore()..expanded = true,
              chatRepo: chatRepo,
              textScale: spec.textScale,
              fixedNow: fixedNow,
            ),
          );
          await pumpShell(tester);

          final itemFinder = find.byKey(
            const ValueKey<String>('chat_rail_item_c1'),
          );
          expect(
            find.byKey(const Key('chats_rail_workspace_filter')),
            findsNothing,
          );
          expect(itemFinder, findsOneWidget);
          expect(
            tester.getRect(itemFinder).bottom,
            lessThanOrEqualTo(spec.size.height),
          );

          final renameFinder = find.byKey(
            const ValueKey<String>('chat_rail_rename_c1'),
          );
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          addTearDown(mouse.removePointer);
          await mouse.addPointer(location: tester.getCenter(renameFinder));
          await tester.pump();
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('AppShell has no WorkspaceSwitcherBar and collapsed rail hides '
        'chats_rail_section', (tester) async {
      final deps = buildPopulatedDeps(withActiveRuns: false);
      final expandedStore = _FakeExpandedStore()..expanded = false;

      await tester.pumpWidget(
        _mountShellApp(
          workspaceRepo: deps.workspaceRepo,
          runsRepo: deps.runsRepo,
          pinStore: deps.pinStore,
          expandedStore: expandedStore,
          fixedNow: fixedNow,
        ),
      );
      await pumpShell(tester);

      expect(find.byKey(const Key('workspace_switcher_select')), findsNothing);
      expect(find.byKey(const Key('workspace_manage_button')), findsNothing);
      expect(find.byKey(const Key('chats_rail_section')), findsNothing);
    });
  });
}
