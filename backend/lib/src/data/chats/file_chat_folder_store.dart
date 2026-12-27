import 'dart:io';
import 'dart:typed_data';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_folder_store.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:logging/logging.dart';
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
  Future<Result<String>> createScratch(String chatId) =>
      _createDir(scratchDir(chatId), 'scratch', chatId);

  @override
  String attachmentsDir(String chatId) =>
      _path.join(_chatsDir, chatId, 'attachments');

  @override
  Future<Result<String>> createAttachmentsDir(String chatId) =>
      _createDir(attachmentsDir(chatId), 'attachments', chatId);

  @override
  String mcpDir(String chatId) => _path.join(_chatsDir, chatId, 'mcp');

  Future<Result<String>> _createDir(
    String path,
    String kind,
    String chatId,
  ) async {
    try {
      final dir = Directory(path);
      await dir.create(recursive: true);
      return Success(dir.path);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to create $kind folder for chat "$chatId".',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<Result<void>> writeAttachments(
    String chatId,
    List<(String storedFileName, Uint8List bytes)> files,
  ) async {
    if (files.isEmpty) return const Success<void>(null);
    final dirPath = attachmentsDir(chatId);
    final written = <String>[];
    try {
      await Directory(dirPath).create(recursive: true);
      for (final (storedFileName, bytes) in files) {
        final filePath = _path.join(dirPath, storedFileName);
        await File(filePath).writeAsBytes(bytes, flush: true);
        written.add(storedFileName);
      }
      return const Success<void>(null);
    } on Object catch (error) {
      await deleteAttachmentFilesBestEffort(chatId, written);
      return FailureResult(
        PersistenceFailure(
          'Failed to write attachments for chat "$chatId".',
          cause: error,
        ),
      );
    }
  }

  @override
  Future<void> deleteAttachmentFilesBestEffort(
    String chatId,
    List<String> storedFileNames,
  ) async {
    if (storedFileNames.isEmpty) return;
    final dirPath = attachmentsDir(chatId);
    for (final storedFileName in storedFileNames) {
      try {
        final file = File(_path.join(dirPath, storedFileName));
        if (file.existsSync()) {
          await file.delete();
        }
      } on Object catch (error) {
        Logger('chats').warning(
          LogEvent(
            'chats.attachment_delete_failed',
            fields: {
              'chatId': chatId,
              'file': storedFileName,
              'error': '$error',
            },
          ),
        );
      }
    }
  }

  @override
  Future<Result<List<String>>> listChatIds() async {
    try {
      final root = Directory(_chatsDir);
      if (!root.existsSync()) {
        return const Success<List<String>>([]);
      }
      final ids = <String>[];
      await for (final entity in root.list(followLinks: false)) {
        if (entity is Directory) {
          ids.add(_path.basename(entity.path));
        }
      }
      return Success(ids);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure('Failed to list chat directories.', cause: error),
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
