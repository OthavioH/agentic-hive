import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'chat_command.freezed.dart';
part 'chat_command.g.dart';

/// Group a slash command belongs to in the chat composer command menu.
enum ChatCommandGroup {
  /// Built-in Agentic Hive commands (`/mcp`, `/skills`, `/model`, ...).
  hive,

  /// Skills announced by the harness or discovered from `.agents/skills`.
  skills,

  /// Commands announced by the active harness.
  harness,
}

/// One slash command advertised by a harness ACP session or skill loader.
@freezed
sealed class ChatAvailableCommand with _$ChatAvailableCommand {
  /// Creates an available slash command.
  const factory({
    required String name,
    @Default('') String description,
    String? inputHint,
    @Default(ChatCommandGroup.harness) ChatCommandGroup group,
    String? skillPath,
  }) = _ChatAvailableCommand;

  /// Decodes a command; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$ChatAvailableCommandFromJson);
}

/// Response body for `GET /api/v1/chats/commands` and
/// `GET /api/v1/chats/:id/commands`.
@freezed
sealed class ChatCommandsResponse with _$ChatCommandsResponse {
  /// Creates a commands response.
  const factory({required List<ChatAvailableCommand> commands}) =
      _ChatCommandsResponse;

  /// Decodes a commands response; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$ChatCommandsResponseFromJson);
}
