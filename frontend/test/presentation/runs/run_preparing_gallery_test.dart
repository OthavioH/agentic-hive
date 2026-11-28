import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/core/backend/backend_web_socket_session.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/pauses/pause_providers.dart';
import 'package:agentic_hive_frontend/data/runs/run_providers.dart';
import 'package:agentic_hive_frontend/data/workflows/workflow_providers.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_providers.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_settings_providers.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_tree_changes_providers.dart';
import 'package:agentic_hive_frontend/domain/pauses/pause_event.dart';
import 'package:agentic_hive_frontend/domain/pauses/pause_repository.dart';
import 'package:agentic_hive_frontend/domain/runs/run_repository.dart';
import 'package:agentic_hive_frontend/domain/workflows/workflow_deletion_update.dart';
import 'package:agentic_hive_frontend/domain/workflows/workflow_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_selection_store.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_tree_changes_source.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/runs/pages/run_detail_page.dart';
import 'package:agentic_hive_frontend/presentation/runs/pages/runs_page.dart';
import 'package:agentic_hive_frontend/presentation/runs/widgets/start_run_dialog.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/side_rail_tree_controller.dart';
import 'package:agentic_hive_frontend/presentation/workspace/widgets/side_rail_tree.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../workspace/fake_workspace_repository.dart';
import '../workspace/fake_workspace_settings_repository.dart';

const String _captureDir = String.fromEnvironment('HIVE_CAPTURE_DIR');
final DateTime _baseTime = DateTime.utc(2026, 11, 21, 10);

Future<void> _loadFonts() async {
  const fonts = <String, String>{
    'BricolageGrotesque':
        'assets/fonts/bricolage_grotesque/BricolageGrotesque-Variable.ttf',
    'Geist': 'assets/fonts/geist/Geist-Variable.ttf',
    'GeistMono': 'assets/fonts/geist_mono/GeistMono-Variable.ttf',
  };
  for (final entry in fonts.entries) {
    final candidates = <String>[
      'design_system/${entry.value}',
      '../design_system/${entry.value}',
    ];
    for (final path in candidates) {
      final file = File(path);
      if (!file.existsSync()) continue;
      final bytes = await file.readAsBytes();
      final loader = FontLoader('packages/design_system/${entry.key}')
        ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
      await loader.load();
      break;
    }
  }
}

final class _FakeSelectionStore implements WorkspaceSelectionStore {
  String? savedId = 'ws-1';

  @override
  Future<String?> load() async => savedId;

  @override
  Future<void> save(String? workspaceId) async {
    savedId = workspaceId;
  }
}

final class _NoChangesSource implements WorkspaceTreeChangesSource {
  @override
  Stream<WorkspaceTreeChange> get changes =>
      const Stream<WorkspaceTreeChange>.empty();
}

final class _FakePauseRepo implements PauseRepository {
  @override
  Future<Result<List<Pause>>> listPendingPauses() async =>
      const Success(<Pause>[]);

  @override
  Future<Result<Pause>> answerPause(
    String id,
    AnswerPauseRequest request,
  ) async => const FailureResult(NotFoundFailure('unused'));

  @override
  Stream<PauseEvent> watchPauseEvents() => const Stream<PauseEvent>.empty();

  @override
  Stream<int> watchPendingPausesCount() => Stream<int>.value(0);
}

final class _FakeWorkflowRepository implements WorkflowRepository {
  @override
  Future<Result<List<WorkflowSummary>>> listWorkflows({
    DefinitionScope scope = const GlobalScope(),
  }) async => Success(<WorkflowSummary>[
    WorkflowSummary(
      id: 'wf-1',
      name: 'Release Build',
      nodeCount: 2,
      edgeCount: 1,
      hasValidationErrors: false,
      updatedAt: _baseTime,
    ),
  ]);

  @override
  Future<Result<WorkflowResponse>> getWorkflow(
    String id, {
    DefinitionScope scope = const GlobalScope(),
  }) async => const FailureResult(NotFoundFailure('unused'));

