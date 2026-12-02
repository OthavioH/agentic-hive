import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:agentic_hive_shared/src/pauses/pause_kind.dart';
import 'package:agentic_hive_shared/src/pauses/pause_status.dart';
import 'package:agentic_hive_shared/src/pauses/permission_request.dart';
import 'package:agentic_hive_shared/src/pauses/question.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'pause.freezed.dart';
part 'pause.g.dart';

/// A durable human-in-the-loop pause for a workflow run (`HumanApprovalNode`
/// or `ask_human`).
@freezed
sealed class Pause with _$Pause {
  /// Creates a pause record.
  const factory({
    required String id,
    required String runId,
    required String nodeId,
    required PauseKind kind,
    required PauseStatus status,
    required String workflowName,
    required String nodeLabel,
    required DateTime createdAt,
    String? title,
    String? instructions,
    @Default(true) bool allowFeedback,

    /// Ordered questions of an `askHuman` pause.
    @Default(<Question>[]) List<Question> questions,

    /// Answers for an `askHuman` pause, one per question when answered; a
    /// blank string marks a skipped question.
    List<String>? answers,
    String? decision,
    String? feedback,

    /// Chosen option id of an answered `permissionRequest` pause.
    String? answer,

    /// Original JSON proposal value read from the source node.
    Object? proposal,

    /// Optional JSON Schema text snapshotted at pause creation.
    String? proposalSchema,

    /// Label of the source node that produced [proposal].
    String? proposalSource,

    /// Edited JSON proposal value approved by the human when it differs from
    /// [proposal].
    Object? editedProposal,
    DateTime? answeredAt,

    /// Id of the parent run when this pause belongs to a child run started by
    /// a fan-out node; null for ordinary runs.
    String? parentRunId,

    /// What the harness asked, for a `PauseKind.permissionRequest` pause.
    PermissionRequest? permissionRequest,
  }) = _Pause;

  /// Decodes a pause; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$PauseFromJson);
}
