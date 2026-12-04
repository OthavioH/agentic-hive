import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_events.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_reservation.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_backend/src/util/canonical_folder.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

/// Validated parameters for asynchronously creating a new worktree (ADR 0031).
final class NewWorktreePlan {
  /// Creates a [NewWorktreePlan].
  const new({
    required this.path,
    required this.branch,
    required this.base,
    required this.baseCommit,
  });

  /// Normalized absolute path where the worktree folder will be created.
  final String path;

  /// Name of the new branch to create.
  final String branch;

  /// Resolved base branch or ref name passed to `git branch`.
  final String base;

  /// Full commit hash of [base] resolved before creating [branch].
  final String baseCommit;
}

/// The HEAD commit and cleanliness of a git folder.
final class FolderHead {
  /// Creates a [FolderHead].
  const new({required this.commit, required this.hasUncommittedChanges});

  /// Full SHA-1 commit hash of `HEAD`.
  final String commit;

  /// Whether `git status --porcelain` reported any changes.
  final bool hasUncommittedChanges;
}

/// Creates, lists and removes the worktrees of a git [Workspace] (ADR 0025).
///
/// Git is the source of truth: the list comes from `git worktree list`, so
/// worktrees left on disk by old runs appear without any migration. Only
/// worktrees inside the app's worktrees folder are managed here (listed and
/// removable); the primary checkout is listed first and never removable.
final class WorktreeService {
  /// Creates a worktree service.
  ///
  /// New worktrees go to `<worktreesDir>/<workspace id>/<name>`.
  new({
    required this._git,
    required this._activeRuns,
    required this._worktreesDir,
    this._events,
    p.Context? pathContext,
  }) : _path = pathContext ?? p.context;

  static final _log = Logger('worktrees');
  static final _validName = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$');

  final GitClient _git;
  final ActiveRunLookup _activeRuns;
  final String _worktreesDir;
  final WorkspaceEvents? _events;
  final p.Context _path;

  /// Lists the primary checkout and the managed worktrees of [workspace].
  ///
  /// A non-git workspace has no worktrees.
  Future<Result<List<Worktree>>> list(Workspace workspace) async {
    if (!workspace.isGit) return const Success([]);
    final entries = await _gitEntries(workspace.rootPath);
    if (entries case FailureResult<List<_Entry>>(:final failure)) {
      return FailureResult(failure);
    }
    final preparingResult = await _preparing(workspace);
    if (preparingResult case FailureResult<List<Worktree>>(:final failure)) {
      return FailureResult(failure);
    }
    final preparing = preparingResult.valueOrNull!;
    final preparingKeys = {
      for (final item in preparing) canonicalFolder(item.path, _path),
    };
    final items = <Worktree>[];
    final gitList = entries.valueOrNull!;
    for (var i = 0; i < gitList.length; i++) {
      final entry = gitList[i];
      final isPrimary = i == 0;
      if (!isPrimary && !_isManaged(entry.path)) continue;
      if (!isPrimary &&
          preparingKeys.contains(canonicalFolder(entry.path, _path))) {
        continue;
      }
      if (!Directory(entry.path).existsSync()) continue;
      final described = await _describe(workspace, entry, isPrimary: isPrimary);
      if (described case FailureResult<Worktree>(:final failure)) {
        return FailureResult(failure);
      }
      items.add(described.valueOrNull!);
    }
    items.addAll(preparing);
    return Success(items);
  }

  /// Looks up worktree [id] of [workspace] with one `git worktree list` and
  /// at most one `git status`; other worktrees are not inspected.
  ///
  /// Succeeds with `null` when it does not exist (or the workspace is not git).
  Future<Result<Worktree?>> find(Workspace workspace, String id) async {
    if (!workspace.isGit) return const Success(null);
    final isPrimary = id == primaryWorktreeId;
    if (!isPrimary) {
      final preparingResult = await _preparing(workspace);
      if (preparingResult case FailureResult<List<Worktree>>(:final failure)) {
        return FailureResult(failure);
      }
      final preparingMatch = preparingResult.valueOrNull!
          .where((w) => w.id == id)
          .firstOrNull;
      if (preparingMatch != null) return Success(preparingMatch);
    }
    final entries = await _gitEntries(workspace.rootPath);
    if (entries case FailureResult<List<_Entry>>(:final failure)) {
      return FailureResult(failure);
    }
    final list = entries.valueOrNull!;
    final candidates = isPrimary
        ? list.take(1)
        : list
              .skip(1)
              .where((e) => _isManaged(e.path) && _path.basename(e.path) == id);
    final entry = candidates
        .where((e) => Directory(e.path).existsSync())
        .firstOrNull;
    if (entry == null) return const Success(null);
    return (await _describe(
      workspace,
      entry,
      isPrimary: isPrimary,
    )).map<Worktree?>((w) => w);
  }

