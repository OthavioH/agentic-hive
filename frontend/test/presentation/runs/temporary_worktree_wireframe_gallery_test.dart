import 'dart:io';
import 'dart:ui' as ui;

import 'package:agentic_hive_frontend/core/attachments/attachment_input_source.dart';
import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/core/theme/app_theme_preference.dart';
import 'package:agentic_hive_frontend/core/theme/theme_preference_store.dart';
import 'package:agentic_hive_frontend/data/runs/run_providers.dart';
import 'package:agentic_hive_frontend/data/settings/settings_repository_impl.dart';
import 'package:agentic_hive_frontend/data/workflows/workflow_providers.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_providers.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_settings_providers.dart';
import 'package:agentic_hive_frontend/domain/runs/run_repository.dart';
import 'package:agentic_hive_frontend/domain/settings/settings_repository.dart';
import 'package:agentic_hive_frontend/domain/workflows/workflow_deletion_update.dart';
import 'package:agentic_hive_frontend/domain/workflows/workflow_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_selection_store.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/runs/pages/run_detail_page.dart';
import 'package:agentic_hive_frontend/presentation/runs/widgets/start_run_dialog.dart';
import 'package:agentic_hive_frontend/presentation/settings/pages/settings_page.dart';
import 'package:agentic_hive_frontend/presentation/workflows/node_visuals.dart';
import 'package:agentic_hive_frontend/presentation/workflows/widgets/node_config_forms/fan_out_config_form.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_attachment_input_source.dart';
import '../workspace/fake_workspace_repository.dart';
import '../workspace/fake_workspace_settings_repository.dart';

const String _captureDir = String.fromEnvironment('HIVE_CAPTURE_DIR');
const _boundaryKey = ValueKey<String>('gallery_boundary');

final _now = DateTime.utc(2026, 11, 25, 12);

final class _SettingsRepo implements SettingsRepository {
  new(this.removeOnFinish);

  final bool removeOnFinish;

  static const _app = AppSettings(
    effectiveAgentsDir: '/home/user/.agents/agents',
    defaultAgentsDir: '/home/user/.agents/agents',
  );

  @override
  Future<Result<AppSettings>> getSettings() async => const Success(_app);

  @override
  Future<Result<AppSettings>> updateSettings(
    UpdateSettingsRequest request,
  ) async => const Success(_app);

  @override
  Future<Result<ExecutionSettings>> getExecutionSettings() async => Success(
    ExecutionSettings(removeTemporaryWorktreesOnFinish: removeOnFinish),
  );

  @override
  Future<Result<ExecutionSettings>> updateExecutionSettings(
    ExecutionSettings settings,
  ) async => Success(settings);

  @override
  Stream<AppSettings> watchSettingsUpdates() => const Stream.empty();
}

final class _ThemeStore implements ThemePreferenceStore {
  @override
  Future<AppThemePreference> load() async => AppThemePreference.dark;

  @override
  Future<void> save(AppThemePreference preference) async {}
}

final class _SelectionStore implements WorkspaceSelectionStore {
  @override
  Future<String?> load() async => 'ws-1';

  @override
  Future<void> save(String? workspaceId) async {}
}

final class _WorkflowRepo implements WorkflowRepository {
  @override
  Future<Result<List<WorkflowSummary>>> listWorkflows({
    DefinitionScope scope = const GlobalScope(),
  }) async => Success(<WorkflowSummary>[
    WorkflowSummary(
      id: 'wf-1',
      name: 'Release Build',
      nodeCount: 1,
      edgeCount: 0,
      hasValidationErrors: false,
      updatedAt: _now,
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
  }) => const Stream.empty();

  @override
  Future<Result<WorkflowValidationResult>> validateWorkflow(
    Workflow workflow,
  ) async => const Success(WorkflowValidationResult(isValid: true));
}

final class _RunRepo implements RunRepository {
  new(this.run, this.events);

  final Run run;
  final List<RunEvent> events;

  @override
  Future<Result<RunsListResponse>> listRuns({
    RunStatus? status,
    String? workflowId,
    String? workspaceId,
    int? limit,
    int? offset,
  }) async => const Success(RunsListResponse(items: <RunSummary>[], total: 0));

  @override
  Future<Result<Run>> getRun(String id) async => Success(run);

  @override
  Future<Result<RunEventsResponse>> getRunEvents(
    String id, {
    int? afterSequence,
    int? limit,
  }) async =>
      Success(RunEventsResponse(items: events, lastSequence: events.length));

  @override
  Future<Result<List<Checkpoint>>> getRunCheckpoints(String id) async =>
      const Success(<Checkpoint>[]);

  @override
  Future<Result<RunNodeLogsResponse>> getNodeLogs(
    String id,
    String nodeId, {
    int? attempt,
    int? tail,
  }) async => Success(
    RunNodeLogsResponse(
      runId: id,
      nodeId: nodeId,
      attempt: attempt ?? 1,
      availableAttempts: const <int>[1],
    ),
  );

