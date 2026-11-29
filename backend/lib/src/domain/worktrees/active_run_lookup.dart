import 'package:agentic_hive_backend/src/core/result.dart';

/// Tells which folders of a workspace currently host an active run.
abstract interface class ActiveRunLookup {
  /// Returns the target folders (the worktree path, or the workspace root for
  /// direct runs) of every active run (`preparing`, `running`, `paused` or
  /// `cancelling`) that belongs to workspace [workspaceId].
  Future<Result<Set<String>>> activeTargetFolders(String workspaceId);

  /// Returns the worktree path and branch of every `preparing` run belonging
  /// to workspace [workspaceId] that has a non-null `worktreePath`.
  Future<Result<List<({String path, String? branch})>>> preparingWorktrees(
    String workspaceId,
  );
}
