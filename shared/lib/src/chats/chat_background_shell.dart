import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'chat_background_shell.freezed.dart';
part 'chat_background_shell.g.dart';

/// Lifecycle status of a background shell running inside a chat session.
enum ChatBackgroundShellStatus {
  /// Currently running in the background.
  @JsonValue('running')
  running,

  /// Exited on its own without error.
  @JsonValue('completed')
  completed,

  /// Stopped by the user or when the session ended.
  @JsonValue('stopped')
  stopped,

  /// Exited with a failure.
  @JsonValue('failed')
  failed;

  /// Whether the shell is still running.
  bool get isRunning => this == running;
}

/// A command running in the background of an active chat session.
@freezed
sealed class ChatBackgroundShell with _$ChatBackgroundShell {
  /// Creates a background shell snapshot.
  const factory({
    required String id,
    required String name,
    required String command,
    required ChatBackgroundShellStatus status,
    required DateTime startedAt,
    DateTime? finishedAt,
    String? toolCallId,
    @Default(true) bool canStop,
    @Default('') String output,
    @Default(false) bool outputTruncated,
    int? exitCode,
  }) = _ChatBackgroundShell;

  /// Decodes a background shell; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$ChatBackgroundShellFromJson);
}
