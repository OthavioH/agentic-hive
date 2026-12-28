import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'chat_review.freezed.dart';
part 'chat_review.g.dart';

/// Source shown in a chat's review panel (ADR 0051).
enum ChatReviewSource {
  /// Staged, unstaged, and untracked changes in the chat folder.
  uncommitted,

  /// Whole branch diff against its base branch (added in #618).
  branch,

  /// Changes reported directly by the harness during this chat (added in #618).
  thisChat,
}

/// Change kind for one entry in the review panel file list.
enum ChatReviewFileStatus {
  /// Tracked file with content or mode changes.
  modified,

  /// Tracked file newly staged in the index.
  added,

  /// Tracked file deleted from the index or working tree.
  deleted,

  /// Tracked file renamed from [ChatReviewFile.oldPath] to
  /// [ChatReviewFile.path].
  renamed,

  /// New file in the working tree that is not tracked by git.
  untracked,
}

/// One changed file listed in a [ChatReviewSummary].
@freezed
sealed class ChatReviewFile with _$ChatReviewFile {
  /// Creates a review file entry.
  const factory({
    /// Current POSIX path, relative to the chat folder.
    required String path,

    /// Overall change kind of the file.
    required ChatReviewFileStatus status,

    /// Previous POSIX path when [status] is [ChatReviewFileStatus.renamed].
    String? oldPath,

    /// Whether the file has staged changes in the git index.
    @Default(false) bool staged,

    /// Whether the file has unstaged changes or is untracked.
    @Default(false) bool unstaged,

    /// Whether either side of the change is binary.
    @Default(false) bool isBinary,

    /// Lines added across the file (0 for binary or when [statsTruncated]).
    @Default(0) int addedLines,

    /// Lines removed across the file (0 for binary or when [statsTruncated]).
    @Default(0) int removedLines,

    /// Size in bytes of the old version, when known.
    int? oldSizeBytes,

    /// Size in bytes of the new version, when known.
    int? newSizeBytes,

    /// Whether line counts could not be computed (for example an oversized
    /// untracked file).
    @Default(false) bool statsTruncated,
  }) = _ChatReviewFile;

  /// Decodes a review file entry; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$ChatReviewFileFromJson);
}

/// Summary response for `GET /api/v1/chats/<id>/review`.
@freezed
sealed class ChatReviewSummary with _$ChatReviewSummary {
  /// Creates a review summary.
  const factory({
    /// Whether `git` is installed and callable on this machine.
    required bool gitAvailable,

    /// Whether the chat's folder is inside a git repository.
    required bool isGitRepo,

    /// Whether the repository has at least one commit (`HEAD` exists).
    required bool hasCommits,

    /// Whether the chat's folder is missing on disk.
    required bool folderMissing,

    /// Review source represented by this summary.
    @Default(ChatReviewSource.uncommitted) ChatReviewSource source,

    /// Current branch name, or `null` when detached or unavailable.
    String? branch,

    /// Branch that [ChatReviewSource.branch] is compared with, or `null` when
    /// the base is unknown or another source is shown.
    String? baseBranch,

    /// Optional status note (for example when git or the folder is missing).
    String? message,

    /// Changed files, capped when the working tree has too many entries.
    @Default(<ChatReviewFile>[]) List<ChatReviewFile> files,

    /// Sum of added lines across listed non-binary files.
    @Default(0) int totalAddedLines,

    /// Sum of removed lines across listed non-binary files.
    @Default(0) int totalRemovedLines,

    /// Whether [files] was capped below [totalFileCount].
    @Default(false) bool truncated,

    /// Total number of changed files detected before capping.
    @Default(0) int totalFileCount,
  }) = _ChatReviewSummary;

  /// Decodes a review summary; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$ChatReviewSummaryFromJson);
}

