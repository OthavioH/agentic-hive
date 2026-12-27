import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_backend/src/domain/chats/chat_review_watcher.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

/// Filesystem-backed [ChatReviewWatcher] with per-chat trailing debounce,
/// `.git/` noise filtering (so index locks and object writes never spin),
/// linked-worktree `gitdir` watching, and automatic idle cleanup.
final class FsChatReviewWatcher implements ChatReviewWatcher {
  /// Creates an [FsChatReviewWatcher].
  new({
    this._debounceDuration = const Duration(milliseconds: 250),
    this._idleTimeout = const Duration(minutes: 10),
    p.Context? pathContext,
  }) : _path = pathContext ?? p.context;

  static final Logger _log = Logger('chats.review_watcher');

  final Duration _debounceDuration;
  final Duration _idleTimeout;
  final p.Context _path;

  final StreamController<ChatEventPayload> _events =
      StreamController<ChatEventPayload>.broadcast();
  final Map<String, _WatchedChat> _watched = <String, _WatchedChat>{};
  bool _closed = false;

  @override
  Stream<ChatEventPayload> get events => _events.stream;

  @override
  void watchChat(String chatId, String targetPath) {
    if (_closed) return;
    final normalized = _path.normalize(targetPath);
    final existing = _watched[chatId];
    if (existing != null && _path.equals(existing.targetPath, normalized)) {
      _resetIdleTimer(existing);
      return;
    }
    if (existing != null) {
      unawaited(existing.close());
      _watched.remove(chatId);
    }
    if (!Directory(normalized).existsSync()) return;

    final watched = _WatchedChat(chatId: chatId, targetPath: normalized);
    _watched[chatId] = watched;
    _startWorktreeWatch(watched);
    _startLinkedGitDirWatch(watched);
    _resetIdleTimer(watched);
  }

  @override
  void stopChat(String chatId) {
    final removed = _watched.remove(chatId);
    if (removed != null) {
      unawaited(removed.close());
    }
  }

  @override
  Future<void> close() async {
    _closed = true;
    final entries = _watched.values.toList(growable: false);
    _watched.clear();
    for (final entry in entries) {
      await entry.close();
    }
    await _events.close();
  }

  void _startWorktreeWatch(_WatchedChat watched) {
    try {
      watched.worktreeSub = Directory(watched.targetPath)
          .watch(recursive: true)
          .listen(
            (event) {
              if (_closed || _watched[watched.chatId] != watched) return;
              if (_shouldIgnoreWorktreeEvent(watched.targetPath, event)) {
                return;
              }
              _scheduleEmit(watched);
            },
            onError: (Object error, StackTrace stackTrace) => _log.warning(
              LogEvent(
                'chats.review_watcher_error',
                fields: {'chatId': watched.chatId, 'scope': 'worktree'},
              ),
              error,
              stackTrace,
            ),
          );
    } on FileSystemException catch (error, stackTrace) {
      _log.warning(
        LogEvent(
          'chats.review_watcher_start_failed',
          fields: {'chatId': watched.chatId, 'scope': 'worktree'},
        ),
        error,
        stackTrace,
      );
    }
  }

  void _startLinkedGitDirWatch(_WatchedChat watched) {
    final dotGit = _path.join(watched.targetPath, '.git');
    final type = FileSystemEntity.typeSync(dotGit, followLinks: false);
    if (type != FileSystemEntityType.file) return;
    final String? gitDir;
    try {
      final raw = File(dotGit).readAsStringSync().trim();
      if (!raw.startsWith('gitdir:')) return;
      final target = raw.substring('gitdir:'.length).trim();
      if (target.isEmpty) return;
      gitDir = _path.normalize(
        _path.isAbsolute(target)
            ? target
            : _path.join(watched.targetPath, target),
      );
    } on FileSystemException {
      return;
    }
    if (!Directory(gitDir).existsSync()) return;

    try {
      watched.gitDirSub = Directory(gitDir).watch().listen(
        (event) {
          if (_closed || _watched[watched.chatId] != watched) return;
          if (!_shouldTriggerGitDirEvent(event)) return;
          _scheduleEmit(watched);
        },
        onError: (Object error, StackTrace stackTrace) => _log.warning(
          LogEvent(
            'chats.review_watcher_error',
            fields: {'chatId': watched.chatId, 'scope': 'gitDir'},
          ),
          error,
          stackTrace,
        ),
      );
    } on FileSystemException catch (error, stackTrace) {
      _log.warning(
        LogEvent(
          'chats.review_watcher_start_failed',
          fields: {'chatId': watched.chatId, 'scope': 'gitDir'},
        ),
        error,
        stackTrace,
      );
    }
  }

  bool _shouldIgnoreWorktreeEvent(String targetPath, FileSystemEvent event) {
    if (!_pathRelevant(targetPath, event.path, event)) {
      if (event case FileSystemMoveEvent(:final destination?)) {
        return !_pathRelevant(targetPath, destination, event);
      }
      return true;
    }
    return false;
  }

  bool _pathRelevant(
    String targetPath,
    String eventPath,
    FileSystemEvent event,
  ) {
    final relative = _path.relative(eventPath, from: targetPath);
    if (relative == '.' || relative.isEmpty) return false;
    final parts = _path.split(relative);
    if (parts.isEmpty) return false;
    if (parts.first != '.git') return true;
    if (parts.length == 1) {
      // Ignore directory-metadata MODIFY events on `.git` caused by writes to
      // `.git/index.lock` or `.git/objects/`; only react when `.git` itself
      // is created or removed (e.g. `git init`).
      return event is FileSystemCreateEvent || event is FileSystemDeleteEvent;
    }
    return _isInterestingGitRelativePath(parts.sublist(1));
  }

  bool _shouldTriggerGitDirEvent(FileSystemEvent event) {
    final base = _path.basename(event.path);
    if (_isInterestingGitRelativePath(<String>[base])) return true;
    if (event case FileSystemMoveEvent(:final destination?)) {
      return _isInterestingGitRelativePath(<String>[
        _path.basename(destination),
      ]);
    }
    return false;
  }

  bool _isInterestingGitRelativePath(List<String> gitParts) {
    if (gitParts.isEmpty) return false;
    final head = gitParts.first;
    return head == 'HEAD' ||
        head == 'index' ||
        head == 'packed-refs' ||
        head == 'refs';
  }

  void _scheduleEmit(_WatchedChat watched) {
    watched.debounceTimer?.cancel();
    watched.debounceTimer = Timer(_debounceDuration, () {
      if (_closed || _watched[watched.chatId] != watched) return;
      _resetIdleTimer(watched);
      if (!_events.isClosed) {
        _events.add(ChatEventPayload.reviewChanged(chatId: watched.chatId));
      }
    });
  }

  void _resetIdleTimer(_WatchedChat watched) {
    watched.idleTimer?.cancel();
    watched.idleTimer = Timer(_idleTimeout, () {
      if (_closed) return;
      stopChat(watched.chatId);
    });
  }
}

final class _WatchedChat {
  new({required this.chatId, required this.targetPath});

  final String chatId;
  final String targetPath;
  StreamSubscription<FileSystemEvent>? worktreeSub;
  StreamSubscription<FileSystemEvent>? gitDirSub;
  Timer? debounceTimer;
  Timer? idleTimer;

  Future<void> close() async {
    debounceTimer?.cancel();
    debounceTimer = null;
    idleTimer?.cancel();
    idleTimer = null;
    await worktreeSub?.cancel();
    worktreeSub = null;
    await gitDirSub?.cancel();
    gitDirSub = null;
  }
}
