import 'dart:async';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/harnesses/usage_limits_repository_impl.dart';
import 'package:agentic_hive_frontend/data/overview/overview_providers.dart';
import 'package:agentic_hive_frontend/data/pauses/pause_providers.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/overview/controllers/overview_controller.dart';
import 'package:agentic_hive_frontend/presentation/overview/controllers/usage_limits_controller.dart';
import 'package:agentic_hive_frontend/presentation/overview/pages/overview_page.dart';
import 'package:agentic_hive_frontend/presentation/overview/widgets/overview_active_nodes_section.dart';
import 'package:agentic_hive_frontend/presentation/overview/widgets/overview_active_runs_section.dart';
import 'package:agentic_hive_frontend/presentation/overview/widgets/overview_metrics_section.dart';
import 'package:agentic_hive_frontend/presentation/overview/widgets/overview_pending_pauses_section.dart';
import 'package:agentic_hive_frontend/presentation/overview/widgets/overview_recent_runs_section.dart';
import 'package:agentic_hive_frontend/presentation/overview/widgets/overview_usage_limits_section.dart';
import 'package:agentic_hive_frontend/presentation/workflows/node_visuals.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/shell_page_asserts.dart';
import '../pauses/fake_pause_repository.dart';
import 'fake_overview_repository.dart';
import 'fake_usage_limits_repository.dart';

