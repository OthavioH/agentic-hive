import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/agents/agent_repository.dart';
import 'package:agentic_hive_backend/src/domain/overview/overview_repository.dart';
import 'package:agentic_hive_backend/src/domain/pauses/pause_repository.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_event_repository.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// [OverviewRepository] that aggregates [OverviewSnapshot] from the existing
/// [RunRepository], [RunEventRepository], [PauseRepository], and
/// [AgentRepository].
final class RepositoryOverviewRepository implements OverviewRepository {
  /// Creates an overview repository over the existing domain repositories.
  const new({
    required this._runs,
    required this._events,
    required this._pauses,
    required this._agents,
  });

  static const int _recentRunsLimit = 5;
  static const int _pausePageSize = 200;

  final RunRepository _runs;
  final RunEventRepository _events;
  final PauseRepository _pauses;
  final AgentRepository _agents;

  @override
  Future<Result<OverviewSnapshot>> getSnapshot({required DateTime now}) async {
    final utcNow = now.toUtc();
    final cutoff24h = utcNow.subtract(const Duration(hours: 24));

    final activeRunRecords = <Run>[];
    for (final status in RunStatus.values.where((s) => s.isRunningOrPaused)) {
      final result = await _runs.listByStatus(status);
      if (result case FailureResult<List<Run>>(:final failure)) {
        return FailureResult(failure);
      }
      activeRunRecords.addAll(result.valueOrNull!);
    }
    activeRunRecords.sort(_compareActiveRuns);

    final pendingPausesResult = await _loadPauses(status: PauseStatus.pending);
    if (pendingPausesResult case FailureResult<List<Pause>>(:final failure)) {
      return FailureResult(failure);
    }
    final pendingPauseRecords = pendingPausesResult.valueOrNull!
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    final agentsResult = await _agents.list();
    if (agentsResult case FailureResult<List<AgentSummary>>(:final failure)) {
      return FailureResult(failure);
    }
    final agentNamesById = <String, String>{
      for (final agent in agentsResult.valueOrNull!) agent.id: agent.name,
    };

    final activeRunIds = activeRunRecords
        .map((run) => run.id)
        .toList(growable: false);
    final executingNodesResult = await _events.findExecutingNodesForRuns(
      activeRunIds,
    );
    if (executingNodesResult
        case FailureResult<Map<String, Map<String, DateTime>>>(
          :final failure,
        )) {
      return FailureResult(failure);
    }
    final executingByRunId = executingNodesResult.valueOrNull!;

    final activeNodes = <ActiveNodeSummary>[];
    final activeNodeCountByRunId = <String, int>{};

    for (final run in activeRunRecords) {
      final runPausesResult = await _loadPauses(runId: run.id);
      if (runPausesResult case FailureResult<List<Pause>>(:final failure)) {
        return FailureResult(failure);
      }
      final allRunPauses = runPausesResult.valueOrNull!;
      final pausesByNodeId = <String, List<Pause>>{};
      final pendingByNodeId = <String, List<Pause>>{};
      for (final pause in allRunPauses) {
        pausesByNodeId.putIfAbsent(pause.nodeId, () => <Pause>[]).add(pause);
        if (pause.status == PauseStatus.pending) {
          pendingByNodeId.putIfAbsent(pause.nodeId, () => <Pause>[]).add(pause);
        }
      }

      final nodesById = <String, WorkflowNode>{
        for (final node in run.workflowDefinition.nodes) node.id: node,
      };
      final executingNodes =
          executingByRunId[run.id] ?? const <String, DateTime>{};
      final seenNodeIds = <String>{};

      // Pending-pause nodes first (sorted by earliest pending pause), then
      // remaining executing nodes.
      final pendingNodeEntries = pendingByNodeId.entries.toList()
        ..sort((a, b) {
          final aMin = a.value
              .map((p) => p.createdAt)
              .reduce((x, y) => x.isBefore(y) ? x : y);
          final bMin = b.value
              .map((p) => p.createdAt)
              .reduce((x, y) => x.isBefore(y) ? x : y);
          return aMin.compareTo(bMin);
        });

      final orderedNodeIds = <String>[
        for (final entry in pendingNodeEntries)
          if (seenNodeIds.add(entry.key)) entry.key,
        for (final nodeId in executingNodes.keys)
          if (seenNodeIds.add(nodeId)) nodeId,
      ];

      for (final nodeId in orderedNodeIds) {
        final nodePauses = pausesByNodeId[nodeId] ?? const <Pause>[];
        final pendingNodePauses = pendingByNodeId[nodeId] ?? const <Pause>[];
        final earliestPending = pendingNodePauses.isEmpty
            ? null
            : pendingNodePauses
                  .map((p) => p.createdAt.toUtc())
                  .reduce((x, y) => x.isBefore(y) ? x : y);
        final startedAt = (executingNodes[nodeId] ?? earliestPending)!.toUtc();

        final pauseAccounting = _mergePauseIntervals(
          pauses: nodePauses,
          startedAt: startedAt,
        );
        final workflowNode = nodesById[nodeId];
        final agentId = _extractAgentId(workflowNode);
        final isPaused = pauseAccounting.pausedSince != null;
        final fallbackPause = pendingNodePauses.firstOrNull;

        activeNodes.add(
          ActiveNodeSummary(
            runId: run.id,
            workflowName: run.workflowName,
            nodeId: nodeId,
            nodeType:
                workflowNode?.type ??
                (fallbackPause != null ? NodeTypeId.humanApproval : ''),
            nodeLabel:
                workflowNode?.label ?? fallbackPause?.nodeLabel ?? nodeId,
            agentId: agentId,
            agentName: agentId == null ? null : agentNamesById[agentId],
            status: isPaused
                ? ActiveNodeStatus.paused
                : ActiveNodeStatus.running,
            startedAt: startedAt,
            pausedDurationMs: pauseAccounting.pausedDurationMs,
            pausedSince: pauseAccounting.pausedSince,
          ),
        );
      }

      activeNodeCountByRunId[run.id] = seenNodeIds.length;
    }

    activeNodes.sort(_compareActiveNodes);

    final activeRuns = activeRunRecords
        .map(
          (run) => ActiveRunSummary(
            runId: run.id,
            workflowId: run.workflowId,
            workflowName: run.workflowName,
            status: run.status,
            startedAt: run.startedAt,
            activeNodeCount: activeNodeCountByRunId[run.id] ?? 0,
            pausedDurationMs: run.pausedDurationMs,
            pausedSince: run.pausedSince,
          ),
        )
        .toList(growable: false);

    final pendingPauses = pendingPauseRecords
        .map(
          (pause) => PendingPauseSummary(
            pauseId: pause.id,
            runId: pause.runId,
            workflowName: pause.workflowName,
            nodeId: pause.nodeId,
            nodeLabel: pause.nodeLabel,
            pauseKind: pause.kind,
            prompt: _pausePrompt(pause),
            // Pause only models optional `allowFeedback` and has no
            // required-feedback concept; keep `false` until the domain
            // supports mandatory feedback.
            requiresFeedback: false,
            createdAt: pause.createdAt,
          ),
        )
        .toList(growable: false);

    final succeeded24hResult = await _runs.countByStatusFinishedSince(
      RunStatus.succeeded,
      finishedSince: cutoff24h,
    );
    if (succeeded24hResult case FailureResult<int>(:final failure)) {
      return FailureResult(failure);
    }

    final failed24hResult = await _runs.countByStatusFinishedSince(
      RunStatus.failed,
      finishedSince: cutoff24h,
    );
    if (failed24hResult case FailureResult<int>(:final failure)) {
      return FailureResult(failure);
    }

    final recentRunsResult = await _loadRecentRuns(
      activeRunCount: activeRunRecords.length,
    );
    if (recentRunsResult case FailureResult<List<RunSummary>>(:final failure)) {
      return FailureResult(failure);
    }
    final recentRuns = recentRunsResult.valueOrNull!;

    return Success(
      OverviewSnapshot(
        metrics: OverviewMetrics(
          activeRunsCount: activeRuns.length,
          activeNodesCount: activeNodes.length,
          pendingPausesCount: pendingPauses.length,
          succeededLast24hCount: succeeded24hResult.valueOrNull!,
          failedLast24hCount: failed24hResult.valueOrNull!,
        ),
        activeRuns: activeRuns,
        activeNodes: activeNodes,
        pendingPauses: pendingPauses,
        recentRuns: recentRuns,
      ),
    );
  }

