@Tags(<String>['skip_very_good_optimization'])
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/harnesses/usage_limits_repository_impl.dart';
import 'package:agentic_hive_frontend/data/overview/overview_providers.dart';
import 'package:agentic_hive_frontend/data/pauses/pause_providers.dart';
import 'package:agentic_hive_frontend/data/runs/run_providers.dart';
import 'package:agentic_hive_frontend/data/workflows/workflow_providers.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_providers.dart';
import 'package:agentic_hive_frontend/domain/runs/run_repository.dart';
import 'package:agentic_hive_frontend/domain/workflows/workflow_deletion_update.dart';
import 'package:agentic_hive_frontend/domain/workflows/workflow_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_selection_store.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/overview/controllers/overview_controller.dart';
import 'package:agentic_hive_frontend/presentation/overview/pages/overview_page.dart';
import 'package:agentic_hive_frontend/presentation/runs/pages/run_detail_page.dart';
import 'package:agentic_hive_frontend/presentation/runs/pages/runs_page.dart';
import 'package:agentic_hive_frontend/presentation/workflows/node_visuals.dart';
import 'package:agentic_hive_frontend/presentation/workflows/pages/workflow_editor_page.dart';
import 'package:agentic_hive_frontend/presentation/workflows/pages/workflows_page.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../overview/fake_overview_repository.dart';
import '../overview/fake_usage_limits_repository.dart';
import '../pauses/fake_pause_repository.dart';
import '../runs/fake_run_repository.dart';
import '../workflows/scripted_workflow_repository.dart';
import '../workspace/fake_workspace_repository.dart';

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

String _galleryPath(String name) {
  final inFrontend = Directory('test/presentation/shell').existsSync();
  final dir = inFrontend
      ? 'test/presentation/shell/gallery_shell_pages_styled'
      : 'frontend/test/presentation/shell/gallery_shell_pages_styled';
  Directory(dir).createSync(recursive: true);
  return '$dir/$name.png';
}

final _localNow = DateTime(2026, 11, 20, 9);

final class _FakeSelectionStore implements WorkspaceSelectionStore {
  @override
  Future<String?> load() async => 'ws-1';

  @override
  Future<void> save(String? workspaceId) async {}
}

final class _GalleryWorkflowRepository implements WorkflowRepository {
  final ScriptedWorkflowRepository _inner = ScriptedWorkflowRepository();
  Completer<void>? getGate;
  Failure? getFailure;

  @override
  Future<Result<List<WorkflowSummary>>> listWorkflows({
    DefinitionScope scope = const GlobalScope(),
  }) => _inner.listWorkflows(scope: scope);

  @override
  Future<Result<WorkflowResponse>> createWorkflow(
    CreateWorkflowRequest request,
  ) => _inner.createWorkflow(request);

  @override
  Future<Result<WorkflowResponse>> duplicateWorkflow(
    String id, {
    String? name,
    DefinitionScope scope = const GlobalScope(),
  }) => _inner.duplicateWorkflow(id, name: name, scope: scope);

  @override
  Stream<WorkflowDeletionUpdate> deleteWorkflow(
    String id, {
    DefinitionScope scope = const GlobalScope(),
    String? revision,
    bool force = false,
  }) =>
      _inner.deleteWorkflow(id, scope: scope, revision: revision, force: force);

  @override
  Future<Result<WorkflowResponse>> updateWorkflow(
    String id,
    UpdateWorkflowRequest request, {
    DefinitionScope scope = const GlobalScope(),
  }) => _inner.updateWorkflow(id, request, scope: scope);

  @override
  Future<Result<WorkflowValidationResult>> validateWorkflow(
    Workflow workflow,
  ) => _inner.validateWorkflow(workflow);

