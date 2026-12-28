import 'dart:collection';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_mention_search.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_backend/src/util/canonical_folder.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;

/// Filesystem + git implementation of [ChatMentionSearch].
///
/// Inside a git work tree, uses read-only `git ls-files -z --cached --others
/// --exclude-standard -- .` so `.gitignore` rules are respected natively and
/// large repositories stay fast. Outside git, walks the directory iteratively
/// without following symbolic links outside the folder.
///
/// Every returned candidate is verified via symlink resolution to remain
/// strictly inside the canonical target folder.
final class FsChatMentionSearch implements ChatMentionSearch {
  /// Creates an [FsChatMentionSearch].
  new({
    required this._processRunner,
    p.Context? pathContext,
    this._cacheTtl = defaultCacheTtl,
    this._maxWalkEntries = defaultMaxWalkEntries,
    DateTime Function()? now,
  }) : _path = pathContext ?? p.context,
       _now = now ?? DateTime.now;

  /// How long a folder's indexed entry list stays cached between keystrokes.
  static const Duration defaultCacheTtl = Duration(seconds: 5);

  /// Maximum entries walked in non-git folders before stopping.
  static const int defaultMaxWalkEntries = 20000;

  static const int _maxCachedFolders = 16;
  static const Duration _gitTimeout = Duration(seconds: 10);

  static const Map<String, String> _readOnlyGitEnv = <String, String>{
    'GIT_TERMINAL_PROMPT': '0',
    'GIT_OPTIONAL_LOCKS': '0',
  };

  final ProcessRunner _processRunner;
  final p.Context _path;
  final Duration _cacheTtl;
  final int _maxWalkEntries;
  final DateTime Function() _now;

  final LinkedHashMap<String, _FolderIndex> _cache =
      LinkedHashMap<String, _FolderIndex>();

  @override
  Future<Result<ChatMentionsResponse>> searchFolder(
    String folderPath, {
    String query = '',
    int limit = ChatMentionSearch.defaultLimit,
  }) async {
    if (!Directory(folderPath).existsSync()) {
      return FailureResult(
        ChatFolderMissingFailure(
          "This chat's folder no longer exists.",
          path: folderPath,
        ),
      );
    }

    final cappedLimit = limit.clamp(1, ChatMentionSearch.maxLimit);
    final canonicalRoot = canonicalFolder(folderPath, _path);
    final index = await _loadIndex(folderPath, canonicalRoot);

    final normalizedQuery = _normalizeQuery(query);
    final scored = <({int score, _IndexedEntry entry})>[];
    for (final entry in index.entries) {
      final score = scoreMentionMatch(
        haystack: entry.path,
        label: entry.label,
        query: normalizedQuery,
      );
      if (score != null) {
        scored.add((score: score, entry: entry));
      }
    }

    scored.sort((a, b) {
      final byScore = a.score.compareTo(b.score);
      if (byScore != 0) return byScore;
      if (normalizedQuery.isEmpty) {
        final byDepth = a.entry.depth.compareTo(b.entry.depth);
        if (byDepth != 0) return byDepth;
      } else {
        final byLen = a.entry.path.length.compareTo(b.entry.path.length);
        if (byLen != 0) return byLen;
      }
      return a.entry.path.toLowerCase().compareTo(b.entry.path.toLowerCase());
    });

    final items = <ChatMentionCandidate>[];
    var moreAvailable = false;
    for (final match in scored) {
      if (items.length >= cappedLimit) {
        moreAvailable = true;
        break;
      }
      if (!_isContainedOnDisk(canonicalRoot, match.entry)) continue;
      items.add(
        ChatMentionCandidate(
          path: match.entry.path,
          label: match.entry.label,
          kind: match.entry.kind,
        ),
      );
    }

    return Success(
      ChatMentionsResponse(
        items: items,
        truncated: index.truncated || moreAvailable,
      ),
    );
  }

  Future<_FolderIndex> _loadIndex(
    String folderPath,
    String canonicalRoot,
  ) async {
    final now = _now();
    final cached = _cache[canonicalRoot];
    if (cached != null && now.difference(cached.fetchedAt) <= _cacheTtl) {
      // Refresh LRU order.
      _cache
        ..remove(canonicalRoot)
        ..[canonicalRoot] = cached;
      return cached;
    }

    final gitIndex = await _indexViaGit(folderPath);
    // Inside a repository, a failed git listing must not fall back to a walk
    // that would expose git-ignored paths.
    final index =
        gitIndex ??
        (_isInsideGitWorkTree(canonicalRoot)
            ? _FolderIndex(entries: const [], fetchedAt: now, truncated: false)
            : _indexViaFilesystem(canonicalRoot));
    _cache.remove(canonicalRoot);
    _cache[canonicalRoot] = index;
    while (_cache.length > _maxCachedFolders) {
      _cache.remove(_cache.keys.first);
    }
    return index;
  }