void main() {
  const desktopSize = Size(1440, 900);
  const narrowDesktopSize = Size(720, 900);
  final baseTime = DateTime.utc(2026, 11, 21, 12);
  final startedEarlier = DateTime.utc(2026, 11, 21, 11, 59);
  final finishedEarlier = DateTime.utc(2026, 11, 21, 11, 59, 30);

  void configureSize(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Future<void> pumpOverviewPage(
    WidgetTester tester,
    FakeOverviewRepository overviewRepo,
    FakePauseRepository pauseRepo, {
    FakeUsageLimitsRepository? usageRepo,
    double textScale = 1.0,
  }) {
    final resolvedUsageRepo = usageRepo ?? FakeUsageLimitsRepository();
    return tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          overviewRepositoryProvider.overrideWithValue(overviewRepo),
          pauseRepositoryProvider.overrideWithValue(pauseRepo),
          usageLimitsRepositoryProvider.overrideWithValue(resolvedUsageRepo),
          overviewClockConfigProvider.overrideWithValue(
            OverviewClockConfig(now: () => baseTime),
          ),
        ],
        child: NodeVisualScope(
          registry: createNodeVisualRegistry(),
          child: MaterialApp(
            theme: HiveTheme.dark(),
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: const Scaffold(body: OverviewPage()),
          ),
        ),
      ),
    );
  }

  OverviewSnapshot emptySnapshot({
    List<RunSummary> recentRuns = const <RunSummary>[],
  }) {
    return OverviewSnapshot(
      metrics: const OverviewMetrics(
        activeRunsCount: 0,
        activeNodesCount: 0,
        pendingPausesCount: 0,
        succeededLast24hCount: 2,
        failedLast24hCount: 0,
      ),
      activeRuns: const <ActiveRunSummary>[],
      activeNodes: const <ActiveNodeSummary>[],
      pendingPauses: const <PendingPauseSummary>[],
      recentRuns: recentRuns,
    );
  }

  OverviewSnapshot activeSnapshot({
    List<RunSummary> recentRuns = const <RunSummary>[],
  }) {
    return OverviewSnapshot(
      metrics: const OverviewMetrics(
        activeRunsCount: 1,
        activeNodesCount: 1,
        pendingPausesCount: 1,
        succeededLast24hCount: 8,
        failedLast24hCount: 0,
      ),
      activeRuns: <ActiveRunSummary>[
        ActiveRunSummary(
          runId: 'run-1',
          workflowName: 'Release Pipeline',
          status: RunStatus.running,
          startedAt: startedEarlier,
          activeNodeCount: 1,
        ),
      ],
      activeNodes: <ActiveNodeSummary>[
        ActiveNodeSummary(
          runId: 'run-1',
          workflowName: 'Release Pipeline',
          nodeId: 'node-claude',
          nodeType: NodeTypeId.claudeCode,
          nodeLabel: 'Code Review',
          agentId: 'reviewer',
          agentName: 'Code Reviewer',
          status: ActiveNodeStatus.running,
          startedAt: startedEarlier,
        ),
      ],
      pendingPauses: <PendingPauseSummary>[
        PendingPauseSummary(
          pauseId: 'pause-simple',
          runId: 'run-1',
          workflowName: 'Release Pipeline',
          nodeId: 'node-approve',
          nodeLabel: 'Simple Approval',
          pauseKind: PauseKind.humanApproval,
          prompt: 'Deploy build?',
          requiresFeedback: false,
          createdAt: startedEarlier,
        ),
      ],
      recentRuns: recentRuns,
    );
  }

  List<RunSummary> makeRecentRuns(
    int count, {
    String prefix = 'Recent Workflow',
  }) {
    return List<RunSummary>.generate(
      count,
      (i) => RunSummary(
        id: 'recent-$i',
        workflowName: '$prefix $i',
        status: RunStatus.succeeded,
        startedAt: startedEarlier,
        finishedAt: finishedEarlier,
        checkpointCount: 2,
      ),
    );
  }

  HarnessUsageReport usageReport({int harnesses = 1}) {
    final allHarnesses = <HarnessUsage>[
      HarnessUsage(
        harnessId: HarnessId.codex,
        checkedAt: baseTime,
        groups: <UsageLimitGroup>[
          UsageLimitGroup(
            windows: <UsageLimitWindow>[
              UsageLimitWindow(
                id: '5h',
                durationMinutes: 300,
                usedFraction: 0.42,
                resetsAt: DateTime.utc(2026, 11, 21, 14),
              ),
              UsageLimitWindow(
                id: 'weekly',
                durationMinutes: 10080,
                usedFraction: 0.74,
                resetsAt: DateTime.utc(2026, 11, 24, 12),
              ),
            ],
          ),
        ],
      ),
      HarnessUsage(
        harnessId: HarnessId.claudeCode,
        checkedAt: baseTime,
        groups: <UsageLimitGroup>[
          UsageLimitGroup(
            windows: <UsageLimitWindow>[
              UsageLimitWindow(
                id: '5h',
                durationMinutes: 300,
                usedFraction: 0.85,
                resetsAt: DateTime.utc(2026, 11, 21, 12, 45),
              ),
            ],
          ),
        ],
      ),
      HarnessUsage(
        harnessId: HarnessId.antigravity,
        checkedAt: baseTime,
        groups: <UsageLimitGroup>[
          UsageLimitGroup(
            name: 'Gemini Models',
            windows: <UsageLimitWindow>[
              UsageLimitWindow(
                id: 'gemini-5h-extended-limit-window',
                durationMinutes: 300,
                usedFraction: 0.35,
                resetsAt: DateTime.utc(2026, 11, 21, 15),
              ),
            ],
          ),
          UsageLimitGroup(
            name: 'Claude and GPT models',
            windows: <UsageLimitWindow>[
              UsageLimitWindow(
                id: '3p-5h-extended-limit-window',
                durationMinutes: 300,
                usedFraction: 1,
                resetsAt: DateTime.utc(2026, 11, 23, 12),
                disabled: true,
              ),
            ],
          ),
        ],
      ),
    ];
    return HarnessUsageReport(harnesses: allHarnesses.take(harnesses).toList());
  }

  testWidgets('renders empty state with metrics, CTA, and recent runs', (
    tester,
  ) async {
    configureSize(tester, desktopSize);
    final recentRuns = List<RunSummary>.generate(
      5,
      (i) => RunSummary(
        id: 'recent-$i',
        workflowName: 'Recent Workflow $i',
        status: RunStatus.succeeded,
        startedAt: startedEarlier,
        finishedAt: finishedEarlier,
        checkpointCount: 2,
      ),
    );
    final overviewRepo = FakeOverviewRepository(
      initialResult: Success<OverviewSnapshot>(
        OverviewSnapshot(
          metrics: const OverviewMetrics(
            activeRunsCount: 0,
            activeNodesCount: 0,
            pendingPausesCount: 0,
            succeededLast24hCount: 5,
            failedLast24hCount: 1,
          ),
          activeRuns: const <ActiveRunSummary>[],
          activeNodes: const <ActiveNodeSummary>[],
          pendingPauses: const <PendingPauseSummary>[],
          recentRuns: recentRuns,
        ),
      ),
    );
    final pauseRepo = FakePauseRepository();
    addTearDown(() async {
      await overviewRepo.dispose();
      await pauseRepo.dispose();
    });

    await pumpOverviewPage(tester, overviewRepo, pauseRepo);
    await tester.pumpAndSettle();

    expect(find.byType(HiveEmptyState), findsOneWidget);
    expect(find.byKey(const Key('overview_empty_cta_button')), findsOneWidget);
    expect(find.byType(HiveMetricTile), findsNWidgets(5));
    expect(find.text('Recent Workflow 0'), findsOneWidget);
    expect(find.text('Recent Workflow 4'), findsOneWidget);
  });

  testWidgets(
    'renders populated layout, resolves avatars via NodeVisualRegistry with '
    'robot fallback, and gates inline pause buttons',
    (tester) async {
      configureSize(tester, desktopSize);
      final overviewRepo = FakeOverviewRepository(
        initialResult: Success<OverviewSnapshot>(
          OverviewSnapshot(
            metrics: const OverviewMetrics(
              activeRunsCount: 1,
              activeNodesCount: 2,
              pendingPausesCount: 3,
              succeededLast24hCount: 8,
              failedLast24hCount: 0,
            ),
            activeRuns: <ActiveRunSummary>[
              ActiveRunSummary(
                runId: 'run-1',
                workflowName: 'Release Pipeline',
                status: RunStatus.running,
                startedAt: startedEarlier,
                activeNodeCount: 2,
              ),
            ],
            activeNodes: <ActiveNodeSummary>[
              ActiveNodeSummary(
                runId: 'run-1',
                workflowName: 'Release Pipeline',
                nodeId: 'node-claude',
                nodeType: NodeTypeId.claudeCode,
                nodeLabel: 'Code Review',
                agentId: 'reviewer',
                agentName: 'Code Reviewer',
                status: ActiveNodeStatus.running,
                startedAt: startedEarlier,
              ),
              ActiveNodeSummary(
                runId: 'run-1',
                workflowName: 'Release Pipeline',
                nodeId: 'node-unknown',
                nodeType: 'custom.unknown_type',
                nodeLabel: 'Mystery Step',
                status: ActiveNodeStatus.paused,
                startedAt: startedEarlier,
              ),
            ],
            pendingPauses: <PendingPauseSummary>[
              PendingPauseSummary(
                pauseId: 'pause-simple',
                runId: 'run-1',
                workflowName: 'Release Pipeline',
                nodeId: 'node-approve',
                nodeLabel: 'Simple Approval',
                pauseKind: PauseKind.humanApproval,
                prompt: 'Deploy build?',
                requiresFeedback: false,
                createdAt: startedEarlier,
              ),
              PendingPauseSummary(
                pauseId: 'pause-feedback',
                runId: 'run-1',
                workflowName: 'Release Pipeline',
                nodeId: 'node-feedback',
                nodeLabel: 'Feedback Approval',
                pauseKind: PauseKind.humanApproval,
                prompt: 'Explain your decision.',
                requiresFeedback: true,
                createdAt: startedEarlier,
              ),
              PendingPauseSummary(
                pauseId: 'pause-question',
                runId: 'run-1',
                workflowName: 'Release Pipeline',
                nodeId: 'node-ask',
                nodeLabel: 'Ask Human',
                pauseKind: PauseKind.askHuman,
                prompt: 'Which target?',
                requiresFeedback: false,
                createdAt: startedEarlier,
              ),
            ],
            recentRuns: const <RunSummary>[],
          ),
        ),
      );
      final pauseRepo = FakePauseRepository();
      addTearDown(() async {
        await overviewRepo.dispose();
        await pauseRepo.dispose();
      });

      await pumpOverviewPage(tester, overviewRepo, pauseRepo);
      await tester.pumpAndSettle();

      // Active run + active nodes + avatars.
      expect(find.text('Release Pipeline'), findsWidgets);
      expect(find.text('Code Reviewer'), findsOneWidget);
      expect(find.text('Mystery Step'), findsOneWidget);

      final avatars = tester
          .widgetList<HiveAgentAvatar>(find.byType(HiveAgentAvatar))
          .toList();
      expect(avatars.length, 2);
      expect(avatars[0].visual.icon, HiveIcons.harnessClaudeCode);
      expect(avatars[1].visual.icon, HiveIcons.robot);

      // Inline Approve/Reject only for simple humanApproval without feedback.
      expect(
        find.byKey(const Key('overview_pause_approve_pause-simple')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('overview_pause_reject_pause-simple')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('overview_pause_open_pause-feedback')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('overview_pause_open_pause-question')),
        findsOneWidget,
      );

      // 409 error on inline Approve displays an inline HiveBanner on that card.
      pauseRepo.onAnswerPause = (_, _) async =>
          const FailureResult<Pause>(ConflictFailure('Already resolved'));
      await tester.tap(
        find.byKey(const Key('overview_pause_approve_pause-simple')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(HiveBanner), findsOneWidget);
    },
  );

  testWidgets(
    'stacks cleanly on narrower desktop width and shows error retry',
    (tester) async {
      configureSize(tester, narrowDesktopSize);
      final overviewRepo = FakeOverviewRepository(
        initialResult: const FailureResult<OverviewSnapshot>(
          NetworkFailure('Socket unreachable'),
        ),
      );
      final pauseRepo = FakePauseRepository();
      addTearDown(() async {
        await overviewRepo.dispose();
        await pauseRepo.dispose();
      });

      await pumpOverviewPage(tester, overviewRepo, pauseRepo);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('overview_error_retry_button')),
        findsOneWidget,
      );

      overviewRepo.nextResult = Success<OverviewSnapshot>(
        OverviewSnapshot(
          metrics: const OverviewMetrics(
            activeRunsCount: 1,
            activeNodesCount: 0,
            pendingPausesCount: 0,
            succeededLast24hCount: 0,
            failedLast24hCount: 0,
          ),
          activeRuns: <ActiveRunSummary>[
            ActiveRunSummary(
              runId: 'run-1',
              workflowName: 'Stacked Workflow',
              status: RunStatus.running,
              startedAt: baseTime,
              activeNodeCount: 0,
            ),
          ],
          activeNodes: const <ActiveNodeSummary>[],
          pendingPauses: const <PendingPauseSummary>[],
          recentRuns: const <RunSummary>[],
        ),
      );

      await tester.tap(find.byKey(const Key('overview_error_retry_button')));
      await tester.pumpAndSettle();
      expect(find.text('Stacked Workflow'), findsOneWidget);
    },
  );

  testWidgets(
    'only elapsed-duration text widgets rebuild on 1-second tick, not page, '
    'metrics, or pause cards',
    (tester) async {
      configureSize(tester, desktopSize);
      var currentTime = baseTime;
      final periodicTimers = <_FakePeriodicTimer>[];
      final overviewRepo = FakeOverviewRepository(
        initialResult: Success<OverviewSnapshot>(
          OverviewSnapshot(
            metrics: const OverviewMetrics(
              activeRunsCount: 1,
              activeNodesCount: 1,
              pendingPausesCount: 1,
              succeededLast24hCount: 0,
              failedLast24hCount: 0,
            ),
            activeRuns: <ActiveRunSummary>[
              ActiveRunSummary(
                runId: 'run-1',
                workflowName: 'Ticker Workflow',
                status: RunStatus.running,
                startedAt: startedEarlier,
                activeNodeCount: 1,
              ),
            ],
            activeNodes: <ActiveNodeSummary>[
              ActiveNodeSummary(
                runId: 'run-1',
                workflowName: 'Ticker Workflow',
                nodeId: 'node-1',
                nodeType: NodeTypeId.claudeCode,
                nodeLabel: 'Build Step',
                status: ActiveNodeStatus.running,
                startedAt: startedEarlier,
              ),
            ],
            pendingPauses: <PendingPauseSummary>[
              PendingPauseSummary(
                pauseId: 'pause-1',
                runId: 'run-1',
                workflowName: 'Ticker Workflow',
                nodeId: 'node-approve',
                nodeLabel: 'Approve Step',
                pauseKind: PauseKind.humanApproval,
                prompt: 'Continue?',
                requiresFeedback: false,
                createdAt: startedEarlier,
              ),
            ],
            recentRuns: const <RunSummary>[],
          ),
        ),
      );
      final pauseRepo = FakePauseRepository();
      addTearDown(() async {
        await overviewRepo.dispose();
        await pauseRepo.dispose();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            overviewRepositoryProvider.overrideWithValue(overviewRepo),
            pauseRepositoryProvider.overrideWithValue(pauseRepo),
            usageLimitsRepositoryProvider.overrideWithValue(
              FakeUsageLimitsRepository(),
            ),
            overviewClockConfigProvider.overrideWithValue(
              OverviewClockConfig(
                now: () => currentTime,
                createPeriodicTimer: (_, callback) {
                  final timer = _FakePeriodicTimer(callback);
                  periodicTimers.add(timer);
                  return timer;
                },
              ),
            ),
          ],
          child: NodeVisualScope(
            registry: createNodeVisualRegistry(),
            child: MaterialApp(
              theme: HiveTheme.dark(),
              localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(body: OverviewPage()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(periodicTimers, hasLength(1));
      expect(periodicTimers.single.isActive, isTrue);
      expect(find.text('1m 0s'), findsNWidgets(2));

      final metricsBefore = tester.widget<OverviewMetricsSection>(
        find.byType(OverviewMetricsSection),
      );
      final pausesBefore = tester.widget<OverviewPendingPausesSection>(
        find.byType(OverviewPendingPausesSection),
      );
      final activeRunsBefore = tester.widget<OverviewActiveRunsSection>(
        find.byType(OverviewActiveRunsSection),
      );
      final activeNodesBefore = tester.widget<OverviewActiveNodesSection>(
        find.byType(OverviewActiveNodesSection),
      );

      // Fire a 1-second tick.
      currentTime = baseTime.add(OverviewClockConfig.defaultTickInterval);
      periodicTimers.single.fire();
      await tester.pump();

      expect(find.text('1m 1s'), findsNWidgets(2));
      expect(
        identical(
          tester.widget<OverviewMetricsSection>(
            find.byType(OverviewMetricsSection),
          ),
          metricsBefore,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<OverviewPendingPausesSection>(
            find.byType(OverviewPendingPausesSection),
          ),
          pausesBefore,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<OverviewActiveRunsSection>(
            find.byType(OverviewActiveRunsSection),
          ),
          activeRunsBefore,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<OverviewActiveNodesSection>(
            find.byType(OverviewActiveNodesSection),
          ),
          activeNodesBefore,
        ),
        isTrue,
      );
    },
  );

  testWidgets(
    'pending-pauses live region is absent on first build and announces on '
    'count change',
    (tester) async {
      configureSize(tester, desktopSize);
      final overviewRepo = FakeOverviewRepository(
        initialResult: const Success<OverviewSnapshot>(
          OverviewSnapshot(
            metrics: OverviewMetrics(
              activeRunsCount: 0,
              activeNodesCount: 0,
              pendingPausesCount: 0,
              succeededLast24hCount: 0,
              failedLast24hCount: 0,
            ),
            activeRuns: <ActiveRunSummary>[],
            activeNodes: <ActiveNodeSummary>[],
            pendingPauses: <PendingPauseSummary>[],
            recentRuns: <RunSummary>[],
          ),
        ),
      );
      final pauseRepo = FakePauseRepository();
      addTearDown(() async {
        await overviewRepo.dispose();
        await pauseRepo.dispose();
      });

      await pumpOverviewPage(tester, overviewRepo, pauseRepo);
      await tester.pumpAndSettle();

      // Not present / not announcing on first build.
      expect(
        find.byKey(const Key('overview_metric_pending_pauses_live_region')),
        findsNothing,
      );

      // Update snapshot so pendingPausesCount changes from 0 -> 1.
      overviewRepo.nextResult = Success<OverviewSnapshot>(
        OverviewSnapshot(
          metrics: const OverviewMetrics(
            activeRunsCount: 1,
            activeNodesCount: 0,
            pendingPausesCount: 1,
            succeededLast24hCount: 0,
            failedLast24hCount: 0,
          ),
          activeRuns: <ActiveRunSummary>[
            ActiveRunSummary(
              runId: 'run-1',
              workflowName: 'Release Pipeline',
              status: RunStatus.paused,
              startedAt: startedEarlier,
              activeNodeCount: 0,
            ),
          ],
          activeNodes: const <ActiveNodeSummary>[],
          pendingPauses: <PendingPauseSummary>[
            PendingPauseSummary(
              pauseId: 'pause-1',
              runId: 'run-1',
              workflowName: 'Release Pipeline',
              nodeId: 'node-approve',
              nodeLabel: 'Approve',
              pauseKind: PauseKind.humanApproval,
              prompt: 'Ship?',
              requiresFeedback: false,
              createdAt: startedEarlier,
            ),
          ],
          recentRuns: const <RunSummary>[],
        ),
      );

      await tester.tap(find.byKey(const Key('overview_refresh_button')));
      await tester.pumpAndSettle();

      final liveRegionFinder = find.byKey(
        const Key('overview_metric_pending_pauses_live_region'),
      );
      expect(liveRegionFinder, findsOneWidget);
      final semantics = tester.getSemantics(liveRegionFinder);
      expect(semantics.flagsCollection.isLiveRegion, isTrue);
      expect(semantics.label, contains('Pending pauses: 1'));
    },
  );

  testWidgets(
    'permissionRequest pause shows Open button (no inline approve/reject) and opens /pauses',
    (tester) async {
      configureSize(tester, desktopSize);
      final overviewRepo = FakeOverviewRepository(
        initialResult: Success<OverviewSnapshot>(
          OverviewSnapshot(
            metrics: const OverviewMetrics(
              activeRunsCount: 1,
              activeNodesCount: 0,
              pendingPausesCount: 1,
              succeededLast24hCount: 0,
              failedLast24hCount: 0,
            ),
            activeRuns: const <ActiveRunSummary>[],
            activeNodes: const <ActiveNodeSummary>[],
            pendingPauses: <PendingPauseSummary>[
              PendingPauseSummary(
                pauseId: 'pause-perm',
                runId: 'run-7',
                workflowName: 'Ship feature',
                nodeId: 'node-impl',
                nodeLabel: 'Implementer',
                pauseKind: PauseKind.permissionRequest,
                prompt: '',
                requiresFeedback: false,
                createdAt: startedEarlier,
              ),
            ],
            recentRuns: const <RunSummary>[],
          ),
        ),
      );
      final pauseRepo = FakePauseRepository();
      addTearDown(() async {
        await overviewRepo.dispose();
        await pauseRepo.dispose();
      });

      final router = GoRouter(
        routes: <RouteBase>[
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: OverviewPage()),
          ),
          GoRoute(
            path: '/pauses',
            builder: (_, _) => const Scaffold(
              body: Text('pauses-destination', key: Key('pauses_destination')),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            overviewRepositoryProvider.overrideWithValue(overviewRepo),
            pauseRepositoryProvider.overrideWithValue(pauseRepo),
            usageLimitsRepositoryProvider.overrideWithValue(
              FakeUsageLimitsRepository(),
            ),
            overviewClockConfigProvider.overrideWithValue(
              OverviewClockConfig(now: () => baseTime),
            ),
          ],
          child: NodeVisualScope(
            registry: createNodeVisualRegistry(),
            child: MaterialApp.router(
              theme: HiveTheme.dark(),
              localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              routerConfig: router,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('overview_pause_approve_pause-perm')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('overview_pause_reject_pause-perm')),
        findsNothing,
      );
      final openBtn = find.byKey(const Key('overview_pause_open_pause-perm'));
      expect(openBtn, findsOneWidget);

      await tester.tap(openBtn);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pauses_destination')), findsOneWidget);
    },
  );

  testWidgets(
    'wide empty state places usage limits beside metrics and recent runs '
    'below it',
    (tester) async {
      configureSize(tester, desktopSize);
      final overviewRepo = FakeOverviewRepository(
        initialResult: Success<OverviewSnapshot>(
          emptySnapshot(recentRuns: makeRecentRuns(3)),
        ),
      );
      final pauseRepo = FakePauseRepository();
      final usageRepo = FakeUsageLimitsRepository(
        nextResult: Success<HarnessUsageReport>(usageReport()),
      );
      addTearDown(() async {
        await overviewRepo.dispose();
        await pauseRepo.dispose();
      });

      await pumpOverviewPage(
        tester,
        overviewRepo,
        pauseRepo,
        usageRepo: usageRepo,
      );
      await tester.pump();
      await tester.pump();

      final metrics = tester.getRect(find.byType(OverviewMetricsSection));
      final usage = tester.getRect(find.byType(OverviewUsageLimitsSection));
      final recent = tester.getRect(find.byType(OverviewRecentRunsSection));
      final empty = tester.getRect(find.byType(HiveEmptyState));

      expect(usage.top, metrics.top);
      expect(usage.left, greaterThan(metrics.right));
      expect(recent.top, greaterThan(usage.bottom));
      expect(recent.left, usage.left);
      expect(empty.top, greaterThan(metrics.bottom));
      expect(empty.left, metrics.left);
      expect(metrics.width / usage.width, closeTo(1.5, 0.05));
    },
  );

  testWidgets(
    'wide empty state keeps usage limits in right column while loading',
    (tester) async {
      configureSize(tester, desktopSize);
      final overviewRepo = FakeOverviewRepository(
        initialResult: Success<OverviewSnapshot>(emptySnapshot()),
      );
      final pauseRepo = FakePauseRepository();
      final usageRepo = FakeUsageLimitsRepository(
        pendingCompleter: Completer<Result<HarnessUsageReport>>(),
      );
      addTearDown(() async {
        await overviewRepo.dispose();
        await pauseRepo.dispose();
      });

      await pumpOverviewPage(
        tester,
        overviewRepo,
        pauseRepo,
        usageRepo: usageRepo,
      );
      await tester.pump();
      await tester.pump();

      final metrics = tester.getRect(find.byType(OverviewMetricsSection));
      final usage = tester.getRect(find.byType(OverviewUsageLimitsSection));

      expect(usage.top, metrics.top);
      expect(usage.left, greaterThan(metrics.right));
    },
  );

  testWidgets(
    'wide active state places usage limits below metrics in the right column',
    (tester) async {
      configureSize(tester, desktopSize);
      final overviewRepo = FakeOverviewRepository(
        initialResult: Success<OverviewSnapshot>(
          activeSnapshot(recentRuns: makeRecentRuns(2)),
        ),
      );
      final pauseRepo = FakePauseRepository();
      final usageRepo = FakeUsageLimitsRepository(
        nextResult: Success<HarnessUsageReport>(usageReport()),
      );
      addTearDown(() async {
        await overviewRepo.dispose();
        await pauseRepo.dispose();
      });

      await pumpOverviewPage(
        tester,
        overviewRepo,
        pauseRepo,
        usageRepo: usageRepo,
      );
      await tester.pump();
      await tester.pump();

      final metrics = tester.getRect(find.byType(OverviewMetricsSection));
      final usage = tester.getRect(find.byType(OverviewUsageLimitsSection));
      final activeRuns = tester.getRect(find.byType(OverviewActiveRunsSection));

      expect(usage.left, metrics.left);
      expect(usage.top, greaterThan(metrics.bottom));
      expect(usage.left, greaterThan(activeRuns.right));
      expect(usage.width, metrics.width);
    },
  );

  testWidgets('narrow layouts keep the stacked order', (tester) async {
    configureSize(tester, narrowDesktopSize);

    final emptyOverviewRepo = FakeOverviewRepository(
      initialResult: Success<OverviewSnapshot>(
        emptySnapshot(recentRuns: makeRecentRuns(2)),
      ),
    );
    final emptyPauseRepo = FakePauseRepository();
    final emptyUsageRepo = FakeUsageLimitsRepository(
      nextResult: Success<HarnessUsageReport>(usageReport()),
    );
    addTearDown(() async {
      await emptyOverviewRepo.dispose();
      await emptyPauseRepo.dispose();
    });

    await pumpOverviewPage(
      tester,
      emptyOverviewRepo,
      emptyPauseRepo,
      usageRepo: emptyUsageRepo,
    );
    await tester.pumpAndSettle();

    final eMetrics = tester.getRect(find.byType(OverviewMetricsSection));
    final eUsage = tester.getRect(find.byType(OverviewUsageLimitsSection));
    final eEmpty = tester.getRect(find.byType(HiveEmptyState));
    final eRecent = tester.getRect(find.byType(OverviewRecentRunsSection));

    expect(eUsage.top, greaterThan(eMetrics.bottom));
    expect(eEmpty.top, greaterThan(eUsage.bottom));
    expect(eRecent.top, greaterThan(eEmpty.bottom));
    expect(eUsage.left, eMetrics.left);
    expect(eEmpty.left, eMetrics.left);
    expect(eRecent.left, eMetrics.left);

    final activeOverviewRepo = FakeOverviewRepository(
      initialResult: Success<OverviewSnapshot>(
        activeSnapshot(recentRuns: makeRecentRuns(2)),
      ),
    );
    final activePauseRepo = FakePauseRepository();
    final activeUsageRepo = FakeUsageLimitsRepository(
      nextResult: Success<HarnessUsageReport>(usageReport()),
    );
    addTearDown(() async {
      await activeOverviewRepo.dispose();
      await activePauseRepo.dispose();
    });

    await pumpOverviewPage(
      tester,
      activeOverviewRepo,
      activePauseRepo,
      usageRepo: activeUsageRepo,
    );
    await tester.pumpAndSettle();

    final aPauses = tester.getRect(find.byType(OverviewPendingPausesSection));
    final aMetrics = tester.getRect(find.byType(OverviewMetricsSection));
    final aUsage = tester.getRect(find.byType(OverviewUsageLimitsSection));
    final aActiveRuns = tester.getRect(find.byType(OverviewActiveRunsSection));
    final aActiveNodes = tester.getRect(
      find.byType(OverviewActiveNodesSection),
    );
    final aRecent = tester.getRect(find.byType(OverviewRecentRunsSection));

    expect(aMetrics.top, greaterThan(aPauses.bottom));
    expect(aUsage.top, greaterThan(aMetrics.bottom));
    expect(aActiveRuns.top, greaterThan(aUsage.bottom));
    expect(aActiveNodes.top, greaterThan(aActiveRuns.bottom));
    expect(aRecent.top, greaterThan(aActiveNodes.bottom));
  });

  testWidgets(
    'wide empty state collapses to full width when right column is empty',
    (tester) async {
      configureSize(tester, desktopSize);

      final variants = <FakeUsageLimitsRepository>[
        FakeUsageLimitsRepository(),
        FakeUsageLimitsRepository(
          nextResult: const FailureResult<HarnessUsageReport>(
            NetworkFailure('offline'),
          ),
        ),
      ];

      for (final usageRepo in variants) {
        final overviewRepo = FakeOverviewRepository(
          initialResult: Success<OverviewSnapshot>(emptySnapshot()),
        );
        final pauseRepo = FakePauseRepository();

        await pumpOverviewPage(
          tester,
          overviewRepo,
          pauseRepo,
          usageRepo: usageRepo,
        );
        await tester.pumpAndSettle();

        expect(find.byType(OverviewUsageLimitsSection), findsNothing);
        final metrics = tester.getRect(find.byType(OverviewMetricsSection));
        final empty = tester.getRect(find.byType(HiveEmptyState));
        final scrollView = find.byType(SingleChildScrollView);
        final contentWidth = tester.getSize(scrollView).width;

        expect(metrics.width, contentWidth);
        expect(empty.width, contentWidth);

        await overviewRepo.dispose();
        await pauseRepo.dispose();
      }
    },
  );

  testWidgets(
    'wide empty state keeps two columns when only usage limits or only '
    'recent runs is present',
    (tester) async {
      configureSize(tester, desktopSize);

      final variants =
          <({bool hasUsage, bool hasRecent, Type rightSectionType})>[
            (
              hasUsage: true,
              hasRecent: false,
              rightSectionType: OverviewUsageLimitsSection,
            ),
            (
              hasUsage: false,
              hasRecent: true,
              rightSectionType: OverviewRecentRunsSection,
            ),
          ];

      for (final variant in variants) {
        final overviewRepo = FakeOverviewRepository(
          initialResult: Success<OverviewSnapshot>(
            emptySnapshot(
              recentRuns: variant.hasRecent
                  ? makeRecentRuns(2)
                  : const <RunSummary>[],
            ),
          ),
        );
        final pauseRepo = FakePauseRepository();
        final usageRepo = FakeUsageLimitsRepository(
          nextResult: Success<HarnessUsageReport>(
            variant.hasUsage
                ? usageReport()
                : const HarnessUsageReport(harnesses: <HarnessUsage>[]),
          ),
        );

        await pumpOverviewPage(
          tester,
          overviewRepo,
          pauseRepo,
          usageRepo: usageRepo,
        );
        await tester.pumpAndSettle();

        final scrollView = find.byType(SingleChildScrollView);
        final contentWidth = tester.getSize(scrollView).width;
        final metrics = tester.getRect(find.byType(OverviewMetricsSection));
        final rightSection = tester.getRect(
          find.byType(variant.rightSectionType),
        );

        expect(metrics.width, lessThan(contentWidth));
        expect(rightSection.left, greaterThan(metrics.right));
        expect(rightSection.top, metrics.top);

        await overviewRepo.dispose();
        await pauseRepo.dispose();
      }
    },
  );

  testWidgets('no overflow at the 960 px breakpoint', (tester) async {
    configureSize(tester, const Size(1024, 900));

    for (final textScale in <double>[1, 2]) {
      for (final isActive in <bool>[false, true]) {
        final recent = makeRecentRuns(
          5,
          prefix: 'Very Long Workflow Execution Pipeline Name',
        );
        final snapshot = isActive
            ? activeSnapshot(recentRuns: recent)
            : emptySnapshot(recentRuns: recent);
        final overviewRepo = FakeOverviewRepository(
          initialResult: Success<OverviewSnapshot>(snapshot),
        );
        final pauseRepo = FakePauseRepository();
        final usageRepo = FakeUsageLimitsRepository(
          nextResult: Success<HarnessUsageReport>(usageReport(harnesses: 3)),
        );

        await pumpOverviewPage(
          tester,
          overviewRepo,
          pauseRepo,
          usageRepo: usageRepo,
          textScale: textScale,
        );
        await tester.pumpAndSettle();

        final usage = tester.getRect(find.byType(OverviewUsageLimitsSection));
        if (isActive) {
          final activeRuns = tester.getRect(
            find.byType(OverviewActiveRunsSection),
          );
          expect(usage.left, greaterThan(activeRuns.right));
        } else {
          final metrics = tester.getRect(find.byType(OverviewMetricsSection));
          expect(usage.left, greaterThan(metrics.right));
        }
        expect(tester.takeException(), isNull);

        await overviewRepo.dispose();
        await pauseRepo.dispose();
      }
    }
  });

  testWidgets(
    'refresh button triggers usage refresh=true and shows loading while '
    'pending',
    (tester) async {
      configureSize(tester, desktopSize);
      final overviewRepo = FakeOverviewRepository(
        initialResult: const Success<OverviewSnapshot>(
          OverviewSnapshot(
            metrics: OverviewMetrics(
              activeRunsCount: 0,
              activeNodesCount: 0,
              pendingPausesCount: 0,
              succeededLast24hCount: 1,
              failedLast24hCount: 0,
            ),
            activeRuns: <ActiveRunSummary>[],
            activeNodes: <ActiveNodeSummary>[],
            pendingPauses: <PendingPauseSummary>[],
            recentRuns: <RunSummary>[],
          ),
        ),
      );
      final pauseRepo = FakePauseRepository();
      final report = HarnessUsageReport(
        harnesses: <HarnessUsage>[
          HarnessUsage(
            harnessId: HarnessId.codex,
            checkedAt: baseTime,
            groups: const <UsageLimitGroup>[
              UsageLimitGroup(
                windows: <UsageLimitWindow>[
                  UsageLimitWindow(
                    id: '5h',
                    durationMinutes: 300,
                    usedFraction: 0.5,
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      final usageRepo = FakeUsageLimitsRepository(
        nextResult: Success<HarnessUsageReport>(report),
      );
      addTearDown(() async {
        await overviewRepo.dispose();
        await pauseRepo.dispose();
      });

      await pumpOverviewPage(
        tester,
        overviewRepo,
        pauseRepo,
        usageRepo: usageRepo,
      );
      await tester.pump();
      await tester.pump();

      final completer = Completer<Result<HarnessUsageReport>>();
      usageRepo.pendingCompleter = completer;

      await tester.tap(find.byKey(const Key('overview_refresh_button')));
      await tester.pump();

      expect(usageRepo.refreshCalls, <bool>[false, true]);
      expect(overviewRepo.getOverviewCalls, greaterThanOrEqualTo(2));
      // Overview snapshot resolves immediately; top Refresh button loading
      // reflects only overviewControllerProvider.isRefreshing, not usage.
      await tester.pump();
      final refreshButton = tester.widget<HiveButton>(
        find.byKey(const Key('overview_refresh_button')),
      );
      expect(refreshButton.loading, isFalse);

      completer.complete(Success<HarnessUsageReport>(report));
      await tester.pumpAndSettle();
      final doneButton = tester.widget<HiveButton>(
        find.byKey(const Key('overview_refresh_button')),
      );
      expect(doneButton.loading, isFalse);
    },
  );

  testWidgets(
    'harness with isRefreshing shows loading card button while top button is '
    'not loading',
    (tester) async {
      configureSize(tester, desktopSize);
      final overviewRepo = FakeOverviewRepository(
        initialResult: Success<OverviewSnapshot>(emptySnapshot()),
      );
      final pauseRepo = FakePauseRepository();
      final report = HarnessUsageReport(
        harnesses: <HarnessUsage>[
          HarnessUsage(
            harnessId: HarnessId.codex,
            checkedAt: baseTime,
            isRefreshing: true,
            groups: const <UsageLimitGroup>[],
          ),
        ],
      );
      final usageRepo = FakeUsageLimitsRepository(
        nextResult: Success<HarnessUsageReport>(report),
      );
      addTearDown(() async {
        await overviewRepo.dispose();
        await pauseRepo.dispose();
      });

      await pumpOverviewPage(
        tester,
        overviewRepo,
        pauseRepo,
        usageRepo: usageRepo,
      );
      await tester.pump();
      await tester.pump();

      final topButton = tester.widget<HiveButton>(
        find.byKey(const Key('overview_refresh_button')),
      );
      expect(topButton.loading, isFalse);

      final cardButton = tester.widget<HiveIconButton>(
        find.byKey(const Key('usage_limits_refresh_codex')),
      );
      expect(cardButton.loading, isTrue);
    },
  );

  testWidgets(
    'remounting OverviewPage keeps usage data without showing HiveSpinner '
    'again',
    (tester) async {
      configureSize(tester, desktopSize);
      final overviewRepo = FakeOverviewRepository(
        initialResult: Success<OverviewSnapshot>(emptySnapshot()),
      );
      final pauseRepo = FakePauseRepository();
      final report = HarnessUsageReport(
        harnesses: <HarnessUsage>[
          HarnessUsage(
            harnessId: HarnessId.codex,
            checkedAt: baseTime,
            groups: const <UsageLimitGroup>[],
          ),
        ],
      );
      final usageRepo = FakeUsageLimitsRepository(
        nextResult: Success<HarnessUsageReport>(report),
      );
      addTearDown(() async {
        await overviewRepo.dispose();
        await pauseRepo.dispose();
      });

      final showOverview = ValueNotifier<bool>(true);
      addTearDown(showOverview.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            overviewRepositoryProvider.overrideWithValue(overviewRepo),
            pauseRepositoryProvider.overrideWithValue(pauseRepo),
            usageLimitsRepositoryProvider.overrideWithValue(usageRepo),
            overviewClockConfigProvider.overrideWithValue(
              OverviewClockConfig(now: () => baseTime),
            ),
          ],
          child: NodeVisualScope(
            registry: createNodeVisualRegistry(),
            child: MaterialApp(
              theme: HiveTheme.dark(),
              localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Consumer(
                  builder: (_, ref, _) {
                    // Keep overviewControllerProvider alive while OverviewPage
                    // unmounts so remounting renders _OverviewBody immediately.
                    ref.watch(overviewControllerProvider);
                    return ValueListenableBuilder<bool>(
                      valueListenable: showOverview,
                      builder: (_, visible, _) => visible
                          ? const OverviewPage()
                          : const SizedBox.shrink(),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('usage_limits_card_codex')), findsOneWidget);

      showOverview.value = false;
      await tester.pump();
      expect(find.byType(OverviewPage), findsNothing);

      showOverview.value = true;
      await tester.pump();

      expect(
        find.descendant(
          of: find.byKey(const Key('overview_usage_limits_section')),
          matching: find.byType(HiveSpinner),
        ),
        findsNothing,
      );
      expect(find.byKey(const Key('usage_limits_card_codex')), findsOneWidget);
    },
  );

  testWidgets('1-minute ticker updates relative age from 2m ago to 3m ago', (
    tester,
  ) async {
    configureSize(tester, desktopSize);
    final overviewRepo = FakeOverviewRepository(
      initialResult: Success<OverviewSnapshot>(emptySnapshot()),
    );
    final pauseRepo = FakePauseRepository();
    var currentNow = DateTime.utc(2026, 11, 21, 12, 2);
    _FakePeriodicTimer? ticker;
    final report = HarnessUsageReport(
      harnesses: <HarnessUsage>[
        HarnessUsage(
          harnessId: HarnessId.codex,
          checkedAt: baseTime,
          groups: const <UsageLimitGroup>[],
        ),
      ],
    );
    final usageRepo = FakeUsageLimitsRepository(
      nextResult: Success<HarnessUsageReport>(report),
    );
    addTearDown(() async {
      await overviewRepo.dispose();
      await pauseRepo.dispose();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          overviewRepositoryProvider.overrideWithValue(overviewRepo),
          pauseRepositoryProvider.overrideWithValue(pauseRepo),
          usageLimitsRepositoryProvider.overrideWithValue(usageRepo),
          overviewClockConfigProvider.overrideWithValue(
            OverviewClockConfig(
              now: () => currentNow,
              createPeriodicTimer: (duration, callback) {
                final timer = _FakePeriodicTimer(callback);
                if (duration == usageAgeTickInterval) {
                  ticker = timer;
                }
                return timer;
              },
            ),
          ),
        ],
        child: NodeVisualScope(
          registry: createNodeVisualRegistry(),
          child: MaterialApp(
            theme: HiveTheme.dark(),
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: OverviewPage()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Updated 2m ago'), findsOneWidget);
    expect(ticker, isNotNull);

    currentNow = DateTime.utc(2026, 11, 21, 12, 3);
    ticker!.fire();
    await tester.pump();

    expect(find.text('Updated 3m ago'), findsOneWidget);
  });

  testWidgets(
    'usage limits error hides section while rest of Overview renders',
    (tester) async {
      configureSize(tester, desktopSize);
      final overviewRepo = FakeOverviewRepository(
        initialResult: const Success<OverviewSnapshot>(
          OverviewSnapshot(
            metrics: OverviewMetrics(
              activeRunsCount: 0,
              activeNodesCount: 0,
              pendingPausesCount: 0,
              succeededLast24hCount: 3,
              failedLast24hCount: 0,
            ),
            activeRuns: <ActiveRunSummary>[],
            activeNodes: <ActiveNodeSummary>[],
            pendingPauses: <PendingPauseSummary>[],
            recentRuns: <RunSummary>[],
          ),
        ),
      );
      final pauseRepo = FakePauseRepository();
      final usageRepo = FakeUsageLimitsRepository(
        nextResult: const FailureResult<HarnessUsageReport>(
          NetworkFailure('offline'),
        ),
      );
      addTearDown(() async {
        await overviewRepo.dispose();
        await pauseRepo.dispose();
      });

      await pumpOverviewPage(
        tester,
        overviewRepo,
        pauseRepo,
        usageRepo: usageRepo,
      );
      await tester.pump();
      await tester.pump();

      expect(find.byType(OverviewMetricsSection), findsOneWidget);
      expect(find.byType(OverviewUsageLimitsSection), findsNothing);
      expect(find.text('Usage limits'), findsNothing);
    },
  );

  testWidgets(
    'OverviewPage wraps in HivePage with single space3 inset (no double pad)',
    (tester) async {
      configureSize(tester, desktopSize);
      final overviewRepo = FakeOverviewRepository();
      final pauseRepo = FakePauseRepository();
      await pumpOverviewPage(tester, overviewRepo, pauseRepo);
      await tester.pumpAndSettle();

      expectHivePageInset(tester, find.byType(HivePageHeader));
    },
  );

  testWidgets('OverviewPage renders without overflow at 800x700', (
    tester,
  ) async {
    configureSize(tester, const Size(800, 700));
    final overviewRepo = FakeOverviewRepository();
    final pauseRepo = FakePauseRepository();
    await pumpOverviewPage(tester, overviewRepo, pauseRepo);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('freezes paused run and node durations while running ticks and '
      'recent run excludes pauses', (tester) async {
    configureSize(tester, const Size(1440, 900));
    final t0 = DateTime.utc(2026, 11, 21, 10);
    var currentTime = DateTime.utc(2026, 11, 21, 10, 0, 40);
    final periodicTimers = <_FakePeriodicTimer>[];

    final overviewRepo = FakeOverviewRepository(
      initialResult: Success(
        OverviewSnapshot(
          metrics: const OverviewMetrics(
            activeRunsCount: 2,
            activeNodesCount: 2,
            pendingPausesCount: 1,
            succeededLast24hCount: 1,
            failedLast24hCount: 0,
          ),
          activeRuns: [
            ActiveRunSummary(
              runId: 'run-paused',
              workflowName: 'Paused Flow',
              status: RunStatus.paused,
              startedAt: t0,
              activeNodeCount: 1,
              pausedDurationMs: 5000,
              pausedSince: DateTime.utc(2026, 11, 21, 10, 0, 25),
            ),
            ActiveRunSummary(
              runId: 'run-running',
              workflowName: 'Running Flow',
              status: RunStatus.running,
              startedAt: t0,
              activeNodeCount: 0,
            ),
          ],
          activeNodes: [
            ActiveNodeSummary(
              runId: 'run-paused',
              workflowName: 'Paused Flow',
              nodeId: 'ask',
              nodeType: NodeTypeId.claudeCode,
              nodeLabel: 'Ask Node',
              status: ActiveNodeStatus.paused,
              startedAt: t0,
              pausedDurationMs: 10000,
              pausedSince: DateTime.utc(2026, 11, 21, 10, 0, 30),
            ),
            ActiveNodeSummary(
              runId: 'run-paused',
              workflowName: 'Paused Flow',
              nodeId: 'gate',
              nodeType: NodeTypeId.humanApproval,
              nodeLabel: 'Approval Gate',
              status: ActiveNodeStatus.paused,
              startedAt: DateTime.utc(2026, 11, 21, 10, 0, 15),
              pausedSince: DateTime.utc(2026, 11, 21, 10, 0, 15),
            ),
          ],
          pendingPauses: const [],
          recentRuns: [
            RunSummary(
              id: 'run-done',
              workflowName: 'Recent Flow',
              status: RunStatus.succeeded,
              startedAt: t0,
              finishedAt: DateTime.utc(2026, 11, 21, 10, 1, 30),
              checkpointCount: 2,
              pausedDurationMs: 30000,
            ),
          ],
        ),
      ),
    );
    final pauseRepo = FakePauseRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          overviewRepositoryProvider.overrideWithValue(overviewRepo),
          pauseRepositoryProvider.overrideWithValue(pauseRepo),
          usageLimitsRepositoryProvider.overrideWithValue(
            FakeUsageLimitsRepository(),
          ),
          overviewClockConfigProvider.overrideWithValue(
            OverviewClockConfig(
              now: () => currentTime,
              createPeriodicTimer: (_, callback) {
                final timer = _FakePeriodicTimer(callback);
                periodicTimers.add(timer);
                return timer;
              },
            ),
          ),
        ],
        child: NodeVisualScope(
          registry: createNodeVisualRegistry(),
          child: MaterialApp(
            theme: HiveTheme.dark(),
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: OverviewPage()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('20s'), findsNWidgets(2));
    expect(find.text('40s'), findsOneWidget);
    expect(find.text('0s'), findsOneWidget);
    expect(find.text('1m 0s'), findsOneWidget);

    currentTime = DateTime.utc(2026, 11, 21, 10, 0, 50);
    periodicTimers.single.fire();
    await tester.pump();

    expect(find.text('20s'), findsNWidgets(2));
    expect(find.text('50s'), findsOneWidget);
    expect(find.text('40s'), findsNothing);
    expect(find.text('0s'), findsOneWidget);
    expect(find.text('1m 0s'), findsOneWidget);
  });
}

final class _FakePeriodicTimer implements Timer {
  new(this._callback);

  final void Function(Timer) _callback;
  bool _active = true;

  void fire() {
    if (!_active) return;
    _callback(this);
  }

  @override
  void cancel() {
    _active = false;
  }

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;
}
