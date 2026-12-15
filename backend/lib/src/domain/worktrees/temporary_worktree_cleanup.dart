import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_event_repository.dart';
import 'package:agentic_hive_backend/src/domain/runs/run_repository.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_backend/src/util/canonical_folder.dart';
import 'package:agentic_hive_backend/src/util/ids.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;

/// Applies the ADR 0037 temporary worktree cleanup table to a root run and its
/// children when the root run finishes.
///
/// Best-effort: never changes the run's status, `finishedAt`, or result, and
/// never retries.
final class TemporaryWorktreeCleanup {
  /// Creates a temporary worktree cleanup coordinator.
  new({
    required this._runs,
    required this._events,
    required this._workspaces,
    required this._worktrees,
    required this._activeRuns,
    String Function()? generateId,
    DateTime Function()? now,
  }) : _generateId = generateId ?? randomId,
       _now = now ?? _utcNow;

  static DateTime _utcNow() => DateTime.now().toUtc();

  final RunRepository _runs;
  final RunEventRepository _events;
  final WorkspaceRepository _workspaces;
  final WorktreeService _worktrees;
  final ActiveRunLookup _activeRuns;
  final String Function() _generateId;
  final DateTime Function() _now;

  /// Evaluates ADR 0037 cleanup rules for [runId] (a root run) and its
  /// children, removing temporary worktrees when safe.
  Future<void> cleanUp(String runId) async {
    final run = (await _runs.getById(runId)).valueOrNull;
    if (run == null || run.parentRunId != null) return;
    final children = (await _runs.listChildren(runId)).valueOrNull;
    final removeOwn =
        run.status == RunStatus.succeeded ||
        (run.status == RunStatus.cancelled &&
            children != null &&
            children.isEmpty);
    if (removeOwn) await _cleanUpRun(run);
    for (final child in children ?? const <Run>[]) {
      if (_childRemoved(parent: run.status, child: child.status)) {
        await _cleanUpRun(child);
      }
    }
  }

  static bool _childRemoved({
    required RunStatus parent,
    required RunStatus child,
  }) => switch (parent) {
    RunStatus.succeeded =>
      child == RunStatus.succeeded ||
          child == RunStatus.failed ||
          child == RunStatus.cancelled,
    RunStatus.failed =>
      child == RunStatus.succeeded || child == RunStatus.cancelled,
    RunStatus.cancelled => child == RunStatus.succeeded,
    _ => false,
  };

  Future<void> _cleanUpRun(Run run) async {
    if (!run.removeWorktreeOnFinish) return;
    final path = run.worktreePath;
    final workspaceId = run.workspaceId;
    if (path == null || workspaceId == null) return;

    final runId = run.id;
    await _runs.updateWorktreeCleanup(runId, WorktreeCleanupState.pending);

    Future<void> skip(WorktreeRemovalSkipReason reason, {String? error}) async {
      await _appendEvent(
        runId,
        RunEventType.worktreeRemovalSkipped,
        payload: <String, Object?>{
          'worktreePath': path,
          'worktreeBranch': ?run.worktreeBranch,
          'reason': reason.name,
          'error': ?error,
        },
      );
      await _runs.updateWorktreeCleanup(runId, WorktreeCleanupState.skipped);
    }

    if (!run.worktreeTemporary) {
      await skip(WorktreeRemovalSkipReason.reusedByAnotherRun);
      return;
    }

    final targetKey = canonicalFolder(path, p.context);
    final activeResult = await _activeRuns.activeTargetFolders(workspaceId);
    if (activeResult case FailureResult<Set<String>>(:final failure)) {
      await skip(
        WorktreeRemovalSkipReason.removalFailed,
        error: failure.message,
      );
      return;
    }
    if (activeResult.valueOrNull!.any(
      (folder) => canonicalFolder(folder, p.context) == targetKey,
    )) {
      await skip(WorktreeRemovalSkipReason.runActive);
      return;
    }

    final preparingResult = await _activeRuns.preparingWorktrees(workspaceId);
    if (preparingResult
        case FailureResult<List<({String path, String? branch})>>(
          :final failure,
        )) {
      await skip(
        WorktreeRemovalSkipReason.removalFailed,
        error: failure.message,
      );
      return;
    }
    if (preparingResult.valueOrNull!.any(
      (entry) => canonicalFolder(entry.path, p.context) == targetKey,
    )) {
      await skip(WorktreeRemovalSkipReason.runActive);
      return;
    }

    final headResult = await _worktrees.inspectHead(path);
    if (headResult case FailureResult<FolderHead>(:final failure)) {
      await skip(
        WorktreeRemovalSkipReason.removalFailed,
        error: failure.message,
      );
      return;
    }
    if (headResult.valueOrNull!.hasUncommittedChanges) {
      await skip(WorktreeRemovalSkipReason.uncommittedChanges);
      return;
    }

    final wsResult = await _workspaces.getById(workspaceId);
    if (wsResult case FailureResult<Workspace>(:final failure)) {
      await skip(
        WorktreeRemovalSkipReason.removalFailed,
        error: failure.message,
      );
      return;
    }

    final removed = await _worktrees.removeTemporary(
      wsResult.valueOrNull!,
      p.basename(path),
    );
    if (removed case FailureResult<void>(:final failure)) {
      await skip(
        WorktreeRemovalSkipReason.removalFailed,
        error: failure.message,
      );
      return;
    }

    await _appendEvent(
      runId,
      RunEventType.worktreeRemoved,
      payload: <String, Object?>{
        'worktreePath': path,
        'worktreeBranch': ?run.worktreeBranch,
      },
    );
    await _runs.updateWorktreeCleanup(runId, WorktreeCleanupState.removed);
  }

  Future<void> _appendEvent(
    String runId,
    RunEventType type, {
    required JsonMap payload,
  }) async {
    await _events.append(
      id: _generateId(),
      runId: runId,
      type: type,
      createdAt: _now(),
      payload: payload,
    );
  }
}
