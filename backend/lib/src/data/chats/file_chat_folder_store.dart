import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_folder_store.dart';
import 'package:path/path.dart' as p;

/// Filesystem [ChatFolderStore] rooted at [_chatsDir].
final class FileChatFolderStore implements ChatFolderStore {
  /// Creates a folder store under [_chatsDir].
  new({required this._chatsDir, p.Context? pathContext})
    : _path = pathContext ?? p.context;

  final String _chatsDir;
  final p.Context _path;

  @override
  String scratchDir(String chatId) => _path.join(_chatsDir, chatId, 'scratch');

  @override
  Future<Result<String>> createScratch(String chatId) async {
    try {
      final dir = Directory(scratchDir(chatId));
      await dir.create(recursive: true);
      return Success(dir.path);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to create scratch folder for chat "$chatId".',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> deleteChat(String chatId) async {
    try {
      final dir = Directory(_path.join(_chatsDir, chatId));
      for (var i = 0; dir.existsSync(); i++) {
        try {
          dir.deleteSync(recursive: true);
        } on FileSystemException {
          if (i >= 10) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      }
      return const Success<void>(null);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to delete folder for chat "$chatId".',
          cause: error,
        ),
      );
    }
  }
}
