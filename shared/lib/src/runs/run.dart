import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:agentic_hive_shared/src/runs/node_override.dart';
import 'package:agentic_hive_shared/src/runs/run_attachment.dart';
import 'package:agentic_hive_shared/src/runs/run_status.dart';
import 'package:agentic_hive_shared/src/runs/worktree_cleanup.dart';
import 'package:agentic_hive_shared/src/workflows/workflow.dart';
import 'package:agentic_hive_shared/src/workspace/workspace_isolation_mode.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'run.freezed.dart';
part 'run.g.dart';

/// One execution of a [Workflow], with its own state, history, and workspace.
///
/// A run with a `parentRunId` is a child run started by fan-out node
/// `parentNodeId`. [attachments] holds metadata only; whether the files still
/// exist is derived from [status] (ADR 0030).
@freezed
sealed class Run with _$Run {
  /// Creates a run record.
  const factory({
    required String id,
    required String workflowName,
    required Workflow workflowDefinition,
    required String workspaceRoot,
    required RunStatus status,
    required DateTime startedAt,
    @Default(WorkspaceIsolationMode.direct)
    WorkspaceIsolationMode isolationMode,
    String? worktreePath,
    String? worktreeBranch,
    String? workspaceId,
    String? workflowId,
    DateTime? finishedAt,
    String? errorMessage,
    String? input,
    String? parentRunId,
    String? parentNodeId,
    int? childIndex,
    String? childName,
    Map<String, NodeOverride>? nodeOverrides,
    List<RunAttachment>? attachments,

    /// Full permissions copied from the settings at start (ADR 0034).
    @Default(false) bool fullPermissions,

    /// Whether to remove this run's temporary worktree on finish (ADR 0037).
    @Default(false) bool removeWorktreeOnFinish,

    /// Whether this run created a temporary worktree for itself (ADR 0037).
    @Default(false) bool worktreeTemporary,

    /// Outcome of automatic temporary worktree cleanup (ADR 0037).
    @Default(WorktreeCleanupState.none) WorktreeCleanupState worktreeCleanup,

    /// Total accumulated paused and interrupted time in milliseconds.
    @Default(0) int pausedDurationMs,

    /// UTC timestamp when the current pause or interruption began, or `null`
    /// when the run is not currently paused or interrupted.
    DateTime? pausedSince,
  }) = _Run;

  /// Decodes a run; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$RunFromJson);
}
