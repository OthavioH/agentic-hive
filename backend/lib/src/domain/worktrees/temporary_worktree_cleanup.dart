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

/// Cleans up a run's temporary worktree when a root run finishes cleanly
/// (ADR 0037).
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

  /// Evaluates ADR 0037 cleanup rules for [runId] and removes its temporary
  /// worktree when safe.
  Future<void> cleanUp(String runId) async {
    final loaded = await _runs.getById(runId);
    final run = loaded.valueOrNull;
    if (run == null) return;
    if (run.parentRunId != null || !run.removeWorktreeOnFinish) return;
    final path = run.worktreePath;
    final workspaceId = run.workspaceId;
    if (path == null || workspaceId == null) return;

    final shouldRemove =
        run.status == RunStatus.succeeded ||
        (run.status == RunStatus.cancelled &&
            ((await _runs.listChildren(runId)).valueOrNull?.isEmpty ?? false));
    if (!shouldRemove) return;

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