  Future<Result<List<Worktree>>> _preparing(Workspace workspace) async {
    final result = await _activeRuns.preparingWorktrees(workspace.id);
    if (result case FailureResult<List<({String path, String? branch})>>(
      :final failure,
    )) {
      return FailureResult(failure);
    }
    final seen = <String>{};
    final items = <Worktree>[];
    for (final row in result.valueOrNull!) {
      final normalized = _path.normalize(row.path);
      if (!seen.add(canonicalFolder(normalized, _path))) continue;
      final name = _path.basename(normalized);
      items.add(
        Worktree(
          id: name,
          name: name,
          path: normalized,
          isPrimary: false,
          hasUncommittedChanges: false,
          isPreparing: true,
          branch: row.branch,
        ),
      );
    }
    return Success(items);
  }

  Future<Result<Worktree>> _describe(
    Workspace workspace,
    _Entry entry, {
    required bool isPrimary,
  }) async {
    final dirty = await _hasUncommittedChanges(entry.path);
    final isBroken = !isPrimary && dirty is FailureResult<bool>;
    if (dirty case FailureResult<bool>(:final failure) when !isBroken) {
      return FailureResult(failure);
    }
    final name = _path.basename(entry.path);
    return Success(
      Worktree(
        id: isPrimary ? primaryWorktreeId : name,
        name: isPrimary ? _path.basename(workspace.rootPath) : name,
        path: entry.path,
        isPrimary: isPrimary,
        hasUncommittedChanges: isBroken || dirty.valueOrNull!,
        isBroken: isBroken,
        branch: entry.branch,
      ),
    );
  }

  /// Creates a worktree in [workspace] on a new branch.
  Future<Result<Worktree>> create(
    Workspace workspace,
    CreateWorktreeRequest request,
  ) async {
    final validated = await _validateNew(workspace, request);
    if (validated case FailureResult<
      ({String name, String branch, String base, String path})
    >(
      :final failure,
    )) {
      return FailureResult(failure);
    }
    final (:name, :branch, :base, :path) = validated.valueOrNull!;
    await Directory(_path.dirname(path)).create(recursive: true);

    final added = await _git.runChecked([
      '-C',
      workspace.rootPath,
      'worktree',
      'add',
      '-b',
      branch,
      path,
      base,
    ], failureContext: 'Creating worktree "$name"');
    if (added case FailureResult<String>(:final failure)) {
      return FailureResult(failure);
    }
    final worktree = Worktree(
      id: name,
      name: name,
      path: _path.normalize(path),
      isPrimary: false,
      hasUncommittedChanges: false,
      branch: branch,
    );
    _events?.worktreeChanged(
      WorktreeChangeKind.created,
      workspace.id,
      worktree.id,
      worktree: worktree,
    );
    return Success(worktree);
  }

  /// Validates [request] for a new worktree and resolves the base commit SHA
  /// before any git state is modified (ADR 0031).
  Future<Result<NewWorktreePlan>> planNew(
    Workspace workspace,
    CreateWorktreeRequest request,
  ) async {
    final validated = await _validateNew(workspace, request);
    if (validated case FailureResult<
      ({String name, String branch, String base, String path})
    >(
      :final failure,
    )) {
      return FailureResult(failure);
    }
    final (:name, :branch, :base, :path) = validated.valueOrNull!;
    final commit = await _git.runAllowingExitCodes(
      [
        '-C',
        workspace.rootPath,
        'rev-parse',
        '--verify',
        '--quiet',
        '$base^{commit}',
      ],
      allowedExitCodes: const {0, 1, 128},
    );
    if (commit case FailureResult<ProcessRunResult>(:final failure)) {
      return FailureResult(failure);
    }
    final run = commit.valueOrNull!;
    if (run.exitCode != 0 || run.stdout.trim().isEmpty) {
      return FailureResult(
        ValidationFailure('Base branch "$base" does not exist.'),
      );
    }
    return Success(
      NewWorktreePlan(
        path: _path.normalize(path),
        branch: branch,
        base: base,
        baseCommit: run.stdout.trim(),
      ),
    );
  }