  @override
  Future<Result<Run>> startRun(StartRunRequest request) async => Success(run);

  @override
  Future<Result<Run>> cancelRun(String id) async => Success(run);

  @override
  Future<Result<Run>> resumeRun(String id) async => Success(run);

  @override
  Future<Result<void>> deleteRun(String id) async => const Success(null);
}

Future<void> _loadFonts() async {
  const fonts = <String, String>{
    'BricolageGrotesque':
        'assets/fonts/bricolage_grotesque/BricolageGrotesque-Variable.ttf',
    'Geist': 'assets/fonts/geist/Geist-Variable.ttf',
    'GeistMono': 'assets/fonts/geist_mono/GeistMono-Variable.ttf',
  };
  for (final entry in fonts.entries) {
    final bytes = await File('../design_system/${entry.value}').readAsBytes();
    final loader = FontLoader('packages/design_system/${entry.key}')
      ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    await loader.load();
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (_captureDir.isEmpty) return;
  Directory(_captureDir).createSync(recursive: true);
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_boundaryKey),
  );
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  });
  File(p.join(_captureDir, '$name.png')).writeAsBytesSync(bytes!);
}

Widget _app({
  required ThemeData theme,
  required double textScale,
  required Widget home,
}) => RepaintBoundary(
  key: _boundaryKey,
  child: NodeVisualScope(
    registry: createNodeVisualRegistry(),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(body: home),
    ),
  ),
);