  @override
  Future<Result<WorkflowResponse>> getWorkflow(
    String id, {
    DefinitionScope scope = const GlobalScope(),
  }) async {
    if (getGate != null) {
      await getGate!.future;
    }
    if (getFailure case final failure?) {
      return FailureResult(failure);
    }
    return Success(
      WorkflowResponse(
        workflow: Workflow(
          id: id,
          name: 'Release Pipeline',
          nodes: const <WorkflowNode>[
            WorkflowNode(
              id: 'n1',
              type: 'command',
              label: 'Build',
              position: WorkflowPosition(x: 80, y: 80),
            ),
            WorkflowNode(
              id: 'n2',
              type: 'command',
              label: 'Test',
              position: WorkflowPosition(x: 340, y: 80),
            ),
          ],
          edges: const <WorkflowEdge>[
            WorkflowEdge(
              id: 'e1',
              sourceNodeId: 'n1',
              sourceOutput: 'onSuccess',
              targetNodeId: 'n2',
            ),
          ],
          createdAt: _localNow,
          updatedAt: _localNow,
        ),
        validation: const WorkflowValidationResult(isValid: true),
      ),
    );
  }
}

final class _GalleryRunRepository implements RunRepository {
  new({this.runs = const <RunSummary>[]});

  final FakeRunRepository _inner = FakeRunRepository();
  final List<RunSummary> runs;

  @override
  Future<Result<RunsListResponse>> listRuns({
    RunStatus? status,
    String? workflowId,
    String? workspaceId,
    int? limit,
    int? offset,
  }) async => Success(RunsListResponse(items: runs, total: runs.length));

  @override
  Future<Result<Run>> getRun(String id) => _inner.getRun(id);

  @override
  Future<Result<RunEventsResponse>> getRunEvents(
    String id, {
    int? afterSequence,
    int? limit,
  }) => _inner.getRunEvents(id, afterSequence: afterSequence, limit: limit);

  @override
  Future<Result<List<Checkpoint>>> getRunCheckpoints(String id) =>
      _inner.getRunCheckpoints(id);

  @override
  Future<Result<Run>> startRun(StartRunRequest request) =>
      _inner.startRun(request);

  @override
  Future<Result<Run>> cancelRun(String id) => _inner.cancelRun(id);

  @override
  Future<Result<Run>> resumeRun(String id) => _inner.resumeRun(id);

  @override
  Future<Result<RunNodeLogsResponse>> getNodeLogs(
    String id,
    String nodeId, {
    int? attempt,
    int? tail,
  }) => _inner.getNodeLogs(id, nodeId, attempt: attempt, tail: tail);

  @override
  Future<Result<void>> deleteRun(String id) => _inner.deleteRun(id);
}

List<Override> _workspaceOverrides() => <Override>[
  workspaceRepositoryProvider.overrideWithValue(
    FakeWorkspaceRepository(workspaces: <Workspace>[makeWorkspace()]),
  ),
  workspaceSelectionStoreProvider.overrideWithValue(_FakeSelectionStore()),
];

Future<void> _capture({
  required WidgetTester tester,
  required String name,
  required ThemeData theme,
  required Size size,
  required List<Override> overrides,
  required Widget page,
  Future<void> Function(WidgetTester)? drive,
  bool settle = true,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));

  final boundaryKey = GlobalKey();
  final colors = theme.extension<HiveColors>()!;

  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      retry: (_, _) => null,
      overrides: overrides,
      child: NodeVisualScope(
        registry: createNodeVisualRegistry(),
        child: MaterialApp(
          theme: theme,
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: RepaintBoundary(
            key: boundaryKey,
            child: Scaffold(backgroundColor: colors.background, body: page),
          ),
        ),
      ),
    ),
  );

  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(HiveMotionTokens.standard.medium);
  }

  if (drive != null) {
    await drive(tester);
    await tester.pumpAndSettle();
  }

  expect(tester.takeException(), isNull);

  final themeName = theme.brightness == Brightness.dark ? 'dark' : 'light';
  final dimensions = '${size.width.toInt()}x${size.height.toInt()}';
  await tester.runAsync(() async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    final bytes = byteData!.buffer.asUint8List();
    File(_galleryPath('${name}_${themeName}_$dimensions'))
        .writeAsBytesSync(bytes);
  });
}