  @override
  Future<Result<WorkflowResponse>> createWorkflow(
    CreateWorkflowRequest request,
  ) async => const FailureResult(NotFoundFailure('unused'));

  @override
  Future<Result<WorkflowResponse>> updateWorkflow(
    String id,
    UpdateWorkflowRequest request, {
    DefinitionScope scope = const GlobalScope(),
  }) async => const FailureResult(NotFoundFailure('unused'));

  @override
  Future<Result<WorkflowResponse>> duplicateWorkflow(
    String id, {
    String? name,
    DefinitionScope scope = const GlobalScope(),
  }) async => const FailureResult(NotFoundFailure('unused'));

  @override
  Stream<WorkflowDeletionUpdate> deleteWorkflow(
    String id, {
    DefinitionScope scope = const GlobalScope(),
    String? revision,
    bool force = false,
  }) => const Stream<WorkflowDeletionUpdate>.empty();

  @override
  Future<Result<WorkflowValidationResult>> validateWorkflow(
    Workflow workflow,
  ) async => const Success(WorkflowValidationResult(isValid: true));
}

final class _FakeWsSession implements BackendWebSocketSession {
  final StreamController<WsEnvelope> _messages =
      StreamController<WsEnvelope>.broadcast();
  final Completer<void> _done = Completer<void>();

  @override
  ServerHelloPayload get serverHello => const ServerHelloPayload(
    protocolVersion: wsProtocolVersion,
    serverVersion: '0.1.0',
  );

  @override
  Stream<WsEnvelope> get messages => _messages.stream;

  @override
  Future<void> get done => _done.future;

  @override
  bool get isClosed => false;

  @override
  Future<Result<void>> send(WsEnvelope envelope) async => const Success(null);

  @override
  Future<void> close([int? code, String? reason]) async {
    if (!_done.isCompleted) _done.complete();
    await _messages.close();
  }
}

final class _GalleryRunRepository implements RunRepository {
  new({
    this.run,
    this.events = const <RunEvent>[],
    this.summaries = const <RunSummary>[],
  });

  final Run? run;
  final List<RunEvent> events;
  final List<RunSummary> summaries;

  @override
  Future<Result<RunsListResponse>> listRuns({
    RunStatus? status,
    String? workflowId,
    String? workspaceId,
    int? limit,
    int? offset,
  }) async =>
      Success(RunsListResponse(items: summaries, total: summaries.length));

  @override
  Future<Result<Run>> getRun(String id) async => run != null
      ? Success(run!)
      : const FailureResult(NotFoundFailure('unused'));

  @override
  Future<Result<RunEventsResponse>> getRunEvents(
    String id, {
    int? afterSequence,
    int? limit,
  }) async => Success(
    RunEventsResponse(
      items: events,
      lastSequence: events.isEmpty ? 0 : events.last.sequence,
    ),
  );

  @override
  Future<Result<List<Checkpoint>>> getRunCheckpoints(String id) async =>
      const Success(<Checkpoint>[]);

  @override
  Future<Result<Run>> startRun(StartRunRequest request) async => run != null
      ? Success(run!)
      : const FailureResult(NotFoundFailure('unused'));

  @override
  Future<Result<Run>> cancelRun(String id) async =>
      Success(run!.copyWith(status: RunStatus.cancelling));

  @override
  Future<Result<Run>> resumeRun(String id) async =>
      const FailureResult(NotFoundFailure('unused'));

  @override
  Future<Result<RunNodeLogsResponse>> getNodeLogs(
    String id,
    String nodeId, {
    int? attempt,
    int? tail,
  }) async => const FailureResult(NotFoundFailure('unused'));

  @override
  Future<Result<void>> deleteRun(String id) async => const Success(null);
}

