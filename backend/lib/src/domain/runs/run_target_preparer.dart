import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_preparation_service.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_reservation.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Claims [folder] for the starting run; returns the conflict when it is busy.
typedef FolderClaim = Future<ConflictFailure?> Function(String folder);

/// Resolves, claims and prepares the target folder of a starting run
/// (ADR 0025, ADR 0031).
abstract base class RunTargetPreparer {
  /// Creates a run target preparer.
  const new();

  /// Maps [target] to the [RunTargetPreparer] that handles it.
  factory forTarget(RunTarget target, {required WorktreeService? worktrees}) =>
      switch (target) {
        RunTargetPrimary() => const PrimaryCheckoutPreparer(),
        RunTargetWorktree(:final worktreeId) => ExistingWorktreePreparer(
          worktreeId: worktreeId,
          worktrees: worktrees,
        ),
        RunTargetNewWorktree(:final name, :final branch, :final baseBranch) =>
          NewWorktreePreparer(
            name: name,
            branch: branch,
            baseBranch: baseBranch,
            worktrees: worktrees,
          ),
      };

  /// Synchronous validate-and-reserve step for [runId] in [workspace].
  ///
  /// Resolves the target folder, claims it through [claim], and reserves any
  /// synchronous git state (such as a new branch). Cleans up anything it
  /// created when it fails.
  Future<Result<PreparedWorkspace>> prepare({
    required Workspace workspace,
    required String runId,
    required FolderClaim claim,
  });

  /// Asynchronous completion step that creates any deferred target folder
  /// after the run row is persisted as `preparing` (ADR 0031).
  Future<Result<void>> complete(
    Workspace workspace,
    PreparedWorkspace prepared, {
    required String runId,
  }) async => const Success(null);

  /// Undoes what [prepare] or [complete] created when starting or preparing
  /// the run fails.
  Future<void> discard(Workspace workspace, PreparedWorkspace prepared) async {}
}

/// Prepares a run target pointing at the [Workspace]'s primary checkout.
final class PrimaryCheckoutPreparer extends RunTargetPreparer {
  /// Creates a primary-checkout preparer.
  const new();

  @override
  Future<Result<PreparedWorkspace>> prepare({
    required Workspace workspace,
    required String runId,
    required FolderClaim claim,
  }) async {
    final conflict = await claim(workspace.rootPath);
    if (conflict != null) return FailureResult(conflict);
    return Success(
      PreparedWorkspace(
        targetFolder: workspace.rootPath,
        isolationMode: WorkspaceIsolationMode.direct,
      ),
    );
  }
}

/// Prepares a run target pointing at an existing worktree of the [Workspace].
///
/// When the target identifies the primary checkout, it delegates to
/// [PrimaryCheckoutPreparer].
final class ExistingWorktreePreparer extends RunTargetPreparer {
  /// Creates an existing-worktree preparer.
  const new({required this._worktreeId, required this._worktrees});

  final String _worktreeId;
  final WorktreeService? _worktrees;

  @override
  Future<Result<PreparedWorkspace>> prepare({
    required Workspace workspace,
    required String runId,
    required FolderClaim claim,
  }) async {
    final worktrees = _worktrees;
    if (worktrees == null) {
      return const FailureResult(
        UnexpectedFailure('Worktree service is not configured.'),
      );
    }
    final found = await worktrees.find(workspace, _worktreeId);
    if (found case FailureResult<Worktree?>(:final failure)) {
      return FailureResult(failure);
    }
    final existing = found.valueOrNull;
    if (existing == null) {
      return FailureResult(
        NotFoundFailure('Worktree "$_worktreeId" was not found.'),
      );
    }
    if (existing.isBroken) {
      return FailureResult(
        ConflictFailure(
          'Worktree "$_worktreeId" is broken: git cannot read it. '
          'Remove it and create a new one.',
        ),
      );
    }
    if (existing.isPrimary) {
      return await const PrimaryCheckoutPreparer().prepare(
        workspace: workspace,
        runId: runId,
        claim: claim,
      );
    }
    final conflict = await claim(existing.path);
    if (conflict != null) return FailureResult(conflict);
    return Success(
      PreparedWorkspace(
        targetFolder: existing.path,
        isolationMode: WorkspaceIsolationMode.worktree,
        worktreePath: existing.path,
        worktreeBranch: existing.branch,
      ),
    );
  }
}

/// Reserves a new branch synchronously and checks out the new worktree in
/// [complete] (ADR 0031, ADR 0032).
final class NewWorktreePreparer extends RunTargetPreparer {
  /// Creates a new-worktree preparer.
  const new({
    required this._worktrees,
    this._name,
    this._branch,
    this._baseBranch,
  });

  final String? _name;
  final String? _branch;
  final String? _baseBranch;
  final WorktreeService? _worktrees;

  @override
  Future<Result<PreparedWorkspace>> prepare({
    required Workspace workspace,
    required String runId,
    required FolderClaim claim,
  }) async {
    final worktrees = _worktrees;
    if (worktrees == null) {
      return const FailureResult(
        UnexpectedFailure('Worktree service is not configured.'),
      );
    }
    final planned = await worktrees.planNew(
      workspace,
      CreateWorktreeRequest(
        name: _nonBlank(_name) ?? runId,
        branch: _nonBlank(_branch) ?? 'hive/$runId',
        baseBranch: _baseBranch,
      ),
    );
    if (planned case FailureResult<NewWorktreePlan>(:final failure)) {
      return FailureResult(failure);
    }
    final plan = planned.valueOrNull!;
    final conflict = await claim(plan.path);
    if (conflict != null) {
      return FailureResult(conflict);
    }
    final reserved = await worktrees.reserveBranch(workspace, plan);
    if (reserved case FailureResult<void>(:final failure)) {
      return FailureResult(failure);
    }
    return Success(
      PreparedWorkspace(
        targetFolder: plan.path,
        isolationMode: WorkspaceIsolationMode.worktree,
        worktreePath: plan.path,
        worktreeBranch: plan.branch,
        reservation: WorktreeReservation(
          createdBranch: true,
          baseCommit: plan.baseCommit,
        ),
      ),
    );
  }

  @override
  Future<Result<void>> complete(
    Workspace workspace,
    PreparedWorkspace prepared, {
    required String runId,
  }) async {
    final worktrees = _worktrees;
    final worktreePath = prepared.worktreePath;
    final branch = prepared.worktreeBranch;
    if (worktrees == null || worktreePath == null || branch == null) {
      return const FailureResult(
        UnexpectedFailure('Worktree preparation state is incomplete.'),
      );
    }
    return await worktrees.addReserved(
      workspace,
      path: worktreePath,
      branch: branch,
      runId: runId,
    );
  }

  @override
  Future<void> discard(Workspace workspace, PreparedWorkspace prepared) async {
    final worktrees = _worktrees;
    final worktreePath = prepared.worktreePath;
    final reservation = prepared.reservation;
    if (worktrees == null || worktreePath == null || reservation == null) {
      return;
    }
    await worktrees.removeUnfinished(
      workspaceId: workspace.id,
      workspaceRoot: workspace.rootPath,
      path: worktreePath,
      branch: prepared.worktreeBranch,
      reservation: reservation,
    );
  }

  static String? _nonBlank(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}
