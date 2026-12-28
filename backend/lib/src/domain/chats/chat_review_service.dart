import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_edit_review.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_repository.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_review_reader.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_review_watcher.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Validates that a client-supplied review file path is a safe relative path
/// without traversal segments, drive letters, or control characters.
String? validateReviewRelativePath(String raw) {
  if (raw.isEmpty) {
    return 'Query parameter "path" must not be empty.';
  }
  if (raw.contains('\x00') || raw.contains('\r') || raw.contains('\n')) {
    return 'Query parameter "path" contains invalid characters.';
  }
  if (raw.startsWith('/') || raw.startsWith(r'\')) {
    return 'Query parameter "path" must be relative.';
  }
  if (RegExp('^[a-zA-Z]:').hasMatch(raw)) {
    return 'Query parameter "path" must be relative.';
  }
  final segments = raw.split(RegExp(r'[/\\]'));
  for (final segment in segments) {
    if (segment == '..') {
      return 'Query parameter "path" must not contain ".." segments.';
    }
  }
  return null;
}

/// Domain service serving read-only review panel summaries and file diffs.
///
/// The target folder is always derived from `chatId` via [ChatRepository],
/// never from client input.
final class ChatReviewService {
  /// Creates a [ChatReviewService].
  const new({
    required this._chats,
    required this._reader,
    required this._watcher,
  });

  final ChatRepository _chats;
  final ChatReviewReader _reader;
  final ChatReviewWatcher _watcher;

  /// Returns changed files in chat [chatId]'s folder for [source] and activates
  /// live watching for that chat's folder. [ChatReviewSource.thisChat] is read
  /// from the chat's reported diffs and does not touch the folder.
  Future<Result<ChatReviewSummary>> getSummary(
    String chatId, {
    ChatReviewSource source = ChatReviewSource.uncommitted,
  }) async {
    if (source == ChatReviewSource.thisChat) {
      final detail = await _chats.getDetail(chatId);
      if (detail case FailureResult<ChatDetail>(:final failure)) {
        return FailureResult(failure);
      }
      final chatDetail = detail.valueOrNull!;
      return Success(
        chatEditSummary(chatDetail.blocks, rootDir: chatDetail.chat.targetPath),
      );
    }
    final chatResult = await _chats.getById(chatId);
    if (chatResult case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    final chat = chatResult.valueOrNull!;
    if (!Directory(chat.targetPath).existsSync()) {
      _watcher.stopChat(chatId);
      return Success(
        ChatReviewSummary(
          gitAvailable: true,
          isGitRepo: false,
          hasCommits: false,
          folderMissing: true,
          source: source,
          message: "This chat's folder no longer exists.",
        ),
      );
    }
    _watcher.watchChat(chatId, chat.targetPath);
    return await _reader.summarize(chat.targetPath, source: source);
  }

  /// Returns the diff (or binary metadata) for [path] in chat [chatId]'s
  /// folder.
  Future<Result<ChatReviewFileDiff>> getFileDiff(
    String chatId, {
    required String path,
    String? oldPath,
    ChatReviewSource source = ChatReviewSource.uncommitted,
  }) async {
    // This chat's paths are the harness's own (absolute, e.g. `C:/x/calc.py`)
    // and only key a lookup in the chat's reported diffs, so they skip the
    // relative-path check that guards filesystem reads below.
    if (source == ChatReviewSource.thisChat) {
      final detail = await _chats.getDetail(chatId);
      if (detail case FailureResult<ChatDetail>(:final failure)) {
        return FailureResult(failure);
      }
      final chatDetail = detail.valueOrNull!;
      final diff = chatEditFileDiff(
        chatDetail.blocks,
        path,
        rootDir: chatDetail.chat.targetPath,
      );
      if (diff == null) {
        return FailureResult(
          NotFoundFailure('The chat reported no change to "$path".'),
        );
      }
      return Success(diff);
    }
    final pathError = validateReviewRelativePath(path);
    if (pathError != null) {
      return FailureResult(ValidationFailure(pathError));
    }
    if (oldPath != null && oldPath.isNotEmpty) {
      final oldPathError = validateReviewRelativePath(oldPath);
      if (oldPathError != null) {
        return FailureResult(
          ValidationFailure(oldPathError.replaceAll('"path"', '"oldPath"')),
        );
      }
    }
    final chatResult = await _chats.getById(chatId);
    if (chatResult case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    final chat = chatResult.valueOrNull!;
    if (!Directory(chat.targetPath).existsSync()) {
      _watcher.stopChat(chatId);
      return FailureResult(
        ChatFolderMissingFailure(
          "This chat's folder no longer exists.",
          path: chat.targetPath,
        ),
      );
    }
    return await _reader.readFileDiff(
      chat.targetPath,
      path: path,
      oldPath: (oldPath == null || oldPath.isEmpty) ? null : oldPath,
      source: source,
    );
  }

  /// Returns the full file content (or binary metadata) for [path] in chat
  /// [chatId]'s folder.
  ///
  /// Rejects any path that attempts to leave the chat folder.
  Future<Result<ChatReviewFileContent>> getFileContent(
    String chatId, {
    required String path,
  }) async {
    final pathError = validateReviewRelativePath(path);
    if (pathError != null) {
      return FailureResult(ValidationFailure(pathError));
    }
    final normalized = _normalizeReviewRelativePath(path);
    if (normalized.isEmpty) {
      return const FailureResult(
        ValidationFailure('Query parameter "path" must refer to a file.'),
      );
    }
    final chatResult = await _chats.getById(chatId);
    if (chatResult case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    final chat = chatResult.valueOrNull!;
    if (!Directory(chat.targetPath).existsSync()) {
      _watcher.stopChat(chatId);
      return FailureResult(
        ChatFolderMissingFailure(
          "This chat's folder no longer exists.",
          path: chat.targetPath,
        ),
      );
    }
    return await _reader.readFileContent(chat.targetPath, path: normalized);
  }

  static String _normalizeReviewRelativePath(String raw) {
    final parts = raw
        .replaceAll(r'\', '/')
        .split('/')
        .where((segment) => segment.isNotEmpty && segment != '.')
        .toList();
    return parts.join('/');
  }

  /// Stops live watching for [chatId].
  void stopWatching(String chatId) => _watcher.stopChat(chatId);
}