void main() {
  setUpAll(_loadFonts);

  final themes = <String, ThemeData>{
    'light': HiveTheme.light(),
    'dark': HiveTheme.dark(),
  };

  final workflow = Workflow(
    id: 'wf-1',
    name: 'Release Build',
    nodes: const <WorkflowNode>[
      WorkflowNode(
        id: 'n1',
        type: NodeTypeId.claudeCode,
        label: 'Coder',
        position: WorkflowPosition(x: 40, y: 40),
      ),
    ],
    edges: const <WorkflowEdge>[],
    createdAt: _now,
    updatedAt: _now,
  );
  final sampleRun = Run(
    id: 'run-1',
    workflowId: 'wf-1',
    workflowName: 'Release Build',
    workflowDefinition: workflow,
    workspaceRoot: '/projects/hive',
    status: RunStatus.succeeded,
    startedAt: _now,
    finishedAt: DateTime.utc(2026, 11, 25, 12, 0, 5),
  );
  final sampleEvents = <RunEvent>[
    RunEvent(
      id: 'evt-removed',
      runId: 'run-1',
      sequence: 1,
      type: RunEventType.worktreeRemoved,
      createdAt: _now,
      payload: const <String, Object?>{
        'worktreePath': '/projects/hive/.worktrees/run-1',
        'worktreeBranch': 'hive/run-1',
      },
    ),
    RunEvent(
      id: 'evt-skipped',
      runId: 'run-1',
      sequence: 2,
      type: RunEventType.worktreeRemovalSkipped,
      createdAt: DateTime.utc(2026, 11, 25, 12, 0, 1),
      payload: const <String, Object?>{
        'worktreePath': '/projects/hive/.worktrees/run-2',
        'reason': 'uncommittedChanges',
      },
    ),
    RunEvent(
      id: 'evt-failed',
      runId: 'run-1',
      sequence: 3,
      type: RunEventType.worktreeRemovalSkipped,
      createdAt: DateTime.utc(2026, 11, 25, 12, 0, 2),
      payload: const <String, Object?>{
        'worktreePath': '/projects/hive/.worktrees/a-very-long-temporary-worktree-folder-name-for-a-fan-out-child-run-0042',
        'reason': 'removalFailed',
        'error': r'Access is denied: failed to remove C:\projects\hive\.worktrees\a-very-long-temporary-worktree-folder-name-for-a-fan-out-child-run-0042 (file locked by another process)',
      },
    ),
  ];

  // Large text is captured at the minimum viewport only.
  for (final (size, textScale) in const <(Size, double)>[
    (Size(1280, 800), 1),
    (Size(1920, 1080), 1),
    (Size(1280, 800), 2),
  ]) {
    for (final theme in themes.entries) {
      final suffix =
          '${textScale > 1 ? '_large-text' : ''}_'
          '${size.width.toInt()}x${size.height.toInt()}_${theme.key}';

      void useViewport(WidgetTester tester) {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
      }

      for (final removeOnFinish in const <bool>[false, true]) {
        final name = 'settings-${removeOnFinish ? 'on' : 'off'}$suffix';
        testWidgets('gallery cell $name', (tester) async {
          useViewport(tester);
          await tester.pumpWidget(
            ProviderScope(
              retry: (_, _) => null,
              overrides: [
                settingsRepositoryProvider.overrideWithValue(
                  _SettingsRepo(removeOnFinish),
                ),
                themePreferenceStoreProvider.overrideWithValue(_ThemeStore()),
              ],
              child: _app(
                theme: theme.value,
                textScale: textScale,
                home: const SettingsPage(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          const switchKey = ValueKey<String>(
            'settings_remove_temporary_worktrees_switch',
          );
          await tester.ensureVisible(find.byKey(switchKey));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await _capture(tester, name);
        });
      }

      for (final mode in const <({String id, bool newWorktree, bool removeOn})>[
        (id: 'new-worktree-off', newWorktree: true, removeOn: false),
        (id: 'new-worktree-on', newWorktree: true, removeOn: true),
        (id: 'primary', newWorktree: false, removeOn: false),
      ]) {
        final name = 'start-run-${mode.id}$suffix';
        testWidgets('gallery cell $name', (tester) async {
          useViewport(tester);
          final workspaceRepo = FakeWorkspaceRepository(
            workspaces: <Workspace>[
              Workspace(
                id: 'ws-1',
                name: 'Hive',
                rootPath: '/projects/hive',
                isGit: true,
                createdAt: _now,
                updatedAt: _now,
              ),
            ],
            capabilities: const Success(
              WorkspaceCapabilities(
                gitAvailable: true,
                isGitRepo: true,
                hasCommits: true,
              ),
            ),
          );
          final settingsRepo = FakeWorkspaceSettingsRepository(
            global: EffectiveExecutionSettings(
              defaultIsolationMode: mode.newWorktree
                  ? WorkspaceIsolationMode.worktree
                  : WorkspaceIsolationMode.direct,
              ignorePatterns: const <String>[],
              defaultShell: 'bash',
              removeTemporaryWorktreesOnFinish: mode.removeOn,
            ),
          );

          await tester.pumpWidget(
            ProviderScope(
              retry: (_, _) => null,
              overrides: [
                runRepositoryProvider.overrideWithValue(
                  _RunRepo(sampleRun, sampleEvents),
                ),
                workflowRepositoryProvider.overrideWithValue(_WorkflowRepo()),
                workspaceRepositoryProvider.overrideWithValue(workspaceRepo),
                workspaceSettingsRepositoryProvider.overrideWithValue(
                  settingsRepo,
                ),
                attachmentInputSourceProvider.overrideWithValue(
                  FakeAttachmentInputSource(),
                ),
              ],
              child: _app(
                theme: theme.value,
                textScale: textScale,
                home: const StartRunDialog(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          if (mode.newWorktree) {
            await tester.ensureVisible(
              find.byKey(const Key('start_run_remove_worktree_switch')),
            );
            await tester.pumpAndSettle();
          }
          expect(tester.takeException(), isNull);
          await _capture(tester, name);
        });
      }

      for (final isGit in const <bool>[true, false]) {
        final name = 'fan-out-${isGit ? 'default' : 'no-git'}$suffix';
        testWidgets('gallery cell $name', (tester) async {
          useViewport(tester);
          final fanNode = WorkflowNode(
            id: 'fan',
            type: NodeTypeId.fanOut,
            label: 'Fan Out',
            config: NodeDescriptors.fanOut.defaultConfig(),
            position: const WorkflowPosition(x: 100, y: 100),
          );
          await tester.pumpWidget(
            ProviderScope(
              retry: (_, _) => null,
              overrides: [
                workflowRepositoryProvider.overrideWithValue(_WorkflowRepo()),
                workspaceRepositoryProvider.overrideWithValue(
                  FakeWorkspaceRepository(
                    workspaces: <Workspace>[makeWorkspace(isGit: isGit)],
                  ),
                ),
                workspaceSelectionStoreProvider.overrideWithValue(
                  _SelectionStore(),
                ),
              ],
              child: _app(
                theme: theme.value,
                textScale: textScale,
                home: Align(
                  alignment: Alignment.topLeft,
                  child: FractionallySizedBox(
                    widthFactor: 0.35,
                    child: SingleChildScrollView(
                      child: FanOutConfigForm(
                        node: fanNode,
                        onConfigChanged: (_) {},
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          const selectKey = Key('config_fan_out_child_worktrees');
          await tester.ensureVisible(find.byKey(selectKey));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await _capture(tester, name);
        });
      }

      final eventName = 'event-log-worktree$suffix';
      testWidgets('gallery cell $eventName', (tester) async {
        useViewport(tester);
        await tester.pumpWidget(
          ProviderScope(
            retry: (_, _) => null,
            overrides: [
              runRepositoryProvider.overrideWithValue(
                _RunRepo(sampleRun, sampleEvents),
              ),
              backendWsMessagesProvider.overrideWith(
                (_) => const Stream<WsEnvelope>.empty(),
              ),
            ],
            child: _app(
              theme: theme.value,
              textScale: textScale,
              home: const RunDetailPage(runId: 'run-1'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Events'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, eventName);
      });
    }
  }
}
