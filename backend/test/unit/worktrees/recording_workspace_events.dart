import 'package:agentic_hive_backend/src/domain/workspace/workspace_events.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Records [WorkspaceEvents] calls for unit tests.
final class RecordingWorkspaceEvents implements WorkspaceEvents {
  /// Recorded `worktreeChanged` calls in order.
  final worktrees =
      <
        ({
          WorktreeChangeKind kind,
          String workspaceId,
          String worktreeId,
          Worktree? worktree,
        })
      >[];

  @override
  void workspaceChanged(
    WorkspaceChangeKind kind,
    String id, {
    Workspace? workspace,
  }) {}

  @override
  void worktreeChanged(
    WorktreeChangeKind kind,
    String workspaceId,
    String worktreeId, {
    Worktree? worktree,
  }) {
    worktrees.add((
      kind: kind,
      workspaceId: workspaceId,
      worktreeId: worktreeId,
      worktree: worktree,
    ));
  }
}