  /// Synchronously creates the planned branch at `plan.base` so this run owns
  /// the branch before persisting `preparing` (ADR 0031, ADR 0032).
  Future<Result<void>> reserveBranch(
    Workspace workspace,
    NewWorktreePlan plan,
  ) async {
    final result = await _git.run([
      '-C',
      workspace.rootPath,
      'branch',
      plan.branch,
      plan.base,
    ]);
    if (result.launchError != null) {
      return FailureResult(
        ValidationFailure(
          'Git is not available: ${result.launchError}. '
          'Install git and ensure it is on PATH.',
        ),
      );
    }
    if (result.timedOut) {
      return FailureResult(
        UnexpectedFailure(
          'Creating branch "${plan.branch}" timed out after '
          '${GitClient.defaultTimeout.inSeconds}s.',
        ),
      );
    }
    if (result.exitCode != 0) {
      final detail = result.stderr.trim().isNotEmpty
          ? result.stderr.trim()
          : result.stdout.trim();
      return FailureResult(
        ConflictFailure(
          'Branch "${plan.branch}" could not be created: $detail',
        ),
      );
    }
    return const Success(null);
  }

  /// Checks out the already-reserved [branch] into [path] with no timeout
  /// through the tracked process runner (ADR 0031).
  Future<Result<void>> addReserved(
    Workspace workspace, {
    required String path,
    required String branch,
    required String runId,
  }) async {
    await Directory(_path.dirname(path)).create(recursive: true);
    final result = await _git.runTrackedWithoutTimeout(
      ['-C', workspace.rootPath, 'worktree', 'add', path, branch],
      workingDirectory: workspace.rootPath,
      runId: runId,
    );
    if (result is Success<void>) {
      final name = _path.basename(path);
      _events?.worktreeChanged(
        WorktreeChangeKind.created,
        workspace.id,
        name,
        worktree: Worktree(
          id: name,
          name: name,
          path: _path.normalize(path),
          isPrimary: false,
          hasUncommittedChanges: false,
          branch: branch,
        ),
      );
    }
    return result;
  }

