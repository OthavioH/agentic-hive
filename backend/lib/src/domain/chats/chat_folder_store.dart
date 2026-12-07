import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:logging/logging.dart';

/// Persistence port for backend-managed per-chat folders under `<chatsDir>/<id>`.
///
/// Only ever touches `<chatsDir>/<id>`; never modifies workspace checkouts or
/// git worktrees.
abstract interface class ChatFolderStore {
  /// Returns `<chatsDir>/<chatId>/scratch`.
  String scratchDir(String chatId);

  /// Creates `<chatsDir>/<chatId>/scratch` recursively and returns its path.
  Future<Result<String>> createScratch(String chatId);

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
