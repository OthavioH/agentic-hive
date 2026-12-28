import 'package:agentic_hive_shared/src/chats/chat_block.dart';
import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:agentic_hive_shared/src/subagents/subagent.dart';
import 'package:agentic_hive_shared/src/ws/chat_event_payload.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'subagent_event_payload.freezed.dart';
part 'subagent_event_payload.g.dart';

/// Payload of a `subagent.event` WebSocket message (ADR 0052).
@Freezed(unionKey: 'type')
sealed class SubagentEventPayload with _$SubagentEventPayload {
  /// A subagent was created or its status/metadata changed.
  const factory upserted({required Subagent subagent}) = SubagentEventUpserted;

  /// A transcript block of [subagentId] was inserted or updated.
  const factory blockUpserted({
    required String subagentId,
    required ChatBlock block,
  }) = SubagentEventBlockUpserted;

  /// An incremental markdown delta for an agent message block of [subagentId].
  const factory markdownDelta({
    required String subagentId,
    required String blockId,
    required String text,
  }) = SubagentEventMarkdownDelta;

  /// An incremental text delta for a thought block of [subagentId].
  const factory thinkingDelta({
    required String subagentId,
    required String blockId,
    required String text,
  }) = SubagentEventThinkingDelta;

  /// The subagent requested permission for a tool call.
  const factory permissionRequested({
    required String subagentId,
    required String requestId,
    required String toolTitle,
    required List<ChatPermissionOption> options,
    @Default('other') String toolKind,
    String? details,
    String? subagentName,
  }) = SubagentEventPermissionRequested;

  /// A pending permission request of [subagentId] was resolved.
  const factory permissionResolved({
    required String subagentId,
    required String requestId,
    String? optionId,
  }) = SubagentEventPermissionResolved;

  /// Decodes a subagent event payload; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$SubagentEventPayloadFromJson);
}
