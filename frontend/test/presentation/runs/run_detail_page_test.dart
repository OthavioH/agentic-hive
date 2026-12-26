// Uses textContrastGuideline, which breaks if another bundled test loads fonts.
@Tags(['skip_very_good_optimization'])
library;

import 'dart:async';

import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/core/backend/backend_web_socket_session.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/runs/run_providers.dart';
import 'package:agentic_hive_frontend/domain/runs/run_repository.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/runs/pages/run_detail_page.dart';
import 'package:agentic_hive_frontend/presentation/runs/widgets/run_graph_view.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/side_rail_tree_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/shell_page_asserts.dart';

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

  void emit(WsEnvelope envelope) => _messages.add(envelope);

  @override
  Future<void> close([int? code, String? reason]) async {
    if (!_done.isCompleted) _done.complete();
    await _messages.close();
  }
}

final class _FakeRunRepository implements RunRepository {
  final DateTime now = DateTime.utc(2026, 11, 21, 4, 30);
  Completer<void>? getRunGate;
  Result<Run>? getRunOverride;

  @override
  Future<Result<RunsListResponse>> listRuns({
    RunStatus? status,
    String? workflowId,
    String? workspaceId,
    int? limit,
    int? offset,
  }) async => const Success(RunsListResponse(items: <RunSummary>[], total: 0));

  @override
  Future<Result<Run>> getRun(String id) async {
    if (getRunGate != null) {
      await getRunGate!.future;
    }
    if (getRunOverride case final override?) {
      return override;
    }
    return Success(
      Run(
        id: id,
        workflowId: 'wf-1',
        workflowName: 'Release Build',
        workflowDefinition: Workflow(
          id: 'wf-1',
          name: 'Release Build',
          nodes: const <WorkflowNode>[],
          edges: const <WorkflowEdge>[],
          createdAt: now,
          updatedAt: now,
        ),
        workspaceRoot: '/projects/hive',
        status: RunStatus.failed,
        startedAt: now,
        finishedAt: DateTime.utc(2026, 11, 21, 4, 30, 15),
        errorMessage: 'Build script exited with 1',
      ),
    );
  }

  @override
  Future<Result<RunEventsResponse>> getRunEvents(
    String id, {
    int? afterSequence,
    int? limit,
  }) async => Success(
    RunEventsResponse(
      items: <RunEvent>[
        RunEvent(
          id: 'evt-1',
          runId: id,
          sequence: 1,
          type: RunEventType.nodeStarted,
          nodeId: 'node-build',
          createdAt: now,
          payload: const <String, Object?>{'command': 'dart test'},
        ),
      ],
      lastSequence: 1,
    ),
  );

  @override
  Future<Result<List<Checkpoint>>> getRunCheckpoints(String id) async =>
      Success(<Checkpoint>[
        Checkpoint(
          id: 'cp-1',
          runId: id,
          sequence: 1,
          completedNodeId: 'node-prep',
          pendingNodeIds: const <String>['node-build'],
          attemptsByEdge: const <String, int>{'edge-prep': 1},
          circuitBreakerCount: 0,
          nodeOutputs: const <String, JsonMap>{
            'node-prep': <String, Object?>{'prepared': true},
          },
          createdAt: now,
        ),
        Checkpoint(
          id: 'cp-2',
          runId: id,
          sequence: 2,
          completedNodeId: 'node-build',
          pendingNodeIds: const <String>[],
          attemptsByEdge: const <String, int>{'edge-build': 2},
          circuitBreakerCount: 1,
          nodeOutputs: const <String, JsonMap>{
            'node-build': <String, Object?>{'exitCode': 1},
          },
          createdAt: DateTime.utc(2026, 11, 21, 4, 30, 15),
        ),
      ]);

  @override
  Future<Result<Run>> startRun(StartRunRequest request) async =>
      const FailureResult(NotFoundFailure('unused'));

  @override
  Future<Result<Run>> cancelRun(String id) async =>
      const FailureResult(NotFoundFailure('unused'));

  @override
  Future<Result<Run>> resumeRun(String id) async =>
      const FailureResult(NotFoundFailure('unused'));

  @override
  Future<Result<RunNodeLogsResponse>> getNodeLogs(
    String id,
    String nodeId, {
    int? attempt,
    int? tail,
  }) async => Success(
    RunNodeLogsResponse(runId: id, nodeId: nodeId, attempt: attempt ?? 1),
  );

  @override
  Future<Result<void>> deleteRun(String id) async => const Success(null);
}

