import 'package:agentic_hive_shared/src/harnesses/harness_id.dart';
import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'chat_turn.freezed.dart';
part 'chat_turn.g.dart';

/// Execution status of one chat turn.
enum ChatTurnStatus {
  /// The harness is currently processing the turn.
  @JsonValue('running')
  running,

  /// The turn is paused waiting for a permission or question answer.
  @JsonValue('waiting')
  waiting,

  /// The turn finished successfully.
  @JsonValue('completed')
  completed,

  /// The user cancelled the turn.
  @JsonValue('cancelled')
  cancelled,

  /// The turn was interrupted by a backend restart.
  @JsonValue('interrupted')
  interrupted,

  /// The turn failed due to an error.
  @JsonValue('failed')
  failed;

  /// Whether this turn is still active.
  bool get isActive => this == running || this == waiting;
}

/// One user message and the agent's reply within a chat.
@freezed
sealed class ChatTurn with _$ChatTurn {
  /// Creates a chat turn.
  const factory({
    required String id,
    required String chatId,
    required int sequence,
    required ChatTurnStatus status,
    required DateTime startedAt,
    String? errorMessage,
    DateTime? finishedAt,

    /// Harness that ran this turn; null on turns recorded before ADR 0044.
    HarnessId? harnessId,

    /// Model override used for this turn, or null for the harness default.
    String? model,

    /// Reasoning effort override for this turn, or null for the harness
    /// default.
    String? effort,

    /// Agent identifier selected for this turn, or null when none.
    String? agentId,
  }) = _ChatTurn;

  /// Decodes a chat turn; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$ChatTurnFromJson);
}
