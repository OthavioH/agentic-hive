import 'package:agentic_hive_backend/src/domain/worktrees/worktree_reservation.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Result of preparing a run's workspace (either direct or isolated worktree).
final class PreparedWorkspace {
  /// Creates a prepared workspace description.
  const new({
    required this.targetFolder,
    required this.isolationMode,
    this.worktreePath,
    this.worktreeBranch,
    this.reservation,
  });

  /// Directory where nodes and snapshots should operate.
  final String targetFolder;

  /// Effective isolation mode applied to the run.
  final WorkspaceIsolationMode isolationMode;

  /// Path to the created worktree when [isolationMode] is `worktree`.
  final String? worktreePath;

  /// Branch name (`hive/<runId>`) when [isolationMode] is `worktree`.
  final String? worktreeBranch;

  /// Non-null when the folder still has to be created by the preparation
  /// (ADR 0031, ADR 0032).
  final WorktreeReservation? reservation;
}
