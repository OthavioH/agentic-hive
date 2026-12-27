import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_events.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

/// Parses the branch name from the contents of a git `HEAD` file.
///
/// Returns `null` for a detached `HEAD` or a symbolic ref outside
/// `refs/heads/`.
String? parseGitHeadBranch(String content) {
  final line = content.trim();
  if (!line.startsWith('ref: ')) return null;
  final ref = line.substring('ref: '.length).trim();
  const prefix = 'refs/heads/';
  return ref.startsWith(prefix) ? ref.substring(prefix.length) : null;
}

/// Watches git `HEAD` files of registered git workspaces and publishes
/// `worktrees.changed` (`updated`) events whenever a checkout's branch changes
/// externally (for example after `git checkout` or `git switch`).
///
/// Watches `<gitDir>` non-recursively so `.git/objects/` is never watched,
/// and watches `<commonGitDir>/worktrees` recursively when it exists. A
/// periodic rescan catches new worktree directories or missed filesystem
/// events. Initial branch values are recorded silently so worktree creation
/// and removal never produce duplicate events.
final class WorkspaceBranchWatcher {
  /// Creates a watcher; nothing is watched until [start] or [sync] is called.
  new({
    required this._workspaces,
    required this._events,
    this._debounceDuration = const Duration(milliseconds: 50),
    this._rescanInterval = const Duration(seconds: 2),
    p.Context? pathContext,
  }) : _path = pathContext ?? p.context;

  static final _log = Logger('workspaces.branch_watcher');

  final WorkspaceRepository _workspaces;
  final WorkspaceEvents _events;
  final Duration _debounceDuration;
  final Duration _rescanInterval;
  final p.Context _path;

  final _watched = <String, _WatchedRepo>{};
  Timer? _rescanTimer;
  Future<void>? _syncing;
  bool _closed = false;

  /// Begins watching and rescans periodically.
  Future<void> start() async {
    if (_closed || _rescanTimer != null) return;
    _rescanTimer = Timer.periodic(_rescanInterval, (_) => unawaited(sync()));
    await sync();
  }

  /// Reconciles watched repositories with the workspace registry and checks
  /// every watched checkout for branch changes.
  Future<void> sync() {
    if (_closed) return Future<void>.value();
    return _syncing ??= _sync().whenComplete(() => _syncing = null);
  }

  Future<void> _sync() async {
    final listed = await _workspaces.list();
    if (listed case FailureResult<List<Workspace>>(:final failure)) {
      _log.warning(
        LogEvent(
          'workspaces.branch_watcher_list_failed',
          fields: {'failure': failure.message},
        ),
      );
      return;
    }
    final current = {
      for (final w in listed.valueOrNull!)
        if (w.isGit) w.id: w,
    };

    for (final id in _watched.keys.toList()) {
      final ws = current[id];
      if (ws == null || ws.rootPath != _watched[id]!.rootPath) {
        await _watched.remove(id)?.close();
      }
    }

    for (final workspace in current.values) {
      if (_closed) return;
      final existing = _watched[workspace.id];
      if (existing != null) {
        _ensureWorktreesWatch(existing);
        _checkHeads(existing, emitChanges: true);
        continue;
      }
      final dirs = _resolveGitDirs(workspace.rootPath);
      if (dirs == null) continue;
      final repo = _WatchedRepo(
        workspaceId: workspace.id,
        rootPath: workspace.rootPath,
        gitDir: dirs.gitDir,
        commonGitDir: dirs.commonGitDir,
      );
      _watched[workspace.id] = repo;
      _checkHeads(repo, emitChanges: false);
      _startGitDirWatch(repo);
      _ensureWorktreesWatch(repo);
    }
  }

  ({String gitDir, String commonGitDir})? _resolveGitDirs(String rootPath) {
    final dotGit = _path.join(rootPath, '.git');
    final type = FileSystemEntity.typeSync(dotGit, followLinks: false);
    final String gitDir;
    if (type == FileSystemEntityType.directory) {
      gitDir = _path.normalize(dotGit);
    } else if (type == FileSystemEntityType.file) {
      final raw = _readTrimmed(dotGit);
      if (raw == null || !raw.startsWith('gitdir:')) return null;
      final target = raw.substring('gitdir:'.length).trim();
      if (target.isEmpty) return null;
      gitDir = _path.normalize(
        _path.isAbsolute(target) ? target : _path.join(rootPath, target),
      );
    } else {
      return null;
    }

    final commonFile = _path.join(gitDir, 'commondir');
    var commonGitDir = gitDir;
    if (File(commonFile).existsSync()) {
      final rel = _readTrimmed(commonFile);
      if (rel != null && rel.isNotEmpty) {
        commonGitDir = _path.normalize(
          _path.isAbsolute(rel) ? rel : _path.join(gitDir, rel),
        );
      }
    }
    return (gitDir: gitDir, commonGitDir: commonGitDir);
  }

  void _startGitDirWatch(_WatchedRepo repo) {
    try {
      repo.gitDirSub = Directory(repo.gitDir).watch().listen(
        (event) {
          if (_closed) return;
          final name = _path.basename(event.path);
          if (name == 'HEAD') {
            _scheduleCheck(repo);
          } else if (name == 'worktrees') {
            _scheduleSync(repo);
          }
        },
        onError: (Object error, StackTrace stackTrace) => _log.warning(
          LogEvent(
            'workspaces.branch_watcher_error',
            fields: {'workspaceId': repo.workspaceId, 'scope': 'gitDir'},
          ),
          error,
          stackTrace,
        ),
      );
    } on FileSystemException catch (error, stackTrace) {
      _log.warning(
        LogEvent(
          'workspaces.branch_watcher_start_failed',
          fields: {'workspaceId': repo.workspaceId, 'scope': 'gitDir'},
        ),
        error,
        stackTrace,
      );
    }
  }