  Future<Result<List<Pause>>> _loadPauses({
    PauseStatus? status,
    String? runId,
  }) async {
    final all = <Pause>[];
    var offset = 0;
    while (true) {
      final pageResult = await _pauses.list(
        status: status,
        runId: runId,
        limit: _pausePageSize,
        offset: offset,
      );
      if (pageResult case FailureResult<({List<Pause> items, int total})>(
        :final failure,
      )) {
        return FailureResult(failure);
      }
      final page = pageResult.valueOrNull!;
      all.addAll(page.items);
      if (all.length >= page.total || page.items.isEmpty) {
        return Success(all);
      }
      offset += page.items.length;
    }
  }

  static ({int pausedDurationMs, DateTime? pausedSince}) _mergePauseIntervals({
    required List<Pause> pauses,
    required DateTime startedAt,
  }) {
    final intervals = <({DateTime start, DateTime? end})>[];
    for (final pause in pauses) {
      final createdUtc = pause.createdAt.toUtc();
      if (pause.status == PauseStatus.pending) {
        final clampedStart = createdUtc.isBefore(startedAt)
            ? startedAt
            : createdUtc;
        intervals.add((start: clampedStart, end: null));
      } else {
        final answeredUtc = pause.answeredAt?.toUtc();
        if (answeredUtc == null || createdUtc.isBefore(startedAt)) continue;
        if (!answeredUtc.isBefore(createdUtc)) {
          intervals.add((start: createdUtc, end: answeredUtc));
        }
      }
    }
    if (intervals.isEmpty) {
      return (pausedDurationMs: 0, pausedSince: null);
    }

    intervals.sort((a, b) => a.start.compareTo(b.start));
    final merged = <({DateTime start, DateTime? end})>[];
    for (final interval in intervals) {
      if (merged.isEmpty) {
        merged.add(interval);
        continue;
      }
      final last = merged.last;
      final lastEnd = last.end;
      if (lastEnd == null) {
        // Open interval already extends to infinity.
        continue;
      }
      if (!interval.start.isAfter(lastEnd)) {
        final intervalEnd = interval.end;
        merged[merged.length - 1] = (
          start: last.start,
          end: intervalEnd == null
              ? null
              : (intervalEnd.isAfter(lastEnd) ? intervalEnd : lastEnd),
        );
      } else {
        merged.add(interval);
      }
    }

    var pausedMs = 0;
    DateTime? openStart;
    for (final group in merged) {
      final end = group.end;
      if (end == null) {
        openStart ??= group.start;
      } else {
        pausedMs += end.difference(group.start).inMilliseconds;
      }
    }
    return (pausedDurationMs: pausedMs, pausedSince: openStart);
  }

