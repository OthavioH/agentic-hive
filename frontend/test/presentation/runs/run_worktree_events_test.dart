// Shares global state with other files when bundled by very_good test.
@Tags(['skip_very_good_optimization'])
library;

import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/runs/run_providers.dart';
import 'package:agentic_hive_frontend/domain/runs/run_repository.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/runs/pages/run_detail_page.dart';
import 'package:agentic_hive_frontend/presentation/runs/utils/run_l10n.dart';
import 'package:agentic_hive_frontend/presentation/workflows/node_visuals.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final class _FakeRunRepository implements RunRepository {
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

void main() {
  final now = DateTime.utc(2026, 11, 25, 12);

  group('RunL10n.worktreeEventSummary', () {
    late AppLocalizations l10n;

    setUpAll(() async {
      l10n = await AppLocalizations.delegate.load(const Locale('en'));
    });

    RunEvent makeEvent(RunEventType type, JsonMap payload) => RunEvent(
      id: 'evt-1',
      runId: 'run-1',
      sequence: 1,
      type: type,
      createdAt: now,
      payload: payload,
    );

    test('formats worktreeRemoved with and without branch', () {
      expect(
        RunL10n.worktreeEventSummary(
          l10n,
          makeEvent(RunEventType.worktreeRemoved, const <String, Object?>{
            'worktreePath': '/p',
            'worktreeBranch': 'b',
          }),
        ),
        'Worktree removed: /p (branch b kept)',
      );

      expect(
        RunL10n.worktreeEventSummary(
          l10n,
          makeEvent(RunEventType.worktreeRemoved, const <String, Object?>{
            'worktreePath': '/p',
          }),
        ),
        'Worktree removed: /p',
      );

      expect(
        RunL10n.worktreeEventSummary(
          l10n,
          makeEvent(RunEventType.worktreeRemoved, const <String, Object?>{}),
        ),
        'Worktree removed: ',
      );
    });

    test('formats all worktreeRemovalSkipped reasons and unknown fallback', () {
      expect(
        RunL10n.worktreeEventSummary(
          l10n,
          makeEvent(
            RunEventType.worktreeRemovalSkipped,
            const <String, Object?>{'reason': 'uncommittedChanges'},
          ),
        ),
        'Worktree kept: uncommitted changes',
      );
      expect(
        RunL10n.worktreeEventSummary(
          l10n,
          makeEvent(
            RunEventType.worktreeRemovalSkipped,
            const <String, Object?>{'reason': 'reusedByAnotherRun'},
          ),
        ),
        'Worktree kept: reused by another run',
      );
      expect(
        RunL10n.worktreeEventSummary(
          l10n,
          makeEvent(
            RunEventType.worktreeRemovalSkipped,
            const <String, Object?>{'reason': 'runActive'},
          ),
        ),
        'Worktree kept: a run is active in it',
      );
      expect(
        RunL10n.worktreeEventSummary(
          l10n,
          makeEvent(
            RunEventType.worktreeRemovalSkipped,
            const <String, Object?>{
              'reason': 'removalFailed',
              'error': 'EACCES',
            },
          ),
        ),
        'Worktree kept: removal failed: EACCES',
      );
      expect(
        RunL10n.worktreeEventSummary(
          l10n,
          makeEvent(
            RunEventType.worktreeRemovalSkipped,
            const <String, Object?>{'reason': 'custom_reason'},
          ),
        ),
        'Worktree kept: custom_reason',
      );
      expect(
        RunL10n.worktreeEventSummary(
          l10n,
          makeEvent(
            RunEventType.worktreeRemovalSkipped,
            const <String, Object?>{},
          ),
        ),
        'Worktree kept: ',
      );
    });
  });

  testWidgets(
    'RunDetailPage renders worktreeRemoved and worktreeRemovalSkipped '
    'summaries',
    (tester) async {
      final workflow = Workflow(
        id: 'wf-1',
        name: 'Worktree Flow',
        nodes: const <WorkflowNode>[
          WorkflowNode(
            id: 'n1',
            type: NodeTypeId.claudeCode,
            label: 'Coder',
            position: WorkflowPosition(x: 40, y: 40),
          ),
        ],
        edges: const <WorkflowEdge>[],
        createdAt: now,
        updatedAt: now,
      );
      final run = Run(
        id: 'run-1',
        workflowId: 'wf-1',
        workflowName: 'Worktree Flow',
        workflowDefinition: workflow,
        workspaceRoot: '/projects/hive',
        status: RunStatus.succeeded,
        startedAt: now,
        finishedAt: DateTime.utc(2026, 11, 25, 12, 0, 5),
      );
      final events = <RunEvent>[
        RunEvent(
          id: 'evt-removed',
          runId: 'run-1',
          sequence: 1,
          type: RunEventType.worktreeRemoved,
          createdAt: now,
          payload: const <String, Object?>{
            'worktreePath': '/p',
            'worktreeBranch': 'b',
          },
        ),
        RunEvent(
          id: 'evt-skipped',
          runId: 'run-1',
          sequence: 2,
          type: RunEventType.worktreeRemovalSkipped,
          createdAt: DateTime.utc(2026, 11, 25, 12, 0, 1),
          payload: const <String, Object?>{
            'worktreePath': '/p2',
            'reason': 'uncommittedChanges',
          },
        ),
      ];

      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: ProviderContainer.test(
            overrides: [
              runRepositoryProvider.overrideWithValue(
                _FakeRunRepository(run, events),
              ),
              backendWsMessagesProvider.overrideWith(
                (_) => const Stream<WsEnvelope>.empty(),
              ),
            ],
          ),
          child: MaterialApp(
            theme: HiveTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: NodeVisualScope(
              registry: createNodeVisualRegistry(),
              child: const Scaffold(body: RunDetailPage(runId: 'run-1')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Events'));
      await tester.pumpAndSettle();

      final removedText = tester.widget<Text>(
        find.byKey(const Key('run_event_worktree_summary_evt-removed')),
      );
      expect(removedText.data, 'Worktree removed: /p (branch b kept)');
      expect(removedText.maxLines, 2);
      expect(removedText.overflow, TextOverflow.ellipsis);

      final skippedText = tester.widget<Text>(
        find.byKey(const Key('run_event_worktree_summary_evt-skipped')),
      );
      expect(skippedText.data, 'Worktree kept: uncommitted changes');

      final skippedBadge = tester.widget<HiveBadge>(
        find.ancestor(
          of: find.text(RunEventType.worktreeRemovalSkipped.wireName),
          matching: find.byType(HiveBadge),
        ),
      );
      expect(skippedBadge.tone, HiveBadgeTone.warning);
    },
  );
}
