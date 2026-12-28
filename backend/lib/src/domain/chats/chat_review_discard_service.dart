import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/chats/folder_operation_queue.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_folder_activity_checker.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_folder_store.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_repository.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_review_discarder.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_review_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Domain service for the review panel's only write: discarding one file's
/// uncommitted changes, with undo (ADR 0051).
///
/// The target folder is always derived from `chatId`, never from client input,
/// and nothing runs while a turn or workflow run is active in that folder.
final class ChatReviewDiscardService {
  /// Creates a [ChatReviewDiscardService].
  const new({
    required this._chats,
    required this._folders,
    required this._activity,
    required this._discarder,
    required this._queue,
  });

  final ChatRepository _chats;
  final ChatFolderStore _folders;
  final ChatFolderActivityChecker _activity;
  final ChatReviewDiscarder _discarder;
  final FolderOperationQueue _queue;

  /// Discards the uncommitted changes of `request.path` in chat [chatId]'s
  /// folder after saving a backup.
  Future<Result<ChatReviewDiscardResult>> discard(
    String chatId,
    DiscardChatReviewFileRequest request,
  ) async {
    final path = _validated(request.path, 'path');
    if (path.failure != null) return FailureResult(path.failure!);
    String? oldPath;
    if (request.oldPath != null && request.oldPath!.isNotEmpty) {
      final old = _validated(request.oldPath!, 'oldPath');
      if (old.failure != null) return FailureResult(old.failure!);
      oldPath = old.value;
    }
    final chat = await _usableChat(chatId);
    if (chat case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    final target = chat.valueOrNull!.targetPath;
    return await _queue.run(target, () async {
      final busy = await _busy(chat.valueOrNull!);
      if (busy != null) return FailureResult(busy);
      return await _discarder.discardFile(
        target,
        undoRootDir: _folders.reviewUndoDir(chatId),
        path: path.value!,
        oldPath: oldPath,
      );
    });
  }

  /// Restores what `request.undoId` saved, unless the file changed since.
  Future<Result<ChatReviewUndoResult>> undo(
    String chatId,
    UndoChatReviewDiscardRequest request,
  ) async {
    final chat = await _usableChat(chatId);
    if (chat case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    final target = chat.valueOrNull!.targetPath;
    return await _queue.run(target, () async {
      final busy = await _busy(chat.valueOrNull!);
      if (busy != null) return FailureResult(busy);
      return await _discarder.undoDiscard(
        target,
        undoRootDir: _folders.reviewUndoDir(chatId),
        undoId: request.undoId,
      );
    });
  }

  Future<Failure?> _busy(Chat chat) async {
    final reason = await _activity.activeWorkReason(chat);
    return switch (reason) {
      FailureResult<String?>(:final failure) => failure,
      Success<String?>(:final value) when value != null => ConflictFailure(
        value,
      ),
      _ => null,
    };
  }

  Future<Result<Chat>> _usableChat(String chatId) async {
    final chat = await _chats.getById(chatId);
    if (chat case Success<Chat>(:final value)) {
      if (!Directory(value.targetPath).existsSync()) {
        return FailureResult(
          ChatFolderMissingFailure(
            "This chat's folder no longer exists.",
            path: value.targetPath,
          ),
        );
      }
    }
    return chat;
  }

  ({String? value, Failure? failure}) _validated(String raw, String field) {
    final error = validateReviewRelativePath(raw);
    if (error != null) {
      return (
        value: null,
        failure: ValidationFailure(
          error
              .replaceAll('Query parameter ', 'Field ')
              .replaceAll('"path"', '"$field"'),
        ),
      );
    }
    final parts = raw
        .replaceAll(r'\', '/')
        .split('/')
        .where((segment) => segment.isNotEmpty && segment != '.');
    if (parts.isEmpty) {
      return (
        value: null,
        failure: ValidationFailure('Field "$field" must refer to a file.'),
      );
    }
    return (value: parts.join('/'), failure: null);
  }
}
