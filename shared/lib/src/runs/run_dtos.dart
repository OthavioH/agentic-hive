import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:agentic_hive_shared/src/runs/checkpoint.dart';
import 'package:agentic_hive_shared/src/runs/node_override.dart';
import 'package:agentic_hive_shared/src/runs/run_attachment.dart';
import 'package:agentic_hive_shared/src/runs/run_event.dart';
import 'package:agentic_hive_shared/src/runs/run_output_stream.dart';
import 'package:agentic_hive_shared/src/runs/run_summary.dart';
import 'package:agentic_hive_shared/src/runs/transcript_entry.dart';
import 'package:agentic_hive_shared/src/workspace/workspace_isolation_mode.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'run_dtos.freezed.dart';
part 'run_dtos.g.dart';

/// Where a run executes inside its workspace (ADR 0025).
///
/// At most one run is active per target folder, the primary checkout included.
@Freezed(unionKey: 'type')
sealed class RunTarget with _$RunTarget {
  /// The workspace's primary checkout, in direct mode.
  const factory primary() = RunTargetPrimary;

  /// An existing worktree of the workspace, by its [worktreeId].
  const factory worktree({required String worktreeId}) = RunTargetWorktree;

  /// A worktree created on the fly for this run.
  ///
  /// [name] defaults to the run id, [branch] to `hive/<runId>` and
  /// [baseBranch] to the branch checked out in the primary checkout.
  const factory newWorktree({
    String? name,
    String? branch,
    String? baseBranch,
  }) = RunTargetNewWorktree;

  /// Decodes a run target; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$RunTargetFromJson);
}

/// Request body for `POST /api/v1/runs`.
///
/// The run belongs to a workspace (ADR 0025): [workspaceId] is the id of a
/// registered workspace. There is no path in the request. [target] says where
/// the run executes; when null the run executes in the primary checkout
/// (direct). The default isolation mode is a client-side default: clients
/// preselect a target from the effective execution settings. The server
/// ignores [workspaceIsolationMode]. Node overrides apply to this run only, by
/// node id. [attachments] are optional Run attachments sent inline (ADR 0030).
@freezed
sealed class StartRunRequest with _$StartRunRequest {
  /// Creates a start-run request.
  const factory({
    required String workflowId,
    required String workspaceId,
    RunTarget? target,
    WorkspaceIsolationMode? workspaceIsolationMode,
    List<String>? ignorePatterns,
    String? input,
    Map<String, NodeOverride>? nodeOverrides,
    List<RunAttachmentPayload>? attachments,

    /// Whether to remove a newly created worktree when the run finishes
    /// (ADR 0037). Absent means use the global setting; ignored (stored as
    /// keep) unless the target is a new worktree.
    bool? removeWorktreeOnFinish,
  }) = _StartRunRequest;

  /// Decodes a start-run request; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$StartRunRequestFromJson);
}

/// One line of captured output from a node attempt log.
///
/// [chunk] is exactly one line without its line terminator (it may be empty
/// for a blank line). A PTY runner's final unterminated line is flushed as
/// one entry too.
///
/// [offset] is the strictly increasing 1-based sequence number assigned to
/// this chunk within its `(runId, nodeId, attempt)` log stream. It matches
/// `RunOutputPayload.offset` on WebSocket `run.output` frames so clients can
/// deduplicate REST snapshots against live WebSocket chunks.
@freezed
sealed class RunLogEntry with _$RunLogEntry {
  /// Creates a run log entry.
  const factory({
    required RunOutputStream stream,
    required String chunk,
    required DateTime timestamp,
    @Default(0) int offset,
  }) = _RunLogEntry;

  /// Decodes a run log entry; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$RunLogEntryFromJson);
}

/// Response body for `GET /api/v1/runs/:id/nodes/:nodeId/logs`.
///
/// [offset] is the 1-based sequence number of the last entry included in
/// [entries] (or `0` when [entries] is empty). Live `run.output` WebSocket
/// frames with `payload.offset <= response.offset` are already represented in
/// [entries] and should be skipped when merging live output after a REST fetch.
///
/// [transcript] holds the interpreted [TranscriptEntry] items for [entries]
/// (or the suffix matching a tailed read), and [rawLogTruncated] is `true`
/// when the attempt's raw log hit its size cap (whereas [truncated] is `true`
/// when the response was tailed or capped).
@freezed
sealed class RunNodeLogsResponse with _$RunNodeLogsResponse {
  /// Creates a run-node-logs response.
  const factory({
    required String runId,
    required String nodeId,
    required int attempt,
    @Default(<int>[]) List<int> availableAttempts,
    @Default(<RunLogEntry>[]) List<RunLogEntry> entries,
    @Default(false) bool truncated,
    @Default(0) int offset,
    @Default(<TranscriptEntry>[]) List<TranscriptEntry> transcript,
    @Default(false) bool rawLogTruncated,
  }) = _RunNodeLogsResponse;

  /// Decodes a run-node-logs response; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$RunNodeLogsResponseFromJson);
}

/// Paginated response body for `GET /api/v1/runs`.
@freezed
sealed class RunsListResponse with _$RunsListResponse {
  /// Creates a runs-list response.
  const factory({required List<RunSummary> items, required int total}) =
      _RunsListResponse;

  /// Decodes a runs-list response; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$RunsListResponseFromJson);
}

/// Paginated response body for `GET /api/v1/runs/:id/events`.
@freezed
sealed class RunEventsResponse with _$RunEventsResponse {
  /// Creates a run-events response.
  const factory({required List<RunEvent> items, required int lastSequence}) =
      _RunEventsResponse;

  /// Decodes a run-events response; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$RunEventsResponseFromJson);
}

/// Response body for `GET /api/v1/runs/:id/checkpoints`.
@freezed
sealed class RunCheckpointsResponse with _$RunCheckpointsResponse {
  /// Creates a run-checkpoints response.
  const factory({required List<Checkpoint> items}) = _RunCheckpointsResponse;

  /// Decodes a run-checkpoints response; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$RunCheckpointsResponseFromJson);
}