  /// Best-effort cleanup of an unfinished worktree preparation (ADR 0032).
  ///
  /// Never deletes anything outside the managed worktrees folder, never
  /// removes a worktree registered on another branch, and deletes [branch]
  /// only when `reservation.createdBranch` is true and it has no commits
  /// beyond `reservation.baseCommit`. Reports managed removals through
  /// [WorkspaceEvents] when [workspaceId] is present.
  Future<void> removeUnfinished({
    required String? workspaceId,
    required String workspaceRoot,
    required String path,
    required String? branch,
    required WorktreeReservation reservation,
  }) async {
    if (!_isManaged(path)) {
      _log.warning(
        const LogEvent(
          'worktrees.unfinished_cleanup_failed',
          fields: {'step': 'outside_managed_dir'},
        ),
        'Refusing to clean up path outside managed worktrees folder: $path',
      );
      return;
    }

    void emitRemoved() {
      if (workspaceId != null) {
        _events?.worktreeChanged(
          WorktreeChangeKind.removed,
          workspaceId,
          _path.basename(path),
        );
      }
    }

    Future<void> deleteManagedFolder() async {
      final dir = Directory(path);
      if (!dir.existsSync()) return;
      try {
        await dir.delete(recursive: true);
      } on FileSystemException catch (e) {
        _log.warning(
          const LogEvent(
            'worktrees.unfinished_cleanup_failed',
            fields: {'step': 'delete_folder'},
          ),
          e.toString(),
        );
      }
    }

    if (!Directory(workspaceRoot).existsSync()) {
      await deleteManagedFolder();
      emitRemoved();
      return;
    }

    var skipWorktreeRemoval = false;
    final entries = await _gitEntries(workspaceRoot);
    switch (entries) {
      case FailureResult<List<_Entry>>(:final failure):
        _log.warning(
          const LogEvent(
            'worktrees.unfinished_cleanup_failed',
            fields: {'step': 'worktree_list'},
          ),
          failure.message,
        );
      case Success<List<_Entry>>(:final value):
        final targetKey = canonicalFolder(path, _path);
        final match = value
            .where((e) => canonicalFolder(e.path, _path) == targetKey)
            .firstOrNull;
        if (match != null && match.branch != null && match.branch != branch) {
          skipWorktreeRemoval = true;
        }
    }

    if (!skipWorktreeRemoval) {
      // Unlock first: an interrupted `worktree add` leaves an "initializing"
      // lock that blocks remove, prune and branch -D. Normally not locked.
      await _git.run(['-C', workspaceRoot, 'worktree', 'unlock', path]);

      final removed = await _git.run([
        '-C',
        workspaceRoot,
        'worktree',
        'remove',
        '--force',
        path,
      ]);
      if (removed.launchError != null ||
          removed.timedOut ||
          removed.exitCode != 0) {
        _logUnfinishedFailure('worktree_remove', removed);
      }

      await deleteManagedFolder();

      final pruned = await _git.run(['-C', workspaceRoot, 'worktree', 'prune']);
      if (pruned.launchError != null ||
          pruned.timedOut ||
          pruned.exitCode != 0) {
        _logUnfinishedFailure('worktree_prune', pruned);
      }
      emitRemoved();
    }

    if (!reservation.createdBranch || branch == null) return;

    final revList = await _git.run([
      '-C',
      workspaceRoot,
      'rev-list',
      '--count',
      '${reservation.baseCommit}..refs/heads/$branch',
    ]);
    if (revList.launchError != null ||
        revList.timedOut ||
        revList.exitCode != 0) {
      _logUnfinishedFailure('rev_list', revList);
      return;
    }
    if (revList.stdout.trim() != '0') return;

    final deleted = await _git.run([
      '-C',
      workspaceRoot,
      'branch',
      '-D',
      branch,
    ]);
    if (deleted.launchError != null ||
        deleted.timedOut ||
        deleted.exitCode != 0) {
      _logUnfinishedFailure('branch_delete', deleted);
    }
  }

  void _logUnfinishedFailure(String step, ProcessRunResult result) {
    _log.warning(
      LogEvent(
        'worktrees.unfinished_cleanup_failed',
        fields: {
          'step': step,
          'exitCode': result.exitCode,
          'timedOut': result.timedOut,
        },
      ),
      result.launchError?.toString() ?? result.stderr.trim(),
    );
  }

  Future<Result<({String name, String branch, String base, String path})>>
  _validateNew(Workspace workspace, CreateWorktreeRequest request) async {
    if (!workspace.isGit) {
      return const FailureResult(
        ValidationFailure('Worktrees need a git workspace.'),
      );
    }
    final name = request.name.trim();
    if (!_validName.hasMatch(name) || name == primaryWorktreeId) {
      return FailureResult(
        ValidationFailure(
          'Worktree name "$name" is invalid: use letters, digits, ".", "_" '
          'and "-", starting with a letter or digit ("$primaryWorktreeId" is '
          'reserved).',
        ),
      );
    }
    final branch = (request.branch?.trim().isNotEmpty ?? false)
        ? request.branch!.trim()
        : name;
    final branchCheck = await _git.runAllowingExitCodes(
      ['check-ref-format', '--branch', branch],
      allowedExitCodes: {0, 1, 128},
    );
    if (branchCheck case FailureResult<ProcessRunResult>(:final failure)) {
      return FailureResult(failure);
    }
    if (branchCheck.valueOrNull!.exitCode != 0) {
      return FailureResult(
        ValidationFailure('"$branch" is not a valid branch name.'),
      );
    }

    final base = await _resolveBase(workspace, request.baseBranch);
    if (base case FailureResult<String>(:final failure)) {
      return FailureResult(failure);
    }

    final exists = await _branchExists(workspace.rootPath, branch);
    if (exists case FailureResult<bool>(:final failure)) {
      return FailureResult(failure);
    }
    if (exists.valueOrNull!) {
      return FailureResult(ConflictFailure('Branch "$branch" already exists.'));
    }

    final target = _path.join(_worktreesDir, workspace.id, name);
    if (Directory(target).existsSync() || File(target).existsSync()) {
      return FailureResult(
        ConflictFailure('A worktree named "$name" already exists.'),
      );
    }
    final active = await _activeRuns.activeTargetFolders(workspace.id);
    if (active case FailureResult<Set<String>>(:final failure)) {
      return FailureResult(failure);
    }
    final targetKey = canonicalFolder(target, _path);
    if (active.valueOrNull!.any(
      (folder) => canonicalFolder(folder, _path) == targetKey,
    )) {
      return FailureResult(
        ConflictFailure('A worktree named "$name" already exists.'),
      );
    }

    return Success((
      name: name,
      branch: branch,
      base: base.valueOrNull!,
      path: target,
    ));
  }

