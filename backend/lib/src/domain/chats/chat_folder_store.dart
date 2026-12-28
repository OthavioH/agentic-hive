import 'dart:typed_data';

import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';

/// Metadata for a disk-path attachment that passed streaming validation and was
/// copied into the chat's attachments folder.
typedef CopiedChatAttachment = ({
  String storedFileName,
  String mimeType,
  int sizeBytes,
  ChatAttachmentKind kind,
});

/// Persistence port for backend-managed per-chat folders under `<chatsDir>/<id>`.
///
/// Only ever touches `<chatsDir>/<id>`; never modifies workspace checkouts or
/// git worktrees.
abstract interface class ChatFolderStore {
  /// Returns `<chatsDir>/<chatId>/scratch`.
  String scratchDir(String chatId);

  /// Creates `<chatsDir>/<chatId>/scratch` recursively and returns its path.
  Future<Result<String>> createScratch(String chatId);

  /// Returns `<chatsDir>/<chatId>/attachments`.
  String attachmentsDir(String chatId);

  /// Creates `<chatsDir>/<chatId>/attachments` recursively and returns its
  /// path.
  Future<Result<String>> createAttachmentsDir(String chatId);

  /// Returns `<chatsDir>/<chatId>/mcp`, for the MCP configuration of the
  /// chat's harness process. Not created.
  String mcpDir(String chatId);

  /// Returns `<chatsDir>/<chatId>/tool_images`, for inline images returned by
  /// tool calls.
  String toolImagesDir(String chatId);

  /// Returns `<chatsDir>/<chatId>/review_undo`, for pre-discard backups used
  /// to undo single-file discards (ADR 0051).
  String reviewUndoDir(String chatId);

  /// Writes one validated inline tool-result image to
  /// `<chatsDir>/<chatId>/tool_images/<imageId>.<extension>` with
  /// `flush: true`.
  Future<Result<String>> writeToolImage(
    String chatId, {
    required String imageId,
    required String extension,
    required Uint8List bytes,
  });

  /// Writes [files] under `<chatsDir>/<chatId>/attachments` with `flush: true`.
  ///
  /// On failure, deletes only the files written by this call and returns a
  /// `PersistenceFailure`.
  Future<Result<void>> writeAttachments(
    String chatId,
    List<(String storedFileName, Uint8List bytes)> files,
  );

  /// Stream-copies [sourcePath] into `<chatsDir>/<chatId>/attachments` from a
  /// single open file handle while enforcing ADR 0050 limits and detecting its
  /// content type.
  ///
  /// Deletes any temporary file on failure.
  Future<Result<CopiedChatAttachment>> copyAttachment(
    String chatId, {
    required String sourcePath,
    required String attachmentId,
    required String fileName,
    required int blockBytesSoFar,
    required int index,
  });

  /// Deletes [storedFileNames] under `<chatsDir>/<chatId>/attachments`; logs
  /// failures and never throws.
  Future<void> deleteAttachmentFilesBestEffort(
    String chatId,
    List<String> storedFileNames,
  );

  /// Deletes `<chatsDir>/<chatId>/attachments` if it exists and is empty.
  /// Never throws.
  Future<void> deleteEmptyAttachmentsDirBestEffort(String chatId);

  /// Lists chat directory names under `<chatsDir>`, or empty when missing.
  Future<Result<List<String>>> listChatIds();

  /// Deletes `<chatsDir>/<chatId>` recursively (no-op if absent).
  Future<Result<void>> deleteChat(String chatId);
}

/// Best-effort cleanup for chat folders.
extension ChatFolderCleanup on ChatFolderStore {
  /// Deletes `<chatsDir>/<chatId>`; logs failures and never throws.
  Future<void> deleteChatBestEffort(String chatId) async {
    Object? error;
    try {
      final result = await deleteChat(chatId);
      if (result case FailureResult(:final failure)) error = failure.message;
    } on Object catch (e) {
      error = e;
    }
    if (error != null) {
      Logger('chats').warning(
        LogEvent(
          'chats.folder_delete_failed',
          fields: {'chatId': chatId, 'error': '$error'},
        ),
      );
    }
  }
}