  Future<_FolderIndex?> _indexViaGit(String folderPath) async {
    final result = await _processRunner.run(
      'git',
      <String>[
        '--no-optional-locks',
        '-c',
        'core.fsmonitor=false',
        '-c',
        'core.quotePath=false',
        '-c',
        'core.longpaths=true',
        '-c',
        'core.hooksPath=',
        '-c',
        'gc.auto=0',
        '-C',
        folderPath,
        'ls-files',
        '-z',
        '--cached',
        '--others',
        '--exclude-standard',
        '--',
        '.',
      ],
      timeout: _gitTimeout,
      environment: _readOnlyGitEnv,
    );
    if (result.launchError != null || result.timedOut || result.exitCode != 0) {
      return null;
    }

    final seenFiles = <String>{};
    final seenFolders = <String>{};
    final entries = <_IndexedEntry>[];

    final rawPaths = result.stdout.split('\x00');
    for (final raw in rawPaths) {
      if (raw.isEmpty) continue;
      final normalized = _sanitizeRelativePosix(raw);
      if (normalized == null) continue;
      if (seenFiles.add(normalized)) {
        final segments = normalized.split('/');
        entries.add(
          _IndexedEntry(
            path: normalized,
            relativeSegments: segments,
            label: segments.last,
            kind: ChatMentionKind.file,
            depth: segments.length - 1,
          ),
        );
        // Derive every non-root ancestor folder from the relative file path.
        for (var i = 1; i < segments.length; i++) {
          final folderSegments = segments.sublist(0, i);
          final folderPathPosix = '${folderSegments.join('/')}/';
          if (seenFolders.add(folderPathPosix)) {
            entries.add(
              _IndexedEntry(
                path: folderPathPosix,
                relativeSegments: folderSegments,
                label: '${folderSegments.last}/',
                kind: ChatMentionKind.folder,
                depth: i - 1,
              ),
            );
          }
        }
      }
    }

    return _FolderIndex(entries: entries, fetchedAt: _now(), truncated: false);
  }

  /// Whether [folder] or one of its ancestors holds a `.git` entry.
  bool _isInsideGitWorkTree(String folder) {
    var dir = folder;
    while (true) {
      if (FileSystemEntity.typeSync(_path.join(dir, '.git')) !=
          FileSystemEntityType.notFound) {
        return true;
      }
      final parent = _path.dirname(dir);
      if (parent == dir) return false;
      dir = parent;
    }
  }

  _FolderIndex _indexViaFilesystem(String canonicalRoot) {
    final entries = <_IndexedEntry>[];
    final visitedDirs = <String>{canonicalRoot};
    final queue = Queue<({String dirPath, List<String> segments})>()
      ..add((dirPath: canonicalRoot, segments: const <String>[]));
    var truncated = false;

    while (queue.isNotEmpty) {
      final current = queue.removeFirst();
      List<FileSystemEntity> children;
      try {
        children = Directory(current.dirPath).listSync(followLinks: false);
      } on FileSystemException {
        continue;
      }

      for (final entity in children) {
        if (entries.length >= _maxWalkEntries) {
          truncated = true;
          break;
        }
        final name = _path.basename(entity.path);
        if (name.isEmpty || name == '.git' || name == '.' || name == '..') {
          continue;
        }

        final nextSegments = <String>[...current.segments, name];
        final entityType = FileSystemEntity.typeSync(
          entity.path,
          followLinks: false,
        );

        if (entityType == FileSystemEntityType.link) {
          final resolved = _resolveSafeTarget(canonicalRoot, entity.path);
          if (resolved == null) continue;
          if (resolved.kind == ChatMentionKind.folder) {
            if (!visitedDirs.add(resolved.canonicalTarget)) continue;
            final folderPosix = '${nextSegments.join('/')}/';
            entries.add(
              _IndexedEntry(
                path: folderPosix,
                relativeSegments: nextSegments,
                label: '$name/',
                kind: ChatMentionKind.folder,
                depth: nextSegments.length - 1,
              ),
            );
            queue.add((dirPath: entity.path, segments: nextSegments));
          } else {
            entries.add(
              _IndexedEntry(
                path: nextSegments.join('/'),
                relativeSegments: nextSegments,
                label: name,
                kind: ChatMentionKind.file,
                depth: nextSegments.length - 1,
              ),
            );
          }
          continue;
        }

        if (entityType == FileSystemEntityType.directory) {
          final canonicalDir = canonicalFolder(entity.path, _path);
          if (!_path.isWithin(canonicalRoot, canonicalDir)) continue;
          if (!visitedDirs.add(canonicalDir)) continue;
          final folderPosix = '${nextSegments.join('/')}/';
          entries.add(
            _IndexedEntry(
              path: folderPosix,
              relativeSegments: nextSegments,
              label: '$name/',
              kind: ChatMentionKind.folder,
              depth: nextSegments.length - 1,
            ),
          );
          queue.add((dirPath: entity.path, segments: nextSegments));
        } else if (entityType == FileSystemEntityType.file) {
          entries.add(
            _IndexedEntry(
              path: nextSegments.join('/'),
              relativeSegments: nextSegments,
              label: name,
              kind: ChatMentionKind.file,
              depth: nextSegments.length - 1,
            ),
          );
        }
      }
      if (truncated) break;
    }

    return _FolderIndex(
      entries: entries,
      fetchedAt: _now(),
      truncated: truncated,
    );
  }

