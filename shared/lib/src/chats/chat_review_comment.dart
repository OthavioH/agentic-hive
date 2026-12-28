import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'chat_review_comment.freezed.dart';
part 'chat_review_comment.g.dart';

/// Side of a diff a line review comment anchors to.
enum ChatReviewCommentSide {
  /// New / working-tree / full-file side (default).
  @JsonValue('new')
  newSide,

  /// Old / removed side of a diff.
  @JsonValue('old')
  oldSide,
}

/// A review comment left on a file, single line, or line range in a chat
/// (ADR 0051).
///
/// Unsent comments are stored with the chat until sent, then travel with the
/// next message as path, line, quoted code, and text.
@freezed
sealed class ChatReviewComment with _$ChatReviewComment {
  /// Creates a review comment.
  const factory({
    /// Unique identifier of this comment.
    required String id,

    /// Normalized POSIX path relative to the chat folder.
    required String path,

    /// User's comment text.
    required String body,

    /// UTC creation timestamp.
    required DateTime createdAt,

    /// 1-based start line, or `null` for a file-level comment.
    int? startLine,

    /// 1-based inclusive end line for a range, or `null` for a single line or
    /// file-level comment.
    int? endLine,

    /// Diff side the line numbers refer to ([ChatReviewCommentSide.newSide] by
    /// default).
    @Default(ChatReviewCommentSide.newSide) ChatReviewCommentSide side,

    /// Quoted code snippet from the commented line(s), if any.
    @Default('') String quotedCode,
  }) = _ChatReviewComment;

  /// Decodes a review comment; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$ChatReviewCommentFromJson);
}

/// Request body for `POST /api/v1/chats/:id/review/comments`.
@freezed
sealed class CreateChatReviewCommentRequest
    with _$CreateChatReviewCommentRequest {
  /// Creates a request to add an unsent review comment.
  const factory({
    /// POSIX path relative to the chat folder.
    required String path,

    /// User's comment text.
    required String body,

    /// 1-based start line, or `null` for a file-level comment.
    int? startLine,

    /// 1-based inclusive end line for a range, or `null` for a single line or
    /// file-level comment.
    int? endLine,

    /// Diff side the line numbers refer to.
    @Default(ChatReviewCommentSide.newSide) ChatReviewCommentSide side,

    /// Quoted code snippet from the commented line(s).
    @Default('') String quotedCode,
  }) = _CreateChatReviewCommentRequest;

  /// Decodes a create-review-comment request; throws a [FormatException] on a
  /// bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$CreateChatReviewCommentRequestFromJson);
}

/// Request body for `PATCH /api/v1/chats/:id/review/comments/:commentId`.
@freezed
sealed class UpdateChatReviewCommentRequest
    with _$UpdateChatReviewCommentRequest {
  /// Creates a request to update an unsent review comment's text.
  const factory({required String body}) = _UpdateChatReviewCommentRequest;

  /// Decodes an update-review-comment request; throws a [FormatException] on a
  /// bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$UpdateChatReviewCommentRequestFromJson);
}
