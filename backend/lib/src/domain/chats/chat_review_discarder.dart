import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Discards one file's uncommitted git changes in a chat's folder after saving
/// a backup under app data so the discard can be undone (ADR 0051).
abstract interface class ChatReviewDiscarder {
  /// Saves the current uncommitted content of [path] (and [oldPath] when
  /// renamed) under [undoRootDir], then discards its uncommitted changes in
  /// [folderPath].
  Future<Result<ChatReviewDiscardResult>> discardFile(
    String folderPath, {
    required String undoRootDir,
    required String path,
    String? oldPath,
  });

  /// Restores the content saved for [undoId] under [undoRootDir] back into
  /// [folderPath], unless the affected file(s) changed after the discard.
  Future<Result<ChatReviewUndoResult>> undoDiscard(
    String folderPath, {
    required String undoRootDir,
    required String undoId,
  });
}