/// Unified diff response for `GET /api/v1/chats/<id>/review/diff`.
@freezed
sealed class ChatReviewFileDiff with _$ChatReviewFileDiff {
  /// Creates a single-file diff response.
  const factory({
    /// Current POSIX path, relative to the chat folder.
    required String path,

    /// Overall change kind of the file.
    required ChatReviewFileStatus status,

    /// Whether either side of the change is binary.
    required bool isBinary,

    /// Previous POSIX path when [status] is [ChatReviewFileStatus.renamed].
    String? oldPath,

    /// Whether [unifiedDiff] was truncated by byte or line limits.
    @Default(false) bool truncated,

    /// Standard git unified diff text; empty for binary or empty files.
    @Default('') String unifiedDiff,

    /// Full added line count when known.
    @Default(0) int addedLines,

    /// Full removed line count when known.
    @Default(0) int removedLines,

    /// Size in bytes of the old version, when known.
    int? oldSizeBytes,

    /// Size in bytes of the new version, when known.
    int? newSizeBytes,

    /// Optional human-readable notice (truncation, symlink guard, etc.).
    String? notice,
  }) = _ChatReviewFileDiff;

  /// Decodes a file diff; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$ChatReviewFileDiffFromJson);
}

/// Full file content response for `GET /api/v1/chats/<id>/review/file`.
@freezed
sealed class ChatReviewFileContent with _$ChatReviewFileContent {
  /// Creates a full file content response.
  const factory({
    /// Normalized POSIX path, relative to the chat folder.
    required String path,

    /// Whether the file is binary (not decoded as text).
    required bool isBinary,

    /// UTF-8 decoded file content; empty for binary or empty files.
    @Default('') String content,

    /// Whether [content] was truncated by byte or line limits.
    @Default(false) bool truncated,

    /// Number of lines present in [content] (0 for binary or empty files).
    @Default(0) int lineCount,

    /// Size of the file on disk in bytes, when known.
    int? sizeBytes,

    /// Optional human-readable notice (for example a truncation message).
    String? notice,
  }) = _ChatReviewFileContent;

  /// Decodes a full file response; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$ChatReviewFileContentFromJson);
}

/// Request body for `POST /api/v1/chats/<id>/review/discard`.
@freezed
sealed class DiscardChatReviewFileRequest with _$DiscardChatReviewFileRequest {
  /// Creates a single-file discard request.
  const factory({
    /// POSIX path relative to the chat folder.
    required String path,

    /// Optional previous POSIX path when discarding a rename.
    String? oldPath,
  }) = _DiscardChatReviewFileRequest;

  /// Decodes a discard request; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$DiscardChatReviewFileRequestFromJson);
}

/// Response body for `POST /api/v1/chats/<id>/review/discard`.
@freezed
sealed class ChatReviewDiscardResult with _$ChatReviewDiscardResult {
  /// Creates a discard result carrying the undo handle.
  const factory({
    /// Opaque identifier of the saved backup used to undo this discard.
    required String undoId,

    /// Normalized POSIX path relative to the chat folder that was discarded.
    required String path,

    /// Change kind that was discarded.
    required ChatReviewFileStatus status,

    /// Previous POSIX path when the discarded change was a rename.
    String? oldPath,
  }) = _ChatReviewDiscardResult;

  /// Decodes a discard result; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$ChatReviewDiscardResultFromJson);
}

/// Request body for `POST /api/v1/chats/<id>/review/undo`.
@freezed
sealed class UndoChatReviewDiscardRequest with _$UndoChatReviewDiscardRequest {
  /// Creates an undo-discard request.
  const factory({
    /// Opaque identifier returned by `POST /api/v1/chats/<id>/review/discard`.
    required String undoId,
  }) = _UndoChatReviewDiscardRequest;

  /// Decodes an undo request; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$UndoChatReviewDiscardRequestFromJson);
}

/// Response body for `POST /api/v1/chats/<id>/review/undo`.
@freezed
sealed class ChatReviewUndoResult with _$ChatReviewUndoResult {
  /// Creates an undo result.
  const factory({
    /// Normalized POSIX path relative to the chat folder that was restored.
    required String path,

    /// Previous POSIX path when the restored change was a rename.
    String? oldPath,

    /// Whether the file was restored.
    @Default(true) bool restored,
  }) = _ChatReviewUndoResult;

  /// Decodes an undo result; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$ChatReviewUndoResultFromJson);
}