  /// Verifies that [entry] exists on disk and its symlink-resolved real path
  /// remains strictly inside [canonicalRoot].
  bool _isContainedOnDisk(String canonicalRoot, _IndexedEntry entry) {
    final fullPath = _path.joinAll(<String>[
      canonicalRoot,
      ...entry.relativeSegments,
    ]);
    final syntactic = _path.canonicalize(fullPath);
    if (!_path.isWithin(canonicalRoot, syntactic)) return false;

    final resolved = _resolveSafeTarget(canonicalRoot, fullPath);
    if (resolved == null) return false;
    return resolved.kind == entry.kind;
  }

  ({String canonicalTarget, ChatMentionKind kind})? _resolveSafeTarget(
    String canonicalRoot,
    String fullPath,
  ) {
    final String resolved;
    try {
      resolved = File(fullPath).resolveSymbolicLinksSync();
    } on FileSystemException {
      return null;
    }
    final canonicalTarget = _path.canonicalize(resolved);
    if (!_path.isWithin(canonicalRoot, canonicalTarget)) {
      return null;
    }
    final resolvedType = FileSystemEntity.typeSync(
      resolved,
      followLinks: false,
    );
    return switch (resolvedType) {
      FileSystemEntityType.file => (
        canonicalTarget: canonicalTarget,
        kind: ChatMentionKind.file,
      ),
      FileSystemEntityType.directory => (
        canonicalTarget: canonicalTarget,
        kind: ChatMentionKind.folder,
      ),
      _ => null,
    };
  }

  static String _normalizeQuery(String raw) {
    var q = raw.trim().replaceAll(r'\', '/');
    while (q.startsWith('./')) {
      q = q.substring(2);
    }
    while (q.startsWith('/')) {
      q = q.substring(1);
    }
    return q.toLowerCase();
  }

  static String? _sanitizeRelativePosix(String raw) {
    var s = raw.replaceAll(r'\', '/');
    while (s.startsWith('./')) {
      s = s.substring(2);
    }
    if (s.isEmpty ||
        s.startsWith('/') ||
        s.contains('\x00') ||
        RegExp('^[A-Za-z]:').hasMatch(s)) {
      return null;
    }
    if (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    if (s.isEmpty) return null;
    final segments = s.split('/');
    for (final segment in segments) {
      if (segment.isEmpty ||
          segment == '.' ||
          segment == '..' ||
          segment == '.git') {
        return null;
      }
    }
    return segments.join('/');
  }
}

final class _IndexedEntry {
  const new({
    required this.path,
    required this.relativeSegments,
    required this.label,
    required this.kind,
    required this.depth,
  });

  final String path;
  final List<String> relativeSegments;
  final String label;
  final ChatMentionKind kind;
  final int depth;
}

final class _FolderIndex {
  const new({
    required this.entries,
    required this.fetchedAt,
    required this.truncated,
  });

  final List<_IndexedEntry> entries;
  final DateTime fetchedAt;
  final bool truncated;
}