  /// Removes worktree [id] of [workspace].
  ///
  /// Refused while a run is active in it, and for uncommitted changes unless
  /// [force]. Broken worktrees also require [force], after which the backend
  /// deletes the folder itself if git cannot, only inside the managed folder.
  /// Success is judged by whether the folder is gone after
  /// `git worktree remove`: it is idempotent for a registered worktree whose
  /// folder is already deleted, while a folder that remains returns a
  /// [ConflictFailure]. The branch is deleted only when merged
  /// (`git branch -d`), otherwise kept with a notice. Nothing outside the
  /// worktree is deleted.
  Future<Result<RemoveWorktreeResponse>> remove(
    Workspace workspace,
    String id, {
    bool force = false,
  }) async {
    final result = await _remove(workspace, id, force: force);
    if (result
        case Success<RemoveWorktreeResponse>() ||
            FailureResult<RemoveWorktreeResponse>(failure: ConflictFailure())) {
      // A failed removal may have changed disk state; clients only refetch.
      _events?.worktreeChanged(WorktreeChangeKind.removed, workspace.id, id);
    }
    return result;
  }

  /// Removes temporary worktree [id] of [workspace] without force and
  /// without deleting its branch (ADR 0037).
  Future<Result<void>> removeTemporary(Workspace workspace, String id) async {
    final result = await _remove(workspace, id, keepBranch: true);
    if (result
        case Success<RemoveWorktreeResponse>() ||
            FailureResult<RemoveWorktreeResponse>(failure: ConflictFailure())) {
      _events?.worktreeChanged(WorktreeChangeKind.removed, workspace.id, id);
    }
    return result.map((_) {});
  }

