import 'dart:io';

import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_repository.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_session_manager.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;

/// Checks whether any active chat turn or workflow run is currently using a
/// chat's target folder (ADR 0051).
abstract interface class ChatFolderActivityChecker {
  /// Returns `Success(reason)` when a turn or run is active in [chat]'s
  /// target folder, or `Success(null)` when the folder is idle.
  Future<Result<String?>> activeWorkReason(Chat chat);
}

/// Default [ChatFolderActivityChecker] backed by [ChatSessionManager],
/// [ChatRepository], and [ActiveRunLookup].
final class LiveChatFolderActivityChecker implements ChatFolderActivityChecker {
  /// Creates a [LiveChatFolderActivityChecker].
  new({
    required this._sessions,
    required this._chats,
    required this._activeRuns,
    p.Context? pathContext,
  }) : _path = pathContext ?? p.context;

  final ChatSessionManager _sessions;
  final ChatRepository _chats;
  final ActiveRunLookup _activeRuns;
  final p.Context _path;

  @override
  Future<Result<String?>> activeWorkReason(Chat chat) async {
    final activeTurnIds = _sessions.activeTurnChatIds;
    if (activeTurnIds.contains(chat.id)) {
      return const Success<String?>(
        'Cannot modify files while a turn is active in this chat.',
      );
    }

    final targetKey = _canonicalPath(chat.targetPath);
    for (final otherChatId in activeTurnIds) {
      final other = await _chats.getById(otherChatId);
      if (other case Success<Chat>(:final value)) {
        if (_foldersOverlap(targetKey, _canonicalPath(value.targetPath))) {
          return const Success<String?>(
            'Cannot modify files while a turn is active in this folder.',
          );
        }
      }
    }

    final workspaceId = chat.workspaceId;
    if (workspaceId != null) {
      final activeFolders = await _activeRuns.activeTargetFolders(workspaceId);
      if (activeFolders case FailureResult<Set<String>>(:final failure)) {
        return FailureResult(failure);
      }
      for (final runFolder in activeFolders.valueOrNull!) {
        if (_foldersOverlap(targetKey, _canonicalPath(runFolder))) {
          return const Success<String?>(
            'Cannot modify files while a workflow run is active in this '
            'folder.',
          );
        }
      }
    }

    return const Success<String?>(null);
  }

  String _canonicalPath(String folderPath) {
    String resolved;
    try {
      final dir = Directory(folderPath);
      resolved = dir.existsSync()
          ? dir.resolveSymbolicLinksSync()
          : _path.normalize(_path.absolute(folderPath));
    } on FileSystemException {
      resolved = _path.normalize(_path.absolute(folderPath));
    }
    return _path.style == p.Style.windows ? resolved.toLowerCase() : resolved;
  }

  bool _foldersOverlap(String a, String b) =>
      _path.equals(a, b) || _path.isWithin(a, b) || _path.isWithin(b, a);
}