  void _ensureWorktreesWatch(_WatchedRepo repo) {
    if (_closed || repo.worktreesSub != null) return;
    final worktreesDir = _path.join(repo.commonGitDir, 'worktrees');
    if (!Directory(worktreesDir).existsSync()) return;
    try {
      repo.worktreesSub = Directory(worktreesDir).watch(recursive: true).listen(
        (event) {
          if (_closed) return;
          if (_path.basename(event.path) == 'HEAD') {
            _scheduleCheck(repo);
          }
        },
        onError: (Object error, StackTrace stackTrace) => _log.warning(
          LogEvent(
            'workspaces.branch_watcher_error',
            fields: {'workspaceId': repo.workspaceId, 'scope': 'worktrees'},
          ),
          error,
          stackTrace,
        ),
      );
    } on FileSystemException catch (error, stackTrace) {
      _log.warning(
        LogEvent(
          'workspaces.branch_watcher_start_failed',
          fields: {'workspaceId': repo.workspaceId, 'scope': 'worktrees'},
        ),
        error,
        stackTrace,
      );
    }
  }

  void _scheduleCheck(_WatchedRepo repo) {
    repo.debounceTimer?.cancel();
    repo.debounceTimer = Timer(_debounceDuration, () {
      if (_closed || _watched[repo.workspaceId] != repo) return;
      _checkHeads(repo, emitChanges: true);
    });
  }

  void _scheduleSync(_WatchedRepo repo) {
    repo.syncTimer?.cancel();
    repo.syncTimer = Timer(_debounceDuration, () {
      if (_closed || _watched[repo.workspaceId] != repo) return;
      _ensureWorktreesWatch(repo);
      _checkHeads(repo, emitChanges: false);
    });
  }

  void _checkHeads(_WatchedRepo repo, {required bool emitChanges}) {
    final seen = <String>{};

    final primaryHead = _path.normalize(_path.join(repo.gitDir, 'HEAD'));
    seen.add(primaryHead);
    _checkOneHead(
      repo,
      headPath: primaryHead,
      worktreeId: primaryWorktreeId,
      emitChanges: emitChanges,
    );

    final worktreesDir = Directory(_path.join(repo.commonGitDir, 'worktrees'));
    if (worktreesDir.existsSync()) {
      List<FileSystemEntity> entries;
      try {
        entries = worktreesDir.listSync(followLinks: false);
      } on FileSystemException {
        return;
      }
      for (final entry in entries) {
        if (entry is! Directory) continue;
        final headPath = _path.normalize(_path.join(entry.path, 'HEAD'));
        seen.add(headPath);
        _checkOneHead(
          repo,
          headPath: headPath,
          worktreeId: _resolveWorktreeId(entry.path),
          emitChanges: emitChanges,
        );
      }
    }

    repo.knownBranches.removeWhere((key, _) => !seen.contains(key));
  }

  void _checkOneHead(
    _WatchedRepo repo, {
    required String headPath,
    required String worktreeId,
    required bool emitChanges,
  }) {
    final read = _readHeadBranch(headPath);
    if (!read.readable) return;
    if (!repo.knownBranches.containsKey(headPath)) {
      repo.knownBranches[headPath] = read.branch;
      return;
    }
    final previous = repo.knownBranches[headPath];
    if (previous == read.branch) return;
    repo.knownBranches[headPath] = read.branch;
    if (emitChanges) {
      _events.worktreeChanged(
        WorktreeChangeKind.updated,
        repo.workspaceId,
        worktreeId,
      );
    }
  }

  String _resolveWorktreeId(String entryDir) {
    final gitdirFile = _path.join(entryDir, 'gitdir');
    final raw = _readTrimmed(gitdirFile);
    if (raw != null && raw.isNotEmpty) {
      final parent = _path.dirname(_path.normalize(raw));
      final base = _path.basename(parent);
      if (base.isNotEmpty) return base;
    }
    return _path.basename(entryDir);
  }

  ({bool readable, String? branch}) _readHeadBranch(String headPath) {
    try {
      final text = File(headPath).readAsStringSync();
      return (readable: true, branch: parseGitHeadBranch(text));
    } on FileSystemException {
      return (readable: false, branch: null);
    }
  }

  String? _readTrimmed(String filePath) {
    try {
      return File(filePath).readAsStringSync().trim();
    } on FileSystemException {
      return null;
    }
  }

  /// Stops every watcher and cancels pending timers.
  Future<void> close() async {
    _closed = true;
    _rescanTimer?.cancel();
    _rescanTimer = null;
    for (final repo in _watched.values) {
      await repo.close();
    }
    _watched.clear();
  }
}

final class _WatchedRepo {
  new({
    required this.workspaceId,
    required this.rootPath,
    required this.gitDir,
    required this.commonGitDir,
  });

  final String workspaceId;
  final String rootPath;
  final String gitDir;
  final String commonGitDir;
  final knownBranches = <String, String?>{};
  StreamSubscription<FileSystemEvent>? gitDirSub;
  StreamSubscription<FileSystemEvent>? worktreesSub;
  Timer? debounceTimer;
  Timer? syncTimer;

  Future<void> close() async {
    debounceTimer?.cancel();
    debounceTimer = null;
    syncTimer?.cancel();
    syncTimer = null;
    await gitDirSub?.cancel();
    gitDirSub = null;
    await worktreesSub?.cancel();
    worktreesSub = null;
  }
}
