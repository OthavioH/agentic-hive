import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;

/// Result of creating a worktree for a subagent.
final class CreatedSubagentWorktree {
  /// Creates a [CreatedSubagentWorktree].
  const new({
    required this.path,
    required this.branch,
    required this.worktreeId,
    required this.ownerHadUncommittedChanges,
  });

  /// Absolute path to the new worktree folder.
  final String path;

  /// Branch name checked out in the new worktree.
  final String branch;

  /// Worktree identifier (folder basename under the managed worktrees dir).
  final String worktreeId;

  /// Whether the main agent's folder had uncommitted changes that are NOT
  /// present in this worktree.
  final bool ownerHadUncommittedChanges;
}

/// Creates and safely removes git worktrees for hive subagents, reusing
/// [WorktreeService] (ADR 0052).
final class SubagentWorktreeHelper {
  /// Creates a [SubagentWorktreeHelper].
  new({required this._worktrees, required this._git, p.Context? pathContext})
    : _path = pathContext ?? p.context;

  final WorktreeService _worktrees;
  final GitClient _git;
  final p.Context _path;

  /// Creates a new worktree branched from [ownerFolder]'s current `HEAD`
  /// commit. Refuses when [ownerFolder] is not a git repository.
  Future<Result<CreatedSubagentWorktree>> createForSubagent({
    required Workspace? workspace,
    required String ownerFolder,
    required String subagentId,
    required String subagentName,
  }) async {
    final isGit = await _isInsideGitWorkTree(ownerFolder);
    if (isGit case FailureResult<bool>(:final failure)) {
      return FailureResult(failure);
    }
    if (!isGit.valueOrNull!) {
      return const FailureResult(
        ValidationFailure(
          'Cannot create a worktree: the current folder is not a git '
          'repository. Start the subagent in the same folder instead.',
        ),
      );
    }

    final headResult = await _worktrees.inspectHead(ownerFolder);
    if (headResult case FailureResult<FolderHead>(:final failure)) {
      return FailureResult(
        ValidationFailure(
          'Cannot create a worktree: could not read the current git commit '
          '(${failure.message}).',
        ),
      );
    }
    final head = headResult.valueOrNull!;

    final slug = _sanitizeSlug(subagentName);
    final shortId = subagentId.length > 8
        ? subagentId.substring(0, 8)
        : subagentId;
    final worktreeName = 'subagent-$slug-$shortId';
    final branchName = 'subagent/$slug-$shortId';

    if (workspace != null && workspace.isGit) {
      final created = await _worktrees.create(
        workspace,
        CreateWorktreeRequest(
          name: worktreeName,
          branch: branchName,
          baseBranch: head.commit,
        ),
      );
      if (created case FailureResult<Worktree>(:final failure)) {
        return FailureResult(failure);
      }
      final wt = created.valueOrNull!;
      return Success(
        CreatedSubagentWorktree(
          path: wt.path,
          branch: wt.branch ?? branchName,
          worktreeId: wt.id,
          ownerHadUncommittedChanges: head.hasUncommittedChanges,
        ),
      );
    }

    // Fallback when the folder is a git repo not registered as a Workspace
    // (for example a scratch folder initialized with `git init`).
    final parentDir = _path.dirname(ownerFolder);
    final targetPath = _path.normalize(_path.join(parentDir, worktreeName));
    final added = await _git.runChecked([
      '-C',
      ownerFolder,
      'worktree',
      'add',
      '-b',
      branchName,
      targetPath,
      head.commit,
    ], failureContext: 'Creating subagent worktree "$worktreeName"');
    if (added case FailureResult<String>(:final failure)) {
      return FailureResult(failure);
    }
    return Success(
      CreatedSubagentWorktree(
        path: targetPath,
        branch: branchName,
        worktreeId: worktreeName,
        ownerHadUncommittedChanges: head.hasUncommittedChanges,
      ),
    );
  }

  /// Removes a subagent's worktree only when it has no uncommitted changes and
  /// its branch has no unmerged commits relative to [ownerFolder]'s `HEAD`.
  Future<Result<void>> removeForSubagent({
    required Workspace? workspace,
    required String ownerFolder,
    required String worktreePath,
    required String branch,
  }) async {
    if (Directory(worktreePath).existsSync()) {
      final status = await _git.runChecked([
        '-C',
        worktreePath,
        'status',
        '--porcelain',
      ], failureContext: 'Checking uncommitted changes in "$worktreePath"');
      if (status case FailureResult<String>(:final failure)) {
        return FailureResult(failure);
      }
      if (status.valueOrNull!.trim().isNotEmpty) {
        return FailureResult(
          ConflictFailure(
            'Cannot remove worktree at "$worktreePath": it has uncommitted '
            'changes. Commit or discard them before removing the worktree.',
          ),
        );
      }
    }

    // Check whether the branch still exists and has commits not merged into
    // the main agent's current HEAD.
    final branchExists = await _git.runAllowingExitCodes(
      [
        '-C',
        ownerFolder,
        'rev-parse',
        '--verify',
        '--quiet',
        'refs/heads/$branch',
      ],
      allowedExitCodes: const {0, 1},
    );
    if (branchExists case FailureResult<ProcessRunResult>(:final failure)) {
      return FailureResult(failure);
    }
    if (branchExists.valueOrNull!.exitCode == 0) {
      final unmerged = await _git.runChecked([
        '-C',
        ownerFolder,
        'rev-list',
        '--count',
        'HEAD..refs/heads/$branch',
      ], failureContext: 'Checking unmerged commits on branch "$branch"');
      if (unmerged case FailureResult<String>(:final failure)) {
        return FailureResult(failure);
      }
      final count = int.tryParse(unmerged.valueOrNull!.trim()) ?? 0;
      if (count > 0) {
        return FailureResult(
          ConflictFailure(
            'Cannot remove worktree: branch "$branch" has $count unmerged '
            'commit(s) not in the current branch. Merge "$branch" first.',
          ),
        );
      }
    }

    final worktreeId = _path.basename(worktreePath);
    if (workspace != null && workspace.isGit) {
      final removed = await _worktrees.remove(workspace, worktreeId);
      return removed.map((_) {});
    }

    final removed = await _git.runChecked([
      '-C',
      ownerFolder,
      'worktree',
      'remove',
      worktreePath,
    ], failureContext: 'Removing subagent worktree "$worktreePath"');
    if (removed case FailureResult<String>(:final failure)) {
      return FailureResult(failure);
    }
    await _git.run(['-C', ownerFolder, 'worktree', 'prune']);
    await _git.run(['-C', ownerFolder, 'branch', '-d', branch]);
    return const Success<void>(null);
  }

  Future<Result<bool>> _isInsideGitWorkTree(String folder) async {
    final result = await _git.runAllowingExitCodes(
      ['-C', folder, 'rev-parse', '--is-inside-work-tree'],
      allowedExitCodes: const {0, 128},
    );
    return result.map(
      (run) => run.exitCode == 0 && run.stdout.trim().toLowerCase() == 'true',
    );
  }

  static String _sanitizeSlug(String raw) {
    final cleaned = raw
        .toLowerCase()
        .replaceAll(RegExp('[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (cleaned.isEmpty) return 'task';
    return cleaned.length > 24 ? cleaned.substring(0, 24) : cleaned;
  }
}