Widget _buildRouterHost() {
  final router = GoRouter(
    initialLocation: '/runs/run-1',
    routes: <RouteBase>[
      GoRoute(
        path: '/runs',
        builder: (_, _) => const Scaffold(body: Text('runs-list')),
      ),
      GoRoute(
        path: '/runs/:id',
        builder: (_, state) =>
            Scaffold(body: RunDetailPage(runId: state.pathParameters['id']!)),
      ),
    ],
  );

  return MaterialApp.router(
    theme: HiveTheme.light(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    routerConfig: router,
  );
}

void main() {
  testWidgets(
    'renders summary, error banner, event payload, and checkpoint inspector',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            runRepositoryProvider.overrideWithValue(_FakeRunRepository()),
          ],
          child: _buildRouterHost(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Release Build'), findsOneWidget);
      expect(find.text('/projects/hive'), findsWidgets);
      expect(find.text('Build script exited with 1'), findsOneWidget);

      // Event timeline: switch to Events tab and expand JSON payload
      await tester.tap(find.text('Events'));
      await tester.pumpAndSettle();
      expect(find.text('node.started'), findsOneWidget);
      expect(find.byKey(const Key('run_event_payload_evt-1')), findsNothing);
      await tester.tap(find.byKey(const Key('run_event_toggle_evt-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('run_event_payload_evt-1')), findsOneWidget);
      expect(find.textContaining('"command": "dart test"'), findsOneWidget);

      // Checkpoint inspector: switch to Checkpoints tab (defaults to latest
      // cp-2), then switch to cp-1.
      await tester.tap(find.text('Checkpoints'));
      await tester.pumpAndSettle();
      expect(find.textContaining('"exitCode": 1'), findsOneWidget);
      await tester.tap(find.byKey(const Key('checkpoint_chip_cp-1')));
      await tester.pumpAndSettle();
      expect(find.textContaining('"prepared": true'), findsOneWidget);
      expect(find.text('node-prep'), findsOneWidget);
    },
  );

  testWidgets('live monitor updates graph node statuses, follows active node, '
      'switches attempts, and renders header controls', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final now = DateTime.utc(2026, 11, 21, 4, 30);
    final ws = _FakeWsSession();
    addTearDown(ws.close);

    final repo = _LiveMonitorRunRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          runRepositoryProvider.overrideWithValue(repo),
          backendWebSocketSessionProvider.overrideWithValue(ws),
          backendWsMessagesProvider.overrideWith((ref) => ws.messages),
        ],
        child: _buildRouterHost(),
      ),
    );
    await tester.pumpAndSettle();

    // Header shows Cancel for running run, and no Resume
    expect(find.byKey(const Key('run_detail_cancel_button')), findsOneWidget);
    expect(find.byKey(const Key('run_detail_resume_button')), findsNothing);

    // Transcript tab starts on active node-1; switch to Raw for log lines
    expect(find.byKey(const Key('run_output_following_badge')), findsOneWidget);
    await tester.tap(find.text('Raw'));
    await tester.pumpAndSettle();
    expect(find.text('initial line'), findsOneWidget);

    // Live run.output appends to node-1
    ws.emit(
      WsEnvelope(
        id: 'ws-1',
        type: WsMessageType.runOutput,
        payload: RunOutputPayload(
          runId: 'run-1',
          nodeId: 'node-1',
          attempt: 1,
          stream: RunOutputStream.stdout,
          chunk: 'streamed line',
          timestamp: now,
        ).toJson(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('streamed line'), findsOneWidget);

    ws
      ..emit(
        WsEnvelope(
          id: 'ws-1b',
          type: WsMessageType.runOutput,
          payload: RunOutputPayload(
            runId: 'run-1',
            nodeId: 'node-1',
            attempt: 1,
            stream: RunOutputStream.stdout,
            chunk: 'second streamed line',
            timestamp: now,
          ).toJson(),
        ),
      )
      ..emit(
        WsEnvelope(
          id: 'ws-1c',
          type: WsMessageType.runOutput,
          payload: RunOutputPayload(
            runId: 'run-1',
            nodeId: 'node-1',
            attempt: 1,
            stream: RunOutputStream.stderr,
            chunk: 'stderr line',
            timestamp: now,
          ).toJson(),
        ),
      );
    await tester.pumpAndSettle();
    expect(find.text('streamed line'), findsOneWidget);
    expect(find.text('second streamed line'), findsOneWidget);
    expect(find.text('stderr line'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('stderr-marker')), findsOneWidget);

    // Manual node selection pauses follow-active and loads node-2 logs
    await tester.tap(find.byKey(const Key('run_graph_node_node-2')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('run_output_follow_active_button')),
      findsOneWidget,
    );
    expect(find.text('node-2 attempt 1'), findsOneWidget);

    // Click Cancel -> transitions to cancelling (disabled + loading)
    await tester.tap(find.byKey(const Key('run_detail_cancel_button')));
    await tester.pump();
    await tester.pump();
    expect(repo.cancelCalls, 1);
    final cancelBtn = tester.widget<HiveButton>(
      find.byKey(const Key('run_detail_cancel_button')),
    );
    expect(cancelBtn.onPressed, isNull);
    expect(cancelBtn.loading, isTrue);

    // Emit cancellationUncertain -> shows Retry cancel
    ws.emit(
      WsEnvelope(
        id: 'ws-2',
        type: WsMessageType.runEvent,
        payload: RunEventPayload(
          event: RunEvent(
            id: 'evt-uncertain',
            runId: 'run-1',
            sequence: 2,
            type: RunEventType.runCancellationUncertain,
            createdAt: now,
          ),
        ).toJson(),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('run_detail_retry_cancel_button')),
      findsOneWidget,
    );
    final nodeSemantics = tester
        .widget<Semantics>(
          find
              .descendant(
                of: find.byKey(const Key('run_graph_node_node-1')),
                matching: find.byType(Semantics),
              )
              .first,
        )
        .properties
        .label;
    expect(nodeSemantics, 'Build step (Cancellation uncertain)');
    final statusDot = tester.widget<HiveStatusDot>(
      find.byKey(const Key('run_graph_node_status_node-1')),
    );
    expect(statusDot.semanticLabel, 'Cancellation uncertain');

    // Emit runInterrupted -> shows Resume
    ws.emit(
      WsEnvelope(
        id: 'ws-3',
        type: WsMessageType.runEvent,
        payload: RunEventPayload(
          event: RunEvent(
            id: 'evt-interrupted',
            runId: 'run-1',
            sequence: 3,
            type: RunEventType.runInterrupted,
            createdAt: now,
          ),
        ).toJson(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('run_detail_resume_button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('run_detail_resume_button')));
    await tester.pumpAndSettle();
    expect(repo.resumeCalls, 1);
  });

  testWidgets('RunDetailPage renders collapsible run input when present', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final longInput = List<String>.generate(
      8,
      (i) => 'Line ${i + 1}: verify module ${i + 1} invariants.',
    ).join('\n');
    final repo = _InputRunRepository(longInput);
    final ws = _FakeWsSession();
    addTearDown(ws.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          runRepositoryProvider.overrideWithValue(repo),
          backendWebSocketSessionProvider.overrideWithValue(ws),
          backendWsMessagesProvider.overrideWith((ref) => ws.messages),
        ],
        child: _buildRouterHost(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Run input'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('run_detail_input_card')), findsOneWidget);
    final toggle = find.byKey(const Key('run_detail_input_toggle'));
    expect(toggle, findsOneWidget);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Line 8: verify module 8 invariants.'),
      findsOneWidget,
    );

    await tester.tap(toggle);
    await tester.pumpAndSettle();
  });

  testWidgets('RunDetailPage copies full untrimmed input even when collapsed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    String? copiedText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText =
              (call.arguments as Map<Object?, Object?>)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    final lines = List<String>.generate(
      8,
      (i) => 'Line ${i + 1}: verify module ${i + 1}',
    );
    final longUntrimmed = '  ${lines.join('\n')}  ';
    final repo = _InputRunRepository(longUntrimmed);
    final ws = _FakeWsSession();
    addTearDown(ws.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          runRepositoryProvider.overrideWithValue(repo),
          backendWebSocketSessionProvider.overrideWithValue(ws),
          backendWsMessagesProvider.overrideWith((ref) => ws.messages),
        ],
        child: _buildRouterHost(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Run input'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('run_detail_input_copy')));
    await tester.pump();

    expect(copiedText, longUntrimmed);
    expect(find.text('Copied'), findsOneWidget);
  });

  testWidgets('RunDetailPage shows attachment-only input card without copy', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final repo = _InputRunRepository(
      null,
      attachments: const <RunAttachment>[
        RunAttachment(
          fileName: 'x.png',
          mimeType: 'image/png',
          sizeBytes: 1229,
        ),
      ],
      status: RunStatus.running,
    );
    final ws = _FakeWsSession();
    addTearDown(ws.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          runRepositoryProvider.overrideWithValue(repo),
          backendWebSocketSessionProvider.overrideWithValue(ws),
          backendWsMessagesProvider.overrideWith((ref) => ws.messages),
        ],
        child: _buildRouterHost(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Run input'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('run_detail_input_card')), findsOneWidget);
    expect(find.byKey(const Key('run_detail_input_copy')), findsNothing);
    expect(find.text('x.png · 1.2 KB'), findsOneWidget);
    final chip = tester.widget<HiveReadOnlyChip>(
      find.byKey(const Key('run_detail_attachment_0')),
    );
    expect(chip.removed, isFalse);
  });

  for (final endedStatus in const <RunStatus>[
    RunStatus.succeeded,
    RunStatus.failed,
    RunStatus.cancelled,
  ]) {
    testWidgets(
      'RunDetailPage marks attachment chips removed for ${endedStatus.name}',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final repo = _InputRunRepository(
          'See image',
          attachments: const <RunAttachment>[
            RunAttachment(
              fileName: 'x.png',
              mimeType: 'image/png',
              sizeBytes: 1229,
            ),
          ],
          status: endedStatus,
        );
        final ws = _FakeWsSession();
        addTearDown(ws.close);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              runRepositoryProvider.overrideWithValue(repo),
              backendWebSocketSessionProvider.overrideWithValue(ws),
              backendWsMessagesProvider.overrideWith((ref) => ws.messages),
            ],
            child: _buildRouterHost(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Run input'));
        await tester.pumpAndSettle();
        expect(find.text('x.png · 1.2 KB · removed'), findsOneWidget);
        final chip = tester.widget<HiveReadOnlyChip>(
          find.byKey(const Key('run_detail_attachment_0')),
        );
        expect(chip.removed, isTrue);
      },
    );
  }

  group('RunDetailPage preparing state', () {
    Future<void> pumpPreparingPage(
      WidgetTester tester, {
      required RunRepository repo,
      required DateTime Function() clock,
      BackendWebSocketSession? session,
      ThemeData? theme,
    }) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            runRepositoryProvider.overrideWithValue(repo),
            sideRailTreeClockProvider.overrideWithValue(clock),
            if (session != null) ...[
              backendWebSocketSessionProvider.overrideWithValue(session),
              backendWsMessagesProvider.overrideWith((_) => session.messages),
            ],
          ],
          child: MaterialApp(
            theme: theme ?? HiveTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: RunDetailPage(runId: 'run-prep')),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets(
      'shows preparing title, ticking elapsed clock, Creating path with '
      'tooltip, Cancel enabled, and hides graph/inspector',
      (tester) async {
        final startedAt = DateTime.utc(2026, 11, 21, 4, 30);
        var clockNow = DateTime.utc(2026, 11, 21, 4, 31, 5);
        final repo = _PreparingRunRepository(
          run: _makePrepRun(
            status: RunStatus.preparing,
            startedAt: startedAt,
            worktreePath: '/projects/hive/.worktrees/wt-1',
          ),
          events: <RunEvent>[
            _makePrepEvent('e1', 1, RunEventType.runPreparing, startedAt),
          ],
        );

        await pumpPreparingPage(tester, repo: repo, clock: () => clockNow);

        expect(
          find.byKey(const Key('run_detail_preparing_body')),
          findsOneWidget,
        );
        expect(find.text('Preparing worktree…'), findsOneWidget);
        expect(find.text('Elapsed: 1:05'), findsOneWidget);
        expect(
          find.text('Creating /projects/hive/.worktrees/wt-1'),
          findsOneWidget,
        );
        expect(find.text('Preparing'), findsOneWidget);
        expect(find.byType(RunGraphView), findsNothing);

        final cancelBtn = tester.widget<HiveButton>(
          find.byKey(const Key('run_detail_cancel_button')),
        );
        expect(cancelBtn.onPressed, isNotNull);

        final bodyContext = tester.element(
          find.byKey(const Key('run_detail_preparing_body')),
        );
        final colors = bodyContext.hiveColors;
        final spinner = tester.widget<HiveSpinner>(
          find.descendant(
            of: find.byKey(const Key('run_detail_preparing_body')),
            matching: find.byType(HiveSpinner),
          ),
        );
        expect(spinner.color, colors.info);

        final tooltip = tester.widget<Tooltip>(
          find.ancestor(
            of: find.text('Creating /projects/hive/.worktrees/wt-1'),
            matching: find.byType(Tooltip),
          ),
        );
        expect(tooltip.message, '/projects/hive/.worktrees/wt-1');
        expect(tooltip.excludeFromSemantics, isTrue);
        expect(tooltip.waitDuration, isNotNull);
        expect(tooltip.textStyle?.color, colors.onSurface);
        final decoration = tooltip.decoration! as ShapeDecoration;
        expect(decoration.color, colors.surface3);
        expect(find.bySemanticsLabel(RegExp('Creating')), findsOneWidget);

        const oneSecond = 1;
        clockNow = DateTime.utc(2026, 11, 21, 4, 31, 6);
        await tester.pump(const Duration(seconds: oneSecond));
        expect(find.text('Elapsed: 1:06'), findsOneWidget);
      },
    );

    testWidgets('omits Creating line when worktreePath is null', (
      tester,
    ) async {
      final startedAt = DateTime.utc(2026, 11, 21, 4, 30);
      final repo = _PreparingRunRepository(
        run: _makePrepRun(status: RunStatus.preparing, startedAt: startedAt),
        events: <RunEvent>[
          _makePrepEvent('e1', 1, RunEventType.runPreparing, startedAt),
        ],
      );

      await pumpPreparingPage(tester, repo: repo, clock: () => startedAt);

      expect(
        find.byKey(const Key('run_detail_preparing_body')),
        findsOneWidget,
      );
      expect(find.textContaining('Creating '), findsNothing);
    });

    testWidgets(
      'transitions from preparing to running on run.started WS event',
      (tester) async {
        final startedAt = DateTime.utc(2026, 11, 21, 4, 30);
        final session = _FakeWsSession();
        addTearDown(session.close);
        final repo = _PreparingRunRepository(
          run: _makePrepRun(status: RunStatus.preparing, startedAt: startedAt),
          events: <RunEvent>[
            _makePrepEvent('e1', 1, RunEventType.runPreparing, startedAt),
          ],
        );

        await pumpPreparingPage(
          tester,
          repo: repo,
          clock: () => startedAt,
          session: session,
        );
        expect(
          find.byKey(const Key('run_detail_preparing_body')),
          findsOneWidget,
        );

        session.emit(
          WsEnvelope(
            id: 'ws-1',
            type: WsMessageType.runEvent,
            payload: RunEventPayload(
              event: _makePrepEvent(
                'e2',
                2,
                RunEventType.runStarted,
                DateTime.utc(2026, 11, 21, 4, 30, 2),
              ),
            ).toJson(),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(
          find.byKey(const Key('run_detail_preparing_body')),
          findsNothing,
        );
        expect(find.byType(RunGraphView), findsOneWidget);
        expect(find.text('Running'), findsOneWidget);
      },
    );

    testWidgets(
      'cancelling during preparation keeps preparing body and disables Cancel',
      (tester) async {
        final startedAt = DateTime.utc(2026, 11, 21, 4, 30);
        final repo = _PreparingRunRepository(
          run: _makePrepRun(
            status: RunStatus.cancelling,
            startedAt: startedAt,
            worktreePath: '/projects/hive/.worktrees/wt-1',
          ),
          events: <RunEvent>[
            _makePrepEvent('e1', 1, RunEventType.runPreparing, startedAt),
          ],
        );

        await pumpPreparingPage(tester, repo: repo, clock: () => startedAt);

        expect(
          find.byKey(const Key('run_detail_preparing_body')),
          findsOneWidget,
        );
        expect(find.byType(RunGraphView), findsNothing);
        expect(find.text('Cancelling'), findsAtLeastNWidgets(1));

        final cancelBtn = tester.widget<HiveButton>(
          find.byKey(const Key('run_detail_cancel_button')),
        );
        expect(cancelBtn.onPressed, isNull);
        expect(cancelBtn.loading, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final focusCtx = FocusManager.instance.primaryFocus?.context;
        var cancelHasFocus = false;
        focusCtx?.visitAncestorElements((element) {
          if (element.widget.key == const Key('run_detail_cancel_button')) {
            cancelHasFocus = true;
            return false;
          }
          return true;
        });
        expect(cancelHasFocus, isFalse);
      },
    );

    testWidgets(
      'preparation failure shows danger liveRegion HiveBanner and skips '
      'run_detail_error_card',
      (tester) async {
        final startedAt = DateTime.utc(2026, 11, 21, 4, 30);
        final repo = _PreparingRunRepository(
          run: _makePrepRun(
            status: RunStatus.failed,
            startedAt: startedAt,
            errorMessage: 'fatal: could not create worktree',
          ),
          events: <RunEvent>[
            _makePrepEvent('e1', 1, RunEventType.runPreparing, startedAt),
          ],
        );

        await pumpPreparingPage(tester, repo: repo, clock: () => startedAt);

        final bannerFinder = find.byKey(
          const Key('run_detail_preparation_failed_banner'),
        );
        expect(bannerFinder, findsOneWidget);
        final banner = tester.widget<HiveBanner>(bannerFinder);
        expect(banner.tone, HiveFeedbackTone.danger);
        expect(banner.liveRegion, isTrue);
        expect(banner.title, 'Could not create the worktree');

        final codeBlock = tester.widget<HiveCodeBlock>(
          find.descendant(
            of: bannerFinder,
            matching: find.byType(HiveCodeBlock),
          ),
        );
        expect(codeBlock.code, 'fatal: could not create worktree');
        expect(find.byKey(const Key('run_detail_error_card')), findsNothing);
      },
    );

    testWidgets(
      'live run.failed during preparation shows payload.reason in banner',
      (tester) async {
        final startedAt = DateTime.utc(2026, 11, 21, 4, 30);
        final session = _FakeWsSession();
        addTearDown(session.close);
        final repo = _PreparingRunRepository(
          run: _makePrepRun(status: RunStatus.preparing, startedAt: startedAt),
          events: <RunEvent>[
            _makePrepEvent('e1', 1, RunEventType.runPreparing, startedAt),
          ],
        );

        await pumpPreparingPage(
          tester,
          repo: repo,
          clock: () => startedAt,
          session: session,
        );

        session.emit(
          WsEnvelope(
            id: 'ws-2',
            type: WsMessageType.runEvent,
            payload: RunEventPayload(
              event: _makePrepEvent(
                'e2',
                2,
                RunEventType.runFailed,
                DateTime.utc(2026, 11, 21, 4, 30, 3),
                payload: const <String, Object?>{
                  'reason':
                      'Worktree preparation interrupted by a backend restart',
                },
              ),
            ).toJson(),
          ),
        );
        await tester.pump();
        await tester.pump();

        final bannerFinder = find.byKey(
          const Key('run_detail_preparation_failed_banner'),
        );
        expect(bannerFinder, findsOneWidget);
        final codeBlock = tester.widget<HiveCodeBlock>(
          find.descendant(
            of: bannerFinder,
            matching: find.byType(HiveCodeBlock),
          ),
        );
        expect(
          codeBlock.code,
          'Worktree preparation interrupted by a backend restart',
        );
        expect(find.byKey(const Key('run_detail_error_card')), findsNothing);
      },
    );

    testWidgets(
      'normal failed run with run.started keeps run_detail_error_card',
      (tester) async {
        final startedAt = DateTime.utc(2026, 11, 21, 4, 30);
        final repo = _PreparingRunRepository(
          run: _makePrepRun(
            status: RunStatus.failed,
            startedAt: startedAt,
            errorMessage: 'Build script exited with 1',
          ),
          events: <RunEvent>[
            _makePrepEvent('e1', 1, RunEventType.runPreparing, startedAt),
            _makePrepEvent('e2', 2, RunEventType.runStarted, startedAt),
          ],
        );

        await pumpPreparingPage(tester, repo: repo, clock: () => startedAt);

        expect(find.byKey(const Key('run_detail_error_card')), findsOneWidget);
        expect(
          find.byKey(const Key('run_detail_preparation_failed_banner')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'preparing state passes accessibility guidelines, target sizes, and '
      'Back -> Cancel focus order',
      (tester) async {
        for (final theme in <ThemeData>[HiveTheme.light(), HiveTheme.dark()]) {
          final handle = tester.ensureSemantics();
          try {
            final startedAt = DateTime.utc(2026, 11, 21, 4, 30);
            final repo = _PreparingRunRepository(
              run: _makePrepRun(
                status: RunStatus.preparing,
                startedAt: startedAt,
                worktreePath: '/projects/hive/.worktrees/wt-1',
              ),
              events: <RunEvent>[
                _makePrepEvent('e1', 1, RunEventType.runPreparing, startedAt),
              ],
            );

            await pumpPreparingPage(
              tester,
              repo: repo,
              clock: () => startedAt,
              theme: theme,
            );

            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
            );
            await expectLater(tester, meetsGuideline(textContrastGuideline));

            final backFinder = find.byKey(const Key('run_detail_back_button'));
            final cancelFinder = find.byKey(
              const Key('run_detail_cancel_button'),
            );
            expect(tester.getSize(backFinder).width, greaterThanOrEqualTo(28));
            expect(tester.getSize(backFinder).height, greaterThanOrEqualTo(28));
            expect(
              tester.getSize(cancelFinder).width,
              greaterThanOrEqualTo(28),
            );
            expect(
              tester.getSize(cancelFinder).height,
              greaterThanOrEqualTo(28),
            );

            bool hasFocusInside(Key key) {
              final ctx = FocusManager.instance.primaryFocus?.context;
              if (ctx == null) return false;
              var matched = false;
              ctx.visitAncestorElements((element) {
                if (element.widget.key == key) {
                  matched = true;
                  return false;
                }
                return true;
              });
              return matched;
            }

            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pump();
            expect(hasFocusInside(const Key('run_detail_back_button')), isTrue);

            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pump();
            expect(
              hasFocusInside(const Key('run_detail_cancel_button')),
              isTrue,
            );
            await tester.pumpWidget(const SizedBox.shrink());
          } finally {
            handle.dispose();
          }
        }
      },
    );

    testWidgets(
      'preparation failure passes accessibility guidelines and target sizes',
      (tester) async {
        for (final theme in <ThemeData>[HiveTheme.light(), HiveTheme.dark()]) {
          final handle = tester.ensureSemantics();
          try {
            final startedAt = DateTime.utc(2026, 11, 21, 4, 30);
            final repo = _PreparingRunRepository(
              run: _makePrepRun(
                status: RunStatus.failed,
                startedAt: startedAt,
                errorMessage: 'fatal: could not create worktree',
              ),
              events: <RunEvent>[
                _makePrepEvent('e1', 1, RunEventType.runPreparing, startedAt),
              ],
            );

            await pumpPreparingPage(
              tester,
              repo: repo,
              clock: () => startedAt,
              theme: theme,
            );

            expect(
              find.byKey(const Key('run_detail_preparation_failed_banner')),
              findsOneWidget,
            );
            expect(
              Theme.of(
                tester.element(
                  find.byKey(const Key('run_detail_preparation_failed_banner')),
                ),
              ).brightness,
              theme.brightness,
            );

            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
            );
            await expectLater(tester, meetsGuideline(textContrastGuideline));

            final backFinder = find.byKey(const Key('run_detail_back_button'));
            expect(tester.getSize(backFinder).width, greaterThanOrEqualTo(28));
            expect(tester.getSize(backFinder).height, greaterThanOrEqualTo(28));
            await tester.pumpWidget(const SizedBox.shrink());
          } finally {
            handle.dispose();
          }
        }
      },
    );
  });

  addShellWireframeTests();
}

Run _makePrepRun({
  required RunStatus status,
  required DateTime startedAt,
  String? worktreePath,
  String? errorMessage,
}) => Run(
  id: 'run-prep',
  workflowId: 'wf-1',
  workflowName: 'Release Build',
  workflowDefinition: Workflow(
    id: 'wf-1',
    name: 'Release Build',
    nodes: const <WorkflowNode>[
      WorkflowNode(
        id: 'node-1',
        type: NodeTypeId.claudeCode,
        label: 'Build',
        position: WorkflowPosition(x: 0, y: 0),
      ),
    ],
    edges: const <WorkflowEdge>[],
    createdAt: startedAt,
    updatedAt: startedAt,
  ),
  workspaceRoot: '/projects/hive',
  isolationMode: WorkspaceIsolationMode.worktree,
  worktreePath: worktreePath,
  status: status,
  errorMessage: errorMessage,
  startedAt: startedAt,
);

RunEvent _makePrepEvent(
  String id,
  int sequence,
  RunEventType type,
  DateTime createdAt, {
  JsonMap payload = const <String, Object?>{},
}) => RunEvent(
  id: id,
  runId: 'run-prep',
  sequence: sequence,
  type: type,
  payload: payload,
  createdAt: createdAt,
);

final class _PreparingRunRepository extends _FakeRunRepository {
  new({required this.run, required this.events});

  final Run run;
  final List<RunEvent> events;

  @override
  Future<Result<Run>> getRun(String id) async => Success(run);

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
}

final class _InputRunRepository extends _FakeRunRepository {
  new(this._input, {this.attachments, this.status});

  final String? _input;
  final List<RunAttachment>? attachments;
  final RunStatus? status;

  @override
  Future<Result<Run>> getRun(String id) async {
    final base = (await super.getRun(id)).valueOrNull!;
    return Success(
      base.copyWith(
        input: _input,
        attachments: attachments,
        status: status ?? base.status,
      ),
    );
  }
}

final class _LiveMonitorRunRepository extends _FakeRunRepository {
  new();

  int cancelCalls = 0;
  int resumeCalls = 0;

  @override
  Future<Result<Run>> getRun(String id) async => Success(
    Run(
      id: id,
      workflowId: 'wf-1',
      workflowName: 'Release Build',
      workflowDefinition: Workflow(
        id: 'wf-1',
        name: 'Release Build',
        nodes: const <WorkflowNode>[
          WorkflowNode(
            id: 'node-1',
            type: 'command',
            label: 'Build step',
            position: WorkflowPosition(x: 40, y: 40),
          ),
          WorkflowNode(
            id: 'node-2',
            type: 'command',
            label: 'Test step',
            position: WorkflowPosition(x: 320, y: 40),
          ),
        ],
        edges: const <WorkflowEdge>[
          WorkflowEdge(
            id: 'edge-1',
            sourceNodeId: 'node-1',
            sourceOutput: NodeOutput.onSuccess,
            targetNodeId: 'node-2',
          ),
        ],
        createdAt: now,
        updatedAt: now,
      ),
      workspaceRoot: '/projects/hive',
      status: RunStatus.running,
      startedAt: now,
    ),
  );

  @override
  Future<Result<RunEventsResponse>> getRunEvents(
    String id, {
    int? afterSequence,
    int? limit,
  }) async => Success(
    RunEventsResponse(
      items: <RunEvent>[
        RunEvent(
          id: 'evt-1',
          runId: id,
          sequence: 1,
          type: RunEventType.nodeStarted,
          nodeId: 'node-1',
          createdAt: now,
        ),
      ],
      lastSequence: 1,
    ),
  );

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
      availableAttempts: const <int>[1, 2],
      entries: <RunLogEntry>[
        RunLogEntry(
          stream: RunOutputStream.stdout,
          chunk: nodeId == 'node-1'
              ? 'initial line'
              : 'node-2 attempt ${attempt ?? 1}',
          timestamp: now,
        ),
      ],
    ),
  );

  @override
  Future<Result<Run>> cancelRun(String id) async {
    cancelCalls++;
    final run = (await getRun(id)).valueOrNull!;
    return Success(run.copyWith(status: RunStatus.cancelling));
  }

  @override
  Future<Result<Run>> resumeRun(String id) async {
    resumeCalls++;
    final run = (await getRun(id)).valueOrNull!;
    return Success(run.copyWith(status: RunStatus.running));
  }
}

void addShellWireframeTests() {
  group('RunDetailPage shell wireframe layout', () {
    testWidgets('wraps in HivePage with no page panel in loading state', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final gate = Completer<void>();
      final repo = _FakeRunRepository()..getRunGate = gate;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [runRepositoryProvider.overrideWithValue(repo)],
          child: _buildRouterHost(),
        ),
      );
      await tester.pump();

      expectNoPagePanel(tester, find.byType(HiveSpinner));
      gate.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('wraps in HivePage with no page panel in error state', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = _FakeRunRepository()
        ..getRunOverride = const FailureResult(NetworkFailure('offline'));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [runRepositoryProvider.overrideWithValue(repo)],
          child: _buildRouterHost(),
        ),
      );
      await tester.pumpAndSettle();

      expectNoPagePanel(tester, find.byType(HiveEmptyState));
    });

    testWidgets('wraps in HivePage with no page panel in success state', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            runRepositoryProvider.overrideWithValue(_FakeRunRepository()),
          ],
          child: _buildRouterHost(),
        ),
      );
      await tester.pumpAndSettle();

      expectNoPagePanel(tester, find.byType(HiveIconButton).first);
    });

    testWidgets('header duration excludes pausedDurationMs and active paused '
        'run still shows In progress', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final t0 = DateTime.utc(2026, 11, 21, 4, 30);
      final repo = _FakeRunRepository()
        ..getRunOverride = Success(
          Run(
            id: 'run-1',
            workflowName: 'Paused Finish Flow',
            workflowDefinition: Workflow(
              id: 'wf-1',
              name: 'Paused Finish Flow',
              nodes: const [
                WorkflowNode(
                  id: 'n1',
                  type: NodeTypeId.command,
                  label: 'Step 1',
                  position: WorkflowPosition(x: 0, y: 0),
                ),
              ],
              edges: const [],
              entryNodeId: 'n1',
              createdAt: t0,
              updatedAt: t0,
            ),
            workspaceRoot: '/ws',
            status: RunStatus.succeeded,
            startedAt: t0,
            finishedAt: DateTime.utc(2026, 11, 21, 4, 31, 15),
            pausedDurationMs: 15000,
          ),
        );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [runRepositoryProvider.overrideWithValue(repo)],
          child: _buildRouterHost(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('run_detail_metadata_section')));
      await tester.pumpAndSettle();
      expect(find.text('1m 0s'), findsOneWidget);
    });

    testWidgets('header duration shows In progress for active paused run', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final t0 = DateTime.utc(2026, 11, 21, 4, 30);
      final repo = _FakeRunRepository()
        ..getRunOverride = Success(
          Run(
            id: 'run-1',
            workflowName: 'Paused Active Flow',
            workflowDefinition: Workflow(
              id: 'wf-1',
              name: 'Paused Active Flow',
              nodes: const [
                WorkflowNode(
                  id: 'n1',
                  type: NodeTypeId.command,
                  label: 'Step 1',
                  position: WorkflowPosition(x: 0, y: 0),
                ),
              ],
              edges: const [],
              entryNodeId: 'n1',
              createdAt: t0,
              updatedAt: t0,
            ),
            workspaceRoot: '/ws',
            status: RunStatus.paused,
            startedAt: t0,
            pausedDurationMs: 5000,
            pausedSince: DateTime.utc(2026, 11, 21, 4, 30, 20),
          ),
        );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [runRepositoryProvider.overrideWithValue(repo)],
          child: _buildRouterHost(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('run_detail_metadata_section')));
      await tester.pumpAndSettle();
      expect(find.text('In progress'), findsOneWidget);
    });
  });
}