  Future<Result<RemoveWorktreeResponse>> _remove(
    Workspace workspace,
    String id, {
    bool force = false,
    bool keepBranch = false,
  }) async {
    if (id == primaryWorktreeId) {
      return const FailureResult(
        ValidationFailure('The primary checkout cannot be removed.'),
      );
    }
    if (!workspace.isGit) {
      return FailureResult(NotFoundFailure('Worktree "$id" was not found.'));
    }
    final preparingResult = await _preparing(workspace);
    if (preparingResult case FailureResult<List<Worktree>>(:final failure)) {
      return FailureResult(failure);
    }
    if (preparingResult.valueOrNull!.any((w) => w.id == id)) {
      return FailureResult(
        ConflictFailure('A run is active in worktree "$id".'),
      );
    }
    final entries = await _gitEntries(workspace.rootPath);
    if (entries case FailureResult<List<_Entry>>(:final failure)) {
      return FailureResult(failure);
    }
    final entry = entries.valueOrNull!
        .skip(1)
        .where((e) => _isManaged(e.path) && _path.basename(e.path) == id)
        .firstOrNull;
    final String targetPath;
    if (entry != null) {
      targetPath = entry.path;
    } else {
      if (!_validName.hasMatch(id)) {
        return FailureResult(NotFoundFailure('Worktree "$id" was not found.'));
      }
      final leftover = _path.join(_worktreesDir, workspace.id, id);
      if (!_isManaged(leftover) ||
          !Directory(leftover).existsSync() ||
          entries.valueOrNull!.any(
            (e) =>
                Directory(e.path).existsSync() &&
                FileSystemEntity.identicalSync(e.path, leftover),
          )) {
        return FailureResult(NotFoundFailure('Worktree "$id" was not found.'));
      }
      targetPath = leftover;
    }

    ConflictFailure uncommittedConflict() => ConflictFailure(
      'Worktree "$id" has uncommitted changes; confirm to discard them.',
    );

    ConflictFailure inUseConflict() => ConflictFailure(
      'Some files in worktree "$id" are in use or could not be deleted. '
      'Close programs using it and try again.',
    );

    final active = await _activeRuns.activeTargetFolders(workspace.id);
    if (active case FailureResult<Set<String>>(:final failure)) {
      return FailureResult(failure);
    }
    final key = canonicalFolder(targetPath, _path);
    if (active.valueOrNull!.any(
      (folder) => canonicalFolder(folder, _path) == key,
    )) {
      return FailureResult(
        ConflictFailure('A run is active in worktree "$id".'),
      );
    }
    Future<bool> deleteFolder() async {
      try {
        await Directory(targetPath).delete(recursive: true);
        return true;
      } on FileSystemException catch (e) {
        _log.warning(
          LogEvent(
            'worktrees.remove_failed',
            fields: {'workspaceId': workspace.id, 'worktreeId': id},
          ),
          e.toString(),
        );
        return false;
      }
    }

    if (entry == null) {
      if (!force) {
        return FailureResult(uncommittedConflict());
      }
      if (!await deleteFolder()) {
        return FailureResult(inUseConflict());
      }
    } else {
      if (Directory(targetPath).existsSync() && !force) {
        final dirty = await _hasUncommittedChanges(targetPath);
        if (dirty is FailureResult<bool> || (dirty.valueOrNull ?? false)) {
          return FailureResult(uncommittedConflict());
        }
      }

      final removal = await _git.run([
        '-C',
        workspace.rootPath,
        'worktree',
        'remove',
        if (force) '--force',
        targetPath,
      ]);
      if (removal.exitCode != 0) {
        _log.warning(
          LogEvent(
            'worktrees.remove_failed',
            fields: {
              'workspaceId': workspace.id,
              'worktreeId': id,
              'exitCode': removal.exitCode,
              if (removal.timedOut) 'timedOut': true,
              if (removal.launchError != null)
                'launchError': removal.launchError.toString(),
            },
          ),
          removal.stderr.trim(),
        );
        if (Directory(targetPath).existsSync()) {
          final broken =
              force &&
              await _hasUncommittedChanges(targetPath) is FailureResult<bool>;
          if (!broken || !_isManaged(targetPath) || !await deleteFolder()) {
            return FailureResult(inUseConflict());
          }
        }
      }
    }

    final pruned = await _git.run([
      '-C',
      workspace.rootPath,
      'worktree',
      'prune',
    ]);
    if (pruned.exitCode != 0) {
      _log.warning(
        LogEvent(
          'worktrees.prune_failed',
          fields: {
            'workspaceId': workspace.id,
            'worktreeId': id,
            'exitCode': pruned.exitCode,
            if (pruned.timedOut) 'timedOut': true,
            if (pruned.launchError != null)
              'launchError': pruned.launchError.toString(),
          },
        ),
        pruned.stderr.trim(),
      );
    }

    if (keepBranch) {
      return Success(
        RemoveWorktreeResponse(id: id, deleted: true, branchDeleted: false),
      );
    }

    if (entry == null) {
      return Success(
        RemoveWorktreeResponse(
          id: id,
          deleted: true,
          branchDeleted: false,
          notice:
              'The worktree folder was removed, but its branch could not be '
              'determined because git no longer tracked it.',
        ),
      );
    }
    final branch = entry.branch;
    if (branch == null) {
      return Success(
        RemoveWorktreeResponse(id: id, deleted: true, branchDeleted: false),
      );
    }
    final deleted = await _git.run([
      '-C',
      workspace.rootPath,
      'branch',
      '-d',
      branch,
    ]);
    if (deleted.exitCode == 0) {
      return Success(
        RemoveWorktreeResponse(id: id, deleted: true, branchDeleted: true),
      );
    }
    return Success(
      RemoveWorktreeResponse(
        id: id,
        deleted: true,
        branchDeleted: false,
        notice:
            'Branch "$branch" was kept because it is not merged. Delete it '
            'yourself when you no longer need it.',
      ),
    );
  }

