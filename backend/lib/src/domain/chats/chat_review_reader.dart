import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Read-only reader for changes in a chat's target folder (ADR 0051).
///
/// Implementations must never modify the folder, repository, index, or HEAD.
abstract interface class ChatReviewReader {
  /// Summarizes changed files for [folderPath] under [source].
  Future<Result<ChatReviewSummary>> summarize(
    String folderPath, {
    ChatReviewSource source = ChatReviewSource.uncommitted,
  });

  /// Reads the unified diff (or binary metadata) for one file in [folderPath].
  Future<Result<ChatReviewFileDiff>> readFileDiff(
    String folderPath, {
    required String path,
    String? oldPath,
    ChatReviewSource source = ChatReviewSource.uncommitted,
  });

  /// Reads the full content (or binary metadata) for one file in [folderPath].
  ///
  /// Must never serve files outside [folderPath] (including via symlinks).
  Future<Result<ChatReviewFileContent>> readFileContent(
    String folderPath, {
    required String path,
  });
}