List<WorkflowSummary> _seedWorkflows() => <WorkflowSummary>[
  WorkflowSummary(
    id: 'wf-1',
    name: 'Release Pipeline',
    description: 'Build, test, and publish artifacts.',
    nodeCount: 4,
    edgeCount: 3,
    hasValidationErrors: false,
    updatedAt: _localNow,
    revision: 'r1',
  ),
  WorkflowSummary(
    id: 'wf-2',
    name: 'Nightly Audit',
    nodeCount: 2,
    edgeCount: 1,
    hasValidationErrors: true,
    updatedAt: _localNow,
    revision: 'r2',
  ),
];

List<RunSummary> _seedRuns() => <RunSummary>[
  RunSummary(
    id: 'run-parent',
    workspaceId: 'ws-1',
    workflowId: 'wf-1',
    workflowName: 'Release Pipeline',
    status: RunStatus.running,
    startedAt: _localNow,
    checkpointCount: 2,
  ),
  RunSummary(
    id: 'run-child-1',
    workspaceId: 'ws-1',
    workflowId: 'wf-1',
    workflowName: 'Release Pipeline',
    parentRunId: 'run-parent',
    parentNodeId: 'fan-out',
    status: RunStatus.succeeded,
    startedAt: DateTime(2026, 11, 20, 9, 0, 5),
    finishedAt: DateTime(2026, 11, 20, 9, 0, 25),
    checkpointCount: 1,
  ),
  RunSummary(
    id: 'run-standalone',
    workspaceId: 'ws-1',
    workflowId: 'wf-2',
    workflowName: 'Nightly Audit',
    status: RunStatus.failed,
    startedAt: DateTime(2026, 11, 20, 8, 50),
    finishedAt: DateTime(2026, 11, 20, 8, 51),
    checkpointCount: 1,
  ),
];

