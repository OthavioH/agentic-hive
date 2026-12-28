import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'chat_mention.freezed.dart';
part 'chat_mention.g.dart';

/// Kind of target offered in the chat composer's `@` mention menu.
enum ChatMentionKind {
  /// A regular file inside the chat's workspace or worktree folder.
  file,

  /// A directory inside the chat's workspace or worktree folder.
  folder,

  /// An attachment belonging to a chat without a workspace.
  attachment,
}

/// One file, folder, or attachment candidate offered by `@` mention search.
@freezed
sealed class ChatMentionCandidate with _$ChatMentionCandidate {
  /// Creates a mention candidate.
  const factory({
    /// Path that reaches the agent (POSIX relative path inside the chat's
    /// folder for files/folders, e.g. `lib/main.dart` or `lib/src/`, or the
    /// stored attachment path for a chat without a workspace).
    required String path,

    /// Human-readable short label (basename for files/folders, original file
    /// name for attachments).
    required String label,

    /// Kind of target: file, folder, or chat attachment.
    required ChatMentionKind kind,
  }) = _ChatMentionCandidate;

  /// Decodes a mention candidate; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$ChatMentionCandidateFromJson);
}

/// Response body for `GET /api/v1/chats/:id/mentions` and
/// `GET /api/v1/chats/mentions`.
@freezed
sealed class ChatMentionsResponse with _$ChatMentionsResponse {
  /// Creates a mentions search response.
  const factory({
    required List<ChatMentionCandidate> items,
    @Default(false) bool truncated,
  }) = _ChatMentionsResponse;

  /// Decodes a mentions response; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$ChatMentionsResponseFromJson);
}
