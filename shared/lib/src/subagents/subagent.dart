import 'package:agentic_hive_shared/src/chats/chat_block.dart';
import 'package:agentic_hive_shared/src/harnesses/harness_id.dart';
import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:agentic_hive_shared/src/ws/chat_event_payload.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'subagent.freezed.dart';
part 'subagent.g.dart';

/// Lifecycle status of a hive subagent (ADR 0052).
enum SubagentStatus {
  /// The subagent is currently executing.
  @JsonValue('running')
  running,

  /// The subagent finished by reporting a final answer.
  @JsonValue('finished')
  finished,

  /// The subagent failed or ended without reporting a final answer.
  @JsonValue('failed')
  failed,

  /// The subagent was stopped by the user, main agent, or backend restart.
  @JsonValue('cancelled')
  cancelled;

  /// Wire name stored in SQLite and serialized over JSON.
  String get wireName => switch (this) {
    SubagentStatus.running => 'running',
    SubagentStatus.finished => 'finished',
    SubagentStatus.failed => 'failed',
    SubagentStatus.cancelled => 'cancelled',
  };

  /// Parses [wireName]; throws a [FormatException] when unknown.
  static SubagentStatus fromWireName(String wireName) => switch (wireName) {
    'running' => SubagentStatus.running,
    'finished' => SubagentStatus.finished,
    'failed' => SubagentStatus.failed,
    'cancelled' => SubagentStatus.cancelled,
    _ => throw FormatException('Unknown SubagentStatus "$wireName".'),
  };

  /// Whether the subagent is still active.
  bool get isRunning => this == SubagentStatus.running;
}

/// Kind of main agent that owns a hive subagent.
enum SubagentOwnerKind {
  /// Started from a chat session.
  @JsonValue('chat')
  chat,

  /// Started from a workflow node attempt in a run.
  @JsonValue('run_node')
  runNode;

  /// Wire name stored in SQLite and serialized over JSON.
  String get wireName => switch (this) {
    SubagentOwnerKind.chat => 'chat',
    SubagentOwnerKind.runNode => 'run_node',
  };

  /// Parses [wireName]; throws a [FormatException] when unknown.
  static SubagentOwnerKind fromWireName(String wireName) => switch (wireName) {
    'chat' => SubagentOwnerKind.chat,
    'run_node' => SubagentOwnerKind.runNode,
    _ => throw FormatException('Unknown SubagentOwnerKind "$wireName".'),
  };
}

/// Metadata and outcome of a hive subagent (ADR 0052).
@freezed
sealed class Subagent with _$Subagent {
  /// Creates a [Subagent].
  const factory({
    required String id,
    required SubagentOwnerKind ownerKind,
    required String name,
    required String task,
    required HarnessId harnessId,
    required bool fullPermissions,
    required String targetPath,
    required SubagentStatus status,
    required DateTime createdAt,
    required DateTime updatedAt,
    String? chatId,
    String? runId,
    String? nodeId,
    int? attempt,
    String? model,
    String? effort,
    String? agentId,
    String? worktreePath,
    String? worktreeBranch,
    @Default(false) bool worktreeRemoved,
    String? finalAnswer,
    String? errorMessage,
    DateTime? finishedAt,
  }) = _Subagent;

  /// Decodes a subagent; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$SubagentFromJson);
}

/// Response body for `GET /api/v1/subagents/:id`.
@freezed
sealed class SubagentDetail with _$SubagentDetail {
  /// Creates a [SubagentDetail].
  const factory({
    required Subagent subagent,
    required List<ChatBlock> blocks,
    @Default(<ChatEventPermissionRequested>[])
    List<ChatEventPermissionRequested> pendingPermissions,
  }) = _SubagentDetail;

  /// Decodes a subagent detail; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$SubagentDetailFromJson);
}

/// Response body for listing subagents (`GET /api/v1/runs/:id/subagents`).
@freezed
sealed class SubagentListResponse with _$SubagentListResponse {
  /// Creates a [SubagentListResponse].
  const factory({required List<Subagent> items}) = _SubagentListResponse;

  /// Decodes a subagent list response; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$SubagentListResponseFromJson);
}