void main() {
  setUpAll(_loadFonts);

  final themes = <ThemeData>[HiveTheme.dark(), HiveTheme.light()];

  for (final theme in themes) {
    final themeLabel = theme.brightness == Brightness.dark ? 'dark' : 'light';

    testWidgets('01_workflows_success ($themeLabel)', (tester) async {
      final repo = ScriptedWorkflowRepository()..items.addAll(_seedWorkflows());
      await _capture(
        tester: tester,
        name: '01_workflows_success',
        theme: theme,
        size: const Size(1280, 800),
        overrides: <Override>[
          workflowRepositoryProvider.overrideWithValue(repo),
          ..._workspaceOverrides(),
        ],
        page: const WorkflowsPage(),
      );
    });

    testWidgets('02_workflows_empty ($themeLabel)', (tester) async {
      final repo = ScriptedWorkflowRepository();
      await _capture(
        tester: tester,
        name: '02_workflows_empty',
        theme: theme,
        size: const Size(1280, 800),
        overrides: <Override>[
          workflowRepositoryProvider.overrideWithValue(repo),
          ..._workspaceOverrides(),
        ],
        page: const WorkflowsPage(),
      );
    });

    for (final size in const <Size>[Size(1280, 800), Size(800, 700)]) {
      final dims = '${size.width.toInt()}x${size.height.toInt()}';
      testWidgets('03_runs_success ($themeLabel $dims)', (tester) async {
        final runRepo = _GalleryRunRepository(runs: _seedRuns());
        final wfRepo = ScriptedWorkflowRepository()
          ..items.addAll(_seedWorkflows());
        await _capture(
          tester: tester,
          name: '03_runs_success',
          theme: theme,
          size: size,
          overrides: <Override>[
            runRepositoryProvider.overrideWithValue(runRepo),
            workflowRepositoryProvider.overrideWithValue(wfRepo),
            ..._workspaceOverrides(),
          ],
          page: const RunsPage(),
          drive: (tester) async {
            await tester.tap(
              find.byKey(const Key('run_children_toggle_run-parent')),
            );
          },
        );
      });

      testWidgets('04_runs_empty ($themeLabel $dims)', (tester) async {
        final runRepo = _GalleryRunRepository();
        final wfRepo = ScriptedWorkflowRepository();
        await _capture(
          tester: tester,
          name: '04_runs_empty',
          theme: theme,
          size: size,
          overrides: <Override>[
            runRepositoryProvider.overrideWithValue(runRepo),
            workflowRepositoryProvider.overrideWithValue(wfRepo),
            ..._workspaceOverrides(),
          ],
          page: const RunsPage(),
        );
      });
    }

    testWidgets('05_run_detail_success ($themeLabel)', (tester) async {
      final runRepo = _GalleryRunRepository();
      await _capture(
        tester: tester,
        name: '05_run_detail_success',
        theme: theme,
        size: const Size(1280, 800),
        overrides: <Override>[runRepositoryProvider.overrideWithValue(runRepo)],
        page: const RunDetailPage(runId: 'run-1'),
      );
    });

    testWidgets('06_workflow_editor_success ($themeLabel)', (tester) async {
      final wfRepo = _GalleryWorkflowRepository();
      await _capture(
        tester: tester,
        name: '06_workflow_editor_success',
        theme: theme,
        size: const Size(1280, 800),
        overrides: <Override>[
          workflowRepositoryProvider.overrideWithValue(wfRepo),
        ],
        page: const WorkflowEditorPage(workflowId: 'wf-1'),
      );
    });

    testWidgets('07_workflow_editor_loading ($themeLabel)', (tester) async {
      final gate = Completer<void>();
      final wfRepo = _GalleryWorkflowRepository()..getGate = gate;
      await _capture(
        tester: tester,
        name: '07_workflow_editor_loading',
        theme: theme,
        size: const Size(1280, 800),
        overrides: <Override>[
          workflowRepositoryProvider.overrideWithValue(wfRepo),
        ],
        page: const WorkflowEditorPage(workflowId: 'wf-1'),
        settle: false,
      );
      gate.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('08_workflow_editor_error ($themeLabel)', (tester) async {
      final wfRepo = _GalleryWorkflowRepository()
        ..getFailure = const NetworkFailure('offline');
      await _capture(
        tester: tester,
        name: '08_workflow_editor_error',
        theme: theme,
        size: const Size(1280, 800),
        overrides: <Override>[
          workflowRepositoryProvider.overrideWithValue(wfRepo),
        ],
        page: const WorkflowEditorPage(workflowId: 'wf-1'),
      );
    });

    for (final size in const <Size>[Size(1280, 800), Size(800, 700)]) {
      final dims = '${size.width.toInt()}x${size.height.toInt()}';
      testWidgets('09_overview_success ($themeLabel $dims)', (tester) async {
        final overviewRepo = FakeOverviewRepository();
        final pauseRepo = FakePauseRepository();
        final usageRepo = FakeUsageLimitsRepository();
        addTearDown(() async {
          await overviewRepo.dispose();
          await pauseRepo.dispose();
        });
        await _capture(
          tester: tester,
          name: '09_overview_success',
          theme: theme,
          size: size,
          overrides: <Override>[
            overviewRepositoryProvider.overrideWithValue(overviewRepo),
            pauseRepositoryProvider.overrideWithValue(pauseRepo),
            usageLimitsRepositoryProvider.overrideWithValue(usageRepo),
            overviewClockConfigProvider.overrideWithValue(
              OverviewClockConfig(now: () => _localNow),
            ),
          ],
          page: const OverviewPage(),
        );
      });
    }
  }
}