Run _makeRun({
  required RunStatus status,
  String? errorMessage,
  String? worktreePath = '/projects/hive/.worktrees/wt-feature-288',
}) => Run(
  id: 'run-prep',
  workflowId: 'wf-1',
  workflowName: 'Release Build',
  workflowDefinition: Workflow(
    id: 'wf-1',
    name: 'Release Build',
    nodes: const <WorkflowNode>[
      WorkflowNode(
        id: 'n1',
        type: NodeTypeId.claudeCode,
        label: 'Implement',
        position: WorkflowPosition(x: 0, y: 0),
      ),
    ],
    edges: const <WorkflowEdge>[],
    createdAt: _baseTime,
    updatedAt: _baseTime,
  ),
  workspaceRoot: '/projects/hive',
  workspaceId: 'ws-1',
  isolationMode: WorkspaceIsolationMode.worktree,
  worktreePath: worktreePath,
  worktreeBranch: 'feature/preparing-state',
  status: status,
  errorMessage: errorMessage,
  startedAt: _baseTime,
);

RunEvent _makeEvent(String id, int sequence, RunEventType type) => RunEvent(
  id: id,
  runId: 'run-prep',
  sequence: sequence,
  type: type,
  createdAt: _baseTime.add(Duration(seconds: sequence)),
);

Future<void> _saveCapture(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String id,
  String themeName,
  Size size,
) async {
  expect(tester.takeException(), isNull);
  Directory(_captureDir).createSync(recursive: true);
  final dims = '${size.width.toInt()}x${size.height.toInt()}';
  final outPath = p.join(_captureDir, '${id}_${themeName}_$dims.png');
  await tester.runAsync(() async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    File(outPath).writeAsBytesSync(byteData!.buffer.asUint8List());
  });
  expect(File(outPath).existsSync(), isTrue);
}

Future<void> _captureRunDetail(
  WidgetTester tester, {
  required String id,
  required String themeName,
  required ThemeData theme,
  required Size size,
  required _GalleryRunRepository repo,
  double textScale = 1.0,
}) async {
  final handle = tester.ensureSemantics();
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(const SizedBox.shrink());
  final ws = _FakeWsSession();
  addTearDown(ws.close);
  final clockNow = DateTime.utc(2026, 11, 21, 10, 1, 5);
  final boundaryKey = GlobalKey();

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        runRepositoryProvider.overrideWithValue(repo),
        sideRailTreeClockProvider.overrideWithValue(() => clockNow),
        backendWebSocketSessionProvider.overrideWithValue(ws),
        backendWsMessagesProvider.overrideWith((_) => ws.messages),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: true,
          ),
          child: RepaintBoundary(key: boundaryKey, child: child),
        ),
        home: const Scaffold(body: RunDetailPage(runId: 'run-prep')),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();

  await _saveCapture(tester, boundaryKey, id, themeName, size);
  handle.dispose();
}