  Future<Result<List<RunSummary>>> _loadRecentRuns({
    required int activeRunCount,
  }) async {
    final queryLimit = activeRunCount + _recentRunsLimit + 10;
    final result = await _runs.list(limit: queryLimit);
    return result.map(
      (page) => page.items
          .where((run) => !run.status.isRunningOrPaused)
          .take(_recentRunsLimit)
          .toList(growable: false),
    );
  }

  static int _compareActiveRuns(Run a, Run b) {
    final aPaused = a.status == RunStatus.paused;
    final bPaused = b.status == RunStatus.paused;
    if (aPaused != bPaused) return aPaused ? -1 : 1;
    return b.startedAt.compareTo(a.startedAt);
  }

  static int _compareActiveNodes(ActiveNodeSummary a, ActiveNodeSummary b) {
    final aRunning = a.status == ActiveNodeStatus.running;
    final bRunning = b.status == ActiveNodeStatus.running;
    if (aRunning != bRunning) return aRunning ? -1 : 1;
    return b.startedAt.compareTo(a.startedAt);
  }

  static String? _extractAgentId(WorkflowNode? node) {
    final raw = node?.config['agentId'];
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static String _pausePrompt(Pause pause) {
    for (final candidate in [
      pause.questions.firstOrNull?.question,
      pause.instructions,
      pause.title,
    ]) {
      if (candidate != null && candidate.trim().isNotEmpty) {
        return candidate;
      }
    }
    return '';
  }
}
