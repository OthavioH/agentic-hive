import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'chat_presence_payload.freezed.dart';
part 'chat_presence_payload.g.dart';

/// Payload of `chat.viewed` and `chat.closed` client WebSocket messages.
@freezed
sealed class ChatPresencePayload with _$ChatPresencePayload {
  /// Creates a chat presence payload.
  const factory({required String chatId}) = _ChatPresencePayload;

  /// Decodes a chat presence payload; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$ChatPresencePayloadFromJson);
}