void main() {
  if (_captureDir.isEmpty) {
    test(
      'capture skipped without HIVE_CAPTURE_DIR',
      () {},
      skip: 'set --dart-define=HIVE_CAPTURE_DIR=<dir>',
    );
    return;
  }

  setUpAll(_loadFonts);

  setUp(() {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
  });

  final themes = <String, ThemeData>{
    'dark': HiveTheme.dark(),
    'light': HiveTheme.light(),
  };
  const sizes = <Size>[Size(1280, 720), Size(1440, 900)];

  for (final themeEntry in themes.entries) {
    final themeName = themeEntry.key;
    final theme = themeEntry.value;

    for (final size in sizes) {
      final dims = '${size.width.toInt()}x${size.height.toInt()}';

      testWidgets('capture detail-preparing ($themeName $dims)', (
        tester,
      ) async {
        await _captureRunDetail(
          tester,
          id: 'detail-preparing',
          themeName: themeName,
          theme: theme,
          size: size,
          repo: _GalleryRunRepository(
            run: _makeRun(status: RunStatus.preparing),
            events: <RunEvent>[_makeEvent('e1', 1, RunEventType.runPreparing)],
          ),
        );
      });

      testWidgets('capture detail-cancelling ($themeName $dims)', (
        tester,
      ) async {
        await _captureRunDetail(
          tester,
          id: 'detail-cancelling',
          themeName: themeName,
          theme: theme,
          size: size,
          repo: _GalleryRunRepository(
            run: _makeRun(status: RunStatus.cancelling),
            events: <RunEvent>[_makeEvent('e1', 1, RunEventType.runPreparing)],
          ),
        );
      });

      testWidgets('capture detail-prep-failed ($themeName $dims)', (
        tester,
      ) async {
        await _captureRunDetail(
          tester,
          id: 'detail-prep-failed',
          themeName: themeName,
          theme: theme,
          size: size,
          repo: _GalleryRunRepository(
            run: _makeRun(
              status: RunStatus.failed,
              errorMessage:
                  "fatal: a branch named 'feature/288' already exists",
            ),
            events: <RunEvent>[
              _makeEvent('e1', 1, RunEventType.runPreparing),
              _makeEvent('e2', 2, RunEventType.runFailed),
            ],
          ),
        );
      });

      testWidgets('capture detail-prep-restart ($themeName $dims)', (
        tester,
      ) async {
        await _captureRunDetail(
          tester,
          id: 'detail-prep-restart',
          themeName: themeName,
          theme: theme,
          size: size,
          repo: _GalleryRunRepository(
            run: _makeRun(
              status: RunStatus.failed,
              errorMessage:
                  'Worktree preparation interrupted by a backend restart.',
            ),
            events: <RunEvent>[
              _makeEvent('e1', 1, RunEventType.runPreparing),
              _makeEvent('e2', 2, RunEventType.runFailed),
            ],
          ),
        );
      });
    }

    testWidgets('capture detail-preparing-large ($themeName 1280x720)', (
      tester,
    ) async {
      await _captureRunDetail(
        tester,
        id: 'detail-preparing-large',
        themeName: themeName,
        theme: theme,
        size: sizes.first,
        textScale: 2,
        repo: _GalleryRunRepository(
          run: _makeRun(status: RunStatus.preparing),
          events: <RunEvent>[_makeEvent('e1', 1, RunEventType.runPreparing)],
        ),
      );
    });

    testWidgets('capture runs-list-preparing ($themeName 1280x720)', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      const size = Size(1280, 720);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(const SizedBox.shrink());
      final repo = _GalleryRunRepository(
        summaries: <RunSummary>[
          RunSummary(
            id: 'run-prep',
            workspaceId: 'ws-1',
            workflowId: 'wf-1',
            workflowName: 'Release Build',
            status: RunStatus.preparing,
            startedAt: _baseTime,
            checkpointCount: 0,
          ),
        ],
      );
      final workspaces = FakeWorkspaceRepository()
        ..workspaces = <Workspace>[
          Workspace(
            id: 'ws-1',
            name: 'Hive',
            rootPath: '/projects/hive',
            isGit: true,
            createdAt: _baseTime,
            updatedAt: _baseTime,
          ),
        ];
      final boundaryKey = GlobalKey();
      final router = GoRouter(
        initialLocation: '/runs',
        routes: <RouteBase>[
          GoRoute(
            path: '/runs',
            builder: (_, _) => const Scaffold(body: RunsPage()),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            runRepositoryProvider.overrideWithValue(repo),
            workflowRepositoryProvider.overrideWithValue(
              _FakeWorkflowRepository(),
            ),
            workspaceRepositoryProvider.overrideWithValue(workspaces),
            workspaceSelectionStoreProvider.overrideWithValue(
              _FakeSelectionStore(),
            ),
          ],
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: theme,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: RepaintBoundary(key: boundaryKey, child: child),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _saveCapture(
        tester,
        boundaryKey,
        'runs-list-preparing',
        themeName,
        size,
      );
      handle.dispose();
    });

    testWidgets('capture tree-preparing ($themeName 1280x720)', (tester) async {
      final handle = tester.ensureSemantics();
      const size = Size(1280, 720);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(const SizedBox.shrink());
      final workspaces = FakeWorkspaceRepository()
        ..workspaces = <Workspace>[
          Workspace(
            id: 'ws-1',
            name: 'Hive',
            rootPath: '/projects/hive',
            isGit: true,
            createdAt: _baseTime,
            updatedAt: _baseTime,
          ),
        ]
        ..worktreesByWorkspaceId['ws-1'] = <Worktree>[
          const Worktree(
            id: 'primary',
            name: 'primary',
            path: '/projects/hive',
            branch: 'main',
            isPrimary: true,
            hasUncommittedChanges: false,
          ),
          const Worktree(
            id: 'wt-prep',
            name: 'wt-prep',
            path: '/projects/hive/.worktrees/wt-prep',
            branch: 'feature/288',
            isPrimary: false,
            hasUncommittedChanges: false,
            isPreparing: true,
          ),
        ];
      final boundaryKey = GlobalKey();
      final router = GoRouter(
        initialLocation: '/',
        routes: <RouteBase>[
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
              body: Builder(
                builder: (context) => SizedBox(
                  width: context.hiveSpacing.space8 * 10,
                  child: const SideRailTree(currentLocation: '/'),
                ),
              ),
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workspaceRepositoryProvider.overrideWithValue(workspaces),
            workspaceSelectionStoreProvider.overrideWithValue(
              _FakeSelectionStore(),
            ),
            runRepositoryProvider.overrideWithValue(_GalleryRunRepository()),
            pauseRepositoryProvider.overrideWithValue(_FakePauseRepo()),
            workspaceTreeChangesSourceProvider.overrideWithValue(
              _NoChangesSource(),
            ),
            sideRailTreeClockProvider.overrideWithValue(() => _baseTime),
          ],
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: theme,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: RepaintBoundary(key: boundaryKey, child: child),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _saveCapture(
        tester,
        boundaryKey,
        'tree-preparing',
        themeName,
        size,
      );
      handle.dispose();
    });

    testWidgets('capture dialog-submit-to-detail ($themeName 1280x720)', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      const size = Size(1280, 720);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(const SizedBox.shrink());
      final ws = _FakeWsSession();
      addTearDown(ws.close);
      final repo = _GalleryRunRepository(
        run: _makeRun(status: RunStatus.preparing),
        events: <RunEvent>[_makeEvent('e1', 1, RunEventType.runPreparing)],
      );
      final workspaces = FakeWorkspaceRepository()
        ..workspaces = <Workspace>[
          Workspace(
            id: 'ws-1',
            name: 'Hive',
            rootPath: '/projects/hive',
            isGit: true,
            createdAt: _baseTime,
            updatedAt: _baseTime,
          ),
        ];
      final boundaryKey = GlobalKey();
      final router = GoRouter(
        initialLocation: '/runs',
        routes: <RouteBase>[
          GoRoute(
            path: '/runs',
            builder: (_, _) => const Scaffold(body: RunsPage()),
          ),
          GoRoute(
            path: '/runs/:id',
            builder: (_, state) => Scaffold(
              body: RunDetailPage(runId: state.pathParameters['id']!),
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            runRepositoryProvider.overrideWithValue(repo),
            workflowRepositoryProvider.overrideWithValue(
              _FakeWorkflowRepository(),
            ),
            workspaceRepositoryProvider.overrideWithValue(workspaces),
            workspaceSelectionStoreProvider.overrideWithValue(
              _FakeSelectionStore(),
            ),
            workspaceSettingsRepositoryProvider.overrideWithValue(
              FakeWorkspaceSettingsRepository(),
            ),
            sideRailTreeClockProvider.overrideWithValue(
              () => DateTime.utc(2026, 11, 21, 10, 0, 1),
            ),
            backendWebSocketSessionProvider.overrideWithValue(ws),
            backendWsMessagesProvider.overrideWith((_) => ws.messages),
          ],
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: theme,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: RepaintBoundary(key: boundaryKey, child: child),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('runs_new_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('start_run_confirm_button')));
      await tester.pumpAndSettle();

      expect(find.byType(StartRunDialog), findsNothing);
      expect(
        find.byKey(const Key('run_detail_preparing_body')),
        findsOneWidget,
      );

      await _saveCapture(
        tester,
        boundaryKey,
        'dialog-submit-to-detail',
        themeName,
        size,
      );
      handle.dispose();
    });
  }
}