  Future<Result<String>> _resolveBase(
    Workspace workspace,
    String? requested,
  ) async {
    final wanted = requested?.trim();
    if (wanted == null || wanted.isEmpty) {
      final head = await _git.runAllowingExitCodes(
        ['-C', workspace.rootPath, 'symbolic-ref', '--short', 'HEAD'],
        allowedExitCodes: {0, 128},
      );
      if (head case FailureResult<ProcessRunResult>(:final failure)) {
        return FailureResult(failure);
      }
      final run = head.valueOrNull!;
      if (run.exitCode != 0 || run.stdout.trim().isEmpty) {
        return const FailureResult(
          ValidationFailure(
            'The primary checkout has no current branch; choose a base '
            'branch.',
          ),
        );
      }
      return Success(run.stdout.trim());
    }
    final verified = await _git.runAllowingExitCodes(
      [
        '-C',
        workspace.rootPath,
        'rev-parse',
        '--verify',
        '--quiet',
        '$wanted^{commit}',
      ],
      allowedExitCodes: {0, 1},
    );
    if (verified case FailureResult<ProcessRunResult>(:final failure)) {
      return FailureResult(failure);
    }
    if (verified.valueOrNull!.exitCode != 0) {
      return FailureResult(
        ValidationFailure('Base branch "$wanted" does not exist.'),
      );
    }
    return Success(wanted);
  }

  Future<Result<bool>> _branchExists(String root, String branch) async {
    final result = await _git.runAllowingExitCodes(
      ['-C', root, 'rev-parse', '--verify', '--quiet', 'refs/heads/$branch'],
      allowedExitCodes: {0, 1},
    );
    return result.map((run) => run.exitCode == 0);
  }

  Future<Result<bool>> _hasUncommittedChanges(String folder) async {
    final status = await _git.runChecked([
      '-C',
      folder,
      'status',
      '--porcelain',
    ], failureContext: 'Reading the status of "$folder"');
    return status.map((out) => out.trim().isNotEmpty);
  }

  /// The HEAD commit and cleanliness of git folder [folder].
  Future<Result<FolderHead>> inspectHead(String folder) async {
    final head = await _git.runChecked([
      '-C',
      folder,
      'rev-parse',
      'HEAD',
    ], failureContext: 'Reading HEAD of "$folder"');
    if (head case FailureResult(:final failure)) {
      return FailureResult(failure);
    }
    final dirty = await _hasUncommittedChanges(folder);
    if (dirty case FailureResult(:final failure)) {
      return FailureResult(failure);
    }
    return Success(
      FolderHead(
        commit: head.valueOrNull!.trim(),
        hasUncommittedChanges: dirty.valueOrNull!,
      ),
    );
  }

  Future<Result<List<_Entry>>> _gitEntries(String workspaceRoot) async {
    final output = await _git.runChecked([
      '-C',
      workspaceRoot,
      'worktree',
      'list',
      '--porcelain',
    ], failureContext: 'Listing worktrees');
    return output.map((text) {
      final entries = <_Entry>[];
      String? path;
      String? branch;
      void flush() {
        if (path != null) entries.add(_Entry(_path.normalize(path!), branch));
        path = null;
        branch = null;
      }

      for (final line in text.split('\n').map((l) => l.trimRight())) {
        if (line.isEmpty) {
          flush();
        } else if (line.startsWith('worktree ')) {
          flush();
          path = line.substring('worktree '.length);
        } else if (line.startsWith('branch ')) {
          const prefix = 'refs/heads/';
          final ref = line.substring('branch '.length);
          branch = ref.startsWith(prefix) ? ref.substring(prefix.length) : ref;
        }
      }
      flush();
      return entries;
    });
  }

  bool _isManaged(String folder) {
    final base = _canonicalWithAncestor(_worktreesDir);
    return _path.isWithin(base, _canonicalWithAncestor(folder));
  }

  /// Canonicalizes [folder] by resolving symlinks/junctions on its nearest
  /// existing ancestor and re-appending any non-existing trailing segments.
  String _canonicalWithAncestor(String folder) {
    final normalized = _path.normalize(_path.absolute(folder));
    var current = normalized;
    final tail = <String>[];
    while (true) {
      if (Directory(current).existsSync()) {
        final resolved = canonicalFolder(current, _path);
        return tail.isEmpty
            ? resolved
            : _path.canonicalize(_path.joinAll([resolved, ...tail.reversed]));
      }
      final parent = _path.dirname(current);
      if (parent == current) {
        return _path.canonicalize(normalized);
      }
      tail.add(_path.basename(current));
      current = parent;
    }
  }
}

final class _Entry {
  const new(this.path, this.branch);

  final String path;
  final String? branch;
}
