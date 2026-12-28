import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_review_reader.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;

/// Read-only git implementation of [ChatReviewReader].
///
/// Guarantees that reading never writes `.git/index`, `.git/index.lock`, or
/// the working tree:
/// - Passes `--no-optional-locks` and `GIT_OPTIONAL_LOCKS=0` on every call
/// - Sets `GIT_TERMINAL_PROMPT=0` so git never hangs prompting for input
/// - Overrides `core.fsmonitor=false`, `core.hooksPath=`, `diff.external=`,
///   `core.pager=cat`, `color.ui=false`, `gc.auto=0`
/// - Passes `--no-ext-diff --no-textconv --no-color --literal-pathspecs` on
///   every diff invocation
/// - Never calls `git add`, `git add -N`, `git update-index`, or any mutating
///   subcommand; untracked files are read directly from disk with symlink
///   containment checks and byte/line caps.
///
/// Every path, in and out, is relative to the chat folder, which may be a
/// subfolder of the repository. Changes outside that folder are never reported:
/// a file moved in from elsewhere in the repository reads as a new file.
final class GitChatReviewReader implements ChatReviewReader {
  /// Creates a [GitChatReviewReader].
  new({
    required this._processRunner,
    p.Context? pathContext,
    this._maxFiles = defaultMaxFiles,
    this._maxDiffBytes = defaultMaxDiffBytes,
    this._maxDiffLines = defaultMaxDiffLines,
    this._maxStatReadBytes = defaultMaxStatReadBytes,
    this._maxFileBytes = defaultMaxFileBytes,
    this._maxFileLines = defaultMaxFileLines,
  }) : _path = pathContext ?? p.context;

  /// Maximum number of changed files returned in a single summary.
  static const int defaultMaxFiles = 1000;

  /// Maximum raw bytes read for a single file's diff preview (1 MiB).
  static const int defaultMaxDiffBytes = 1024 * 1024;

  /// Maximum lines kept in a single file's unified diff preview.
  static const int defaultMaxDiffLines = 5000;

  /// Maximum bytes scanned when counting lines for an untracked file (2 MiB).
  static const int defaultMaxStatReadBytes = 2 * 1024 * 1024;

  /// Maximum raw bytes read when opening a full file (1 MiB).
  static const int defaultMaxFileBytes = 1024 * 1024;

  /// Maximum lines kept when opening a full file.
  static const int defaultMaxFileLines = 5000;

  /// Number of leading bytes inspected for NUL bytes to detect binary files.
  static const int _binarySniffBytes = 8192;

  static const Map<String, String> _readOnlyEnv = <String, String>{
    'GIT_TERMINAL_PROMPT': '0',
    'GIT_OPTIONAL_LOCKS': '0',
  };

  final ProcessRunner _processRunner;
  final p.Context _path;
  final int _maxFiles;
  final int _maxDiffBytes;
  final int _maxDiffLines;
  final int _maxStatReadBytes;
  final int _maxFileBytes;
  final int _maxFileLines;

  List<String> _gitArgs(
    String folderPath,
    List<String> subcommand, {
    bool literalPathspecs = false,
  }) => <String>[
    '--no-optional-locks',
    if (literalPathspecs) '--literal-pathspecs',
    '-c',
    'core.fsmonitor=false',
    '-c',
    'core.quotePath=false',
    '-c',
    'core.longpaths=true',
    '-c',
    'core.pager=cat',
    '-c',
    'core.hooksPath=',
    '-c',
    'color.ui=false',
    '-c',
    'diff.external=',
    '-c',
    'diff.renames=true',
    '-c',
    'diff.noprefix=false',
    '-c',
    'diff.mnemonicPrefix=false',
    '-c',
    'gc.auto=0',
    '-C',
    folderPath,
    ...subcommand,
  ];

  Future<ProcessRunResult> _runGit(
    String folderPath,
    List<String> subcommand, {
    Duration timeout = GitClient.defaultTimeout,
    bool literalPathspecs = false,
  }) => _processRunner.run(
    'git',
    _gitArgs(folderPath, subcommand, literalPathspecs: literalPathspecs),
    timeout: timeout,
    environment: _readOnlyEnv,
  );

  @override
  Future<Result<ChatReviewSummary>> summarize(
    String folderPath, {
    ChatReviewSource source = ChatReviewSource.uncommitted,
  }) async {
    if (source == ChatReviewSource.thisChat) {
      return const FailureResult(
        ValidationFailure("This chat's changes are not read from git."),
      );
    }
    if (!Directory(folderPath).existsSync()) {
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

    final repoInfo = await _inspectRepo(folderPath);
    if (!repoInfo.gitAvailable) {
      return Success(
        ChatReviewSummary(
          gitAvailable: false,
          isGitRepo: false,
          hasCommits: false,
          folderMissing: false,
          source: source,
          message: 'Git is not available on this machine.',
        ),
      );
    }
    if (!repoInfo.isGitRepo) {
      return Success(
        ChatReviewSummary(
          gitAvailable: true,
          isGitRepo: false,
          hasCommits: false,
          folderMissing: false,
          source: source,
        ),
      );
    }
    if (source == ChatReviewSource.branch) {
      return await _summarizeBranch(folderPath, repoInfo);
    }

    final statusResult = await _runGit(folderPath, const <String>[
      'status',
      '--porcelain=v2',
      '-z',
      '--untracked-files=all',
      '--ignore-submodules=all',
      '--',
      '.',
    ], timeout: GitClient.longTimeout);
    if (statusResult.launchError != null ||
        statusResult.timedOut ||
        statusResult.exitCode != 0) {
      final detail = statusResult.stderr.trim();
      return FailureResult(
        UnexpectedFailure(
          detail.isEmpty ? 'Could not read git status.' : detail,
        ),
      );
    }

    final parsedEntries = _parseStatusV2Z(
      statusResult.stdout,
      folderPrefix: repoInfo.folderPrefix,
    );
    final totalFileCount = parsedEntries.length;
    final truncated = totalFileCount > _maxFiles;
    final visibleEntries = truncated
        ? parsedEntries.sublist(0, _maxFiles)
        : parsedEntries;

    final numstats = await _readNumstatMap(
      folderPath,
      against: repoInfo.hasCommits ? 'HEAD' : null,
    );

    final realTarget = _resolveRealDir(folderPath);

    final files = <ChatReviewFile>[];
    var totalAdded = 0;
    var totalRemoved = 0;

    for (final entry in visibleEntries) {
      final file = await _buildFileEntry(
        folderPath: folderPath,
        realTarget: realTarget,
        hasCommits: repoInfo.hasCommits,
        entry: entry,
        numstats: numstats,
      );
      files.add(file);
      totalAdded += file.addedLines;
      totalRemoved += file.removedLines;
    }

    files.sort((a, b) => a.path.compareTo(b.path));

    return Success(
      ChatReviewSummary(
        gitAvailable: true,
        isGitRepo: true,
        hasCommits: repoInfo.hasCommits,
        folderMissing: false,
        source: source,
        branch: repoInfo.branch,
        files: files,
        totalAddedLines: totalAdded,
        totalRemovedLines: totalRemoved,
        truncated: truncated,
        totalFileCount: totalFileCount,
      ),
    );
  }

  @override
  Future<Result<ChatReviewFileDiff>> readFileDiff(
    String folderPath, {
    required String path,
    String? oldPath,
    ChatReviewSource source = ChatReviewSource.uncommitted,
  }) async {
    if (source == ChatReviewSource.thisChat) {
      return const FailureResult(
        ValidationFailure("This chat's changes are not read from git."),
      );
    }
    if (!Directory(folderPath).existsSync()) {
      return FailureResult(
        ChatFolderMissingFailure(
          "This chat's folder no longer exists.",
          path: folderPath,
        ),
      );
    }

    final repoInfo = await _inspectRepo(folderPath);
    if (!repoInfo.gitAvailable) {
      return const FailureResult(
        ValidationFailure('Git is not available on this machine.'),
      );
    }
    if (!repoInfo.isGitRepo) {
      return const FailureResult(
        ValidationFailure('This folder is not a git repository.'),
      );
    }

    final realTarget = _resolveRealDir(folderPath);
    // The point the diff is taken against: the branch base for `branch`,
    // HEAD for `uncommitted` (null on an unborn branch, which uses the index).
    final base = source == ChatReviewSource.branch
        ? await _branchBase(folderPath, repoInfo)
        : null;
    if (source == ChatReviewSource.branch && base == null) {
      return const FailureResult(
        ValidationFailure('The base branch is unknown, so there is no diff.'),
      );
    }
    final against = base?.commit ?? (repoInfo.hasCommits ? 'HEAD' : null);

    final statusEntry = base == null
        ? await _statusForPath(
            folderPath,
            folderPrefix: repoInfo.folderPrefix,
            path: path,
            oldPath: oldPath,
          )
        : await _branchStatusForPath(
            folderPath,
            against: base.commit,
            path: path,
            oldPath: oldPath,
          );
    final status = statusEntry?.status ?? ChatReviewFileStatus.modified;
    // Only git decides the rename source; the requested one just lets git see
    // both sides.
    final effectiveOldPath = statusEntry?.oldPath;

    // Untracked files and unborn-HEAD working-tree files are read directly
    // from disk so git's index is never modified (no `git add -N`).
    final readFromDiskDirectly =
        status == ChatReviewFileStatus.untracked ||
        (!repoInfo.hasCommits && status != ChatReviewFileStatus.deleted);
    if (readFromDiskDirectly) {
      return Success(
        await _readAddedFileDiffFromDisk(
          realTarget: realTarget,
          relativePath: path,
          status: status,
          oldPath: effectiveOldPath,
        ),
      );
    }

    final pathspecs = <String>[
      if (effectiveOldPath != null && effectiveOldPath != path)
        effectiveOldPath,
      path,
    ];
    final numstatMap = await _readNumstatMap(
      folderPath,
      against: against,
      pathspecs: pathspecs,
    );
    final stat = _lookupNumstat(numstatMap, path, effectiveOldPath);

    final isDiskDeleted = status == ChatReviewFileStatus.deleted;
    final diskSize = isDiskDeleted ? null : _safeFileSize(realTarget, path);

    if (stat?.isBinary ?? false) {
      final oldSize = against == null
          ? null
          : await _readBlobSize(folderPath, against, effectiveOldPath ?? path);
      return Success(
        ChatReviewFileDiff(
          path: path,
          oldPath: effectiveOldPath,
          status: status,
          isBinary: true,
          oldSizeBytes: oldSize,
          newSizeBytes: diskSize,
        ),
      );
    }

    // For a 100%-similarity binary rename, numstat may report 0/0 without
    // setting the binary marker; sniff the disk file directly too.
    if (!isDiskDeleted && status == ChatReviewFileStatus.renamed) {
      final sniff = await _sniffDiskFile(realTarget, path);
      if (sniff.isBinary) {
        final oldSize = against == null
            ? null
            : await _readBlobSize(
                folderPath,
                against,
                effectiveOldPath ?? path,
              );
        return Success(
          ChatReviewFileDiff(
            path: path,
            oldPath: effectiveOldPath,
            status: status,
            isBinary: true,
            oldSizeBytes: oldSize,
            newSizeBytes: sniff.sizeBytes,
          ),
        );
      }
    }

    final diffSubcommand = <String>[
      'diff',
      if (against == null) '--cached',
      '--relative',
      '-U3',
      '-M',
      '--no-ext-diff',
      '--no-textconv',
      '--no-color',
      ?against,
      '--',
      ...pathspecs,
    ];
    final bounded = await _runGitStdoutBounded(
      folderPath,
      diffSubcommand,
      maxBytes: _maxDiffBytes,
      literalPathspecs: true,
    );
    if (bounded.launchError != null) {
      return FailureResult(
        ValidationFailure('Git is not available: ${bounded.launchError}.'),
      );
    }
    if (bounded.timedOut) {
      return const FailureResult(UnexpectedFailure('Git diff timed out.'));
    }
    if (bounded.exitCode != 0 && !bounded.truncatedByBytes) {
      final detail = bounded.stderr.trim();
      return FailureResult(
        UnexpectedFailure(
          detail.isEmpty
              ? 'Git diff failed (exit ${bounded.exitCode}).'
              : detail,
        ),
      );
    }

    if (_containsNul(bounded.bytes)) {
      final oldSize = against == null
          ? null
          : await _readBlobSize(folderPath, against, effectiveOldPath ?? path);
      return Success(
        ChatReviewFileDiff(
          path: path,
          oldPath: effectiveOldPath,
          status: status,
          isBinary: true,
          oldSizeBytes: oldSize,
          newSizeBytes: diskSize,
        ),
      );
    }

    final rawText = utf8.decode(bounded.bytes, allowMalformed: true);
    final clipped = _truncateDiffLines(
      rawText,
      truncatedByBytes: bounded.truncatedByBytes,
    );
    final addedLines =
        stat?.added ?? _countUnifiedPrefixLines(clipped.text, '+');
    final removedLines =
        stat?.removed ?? _countUnifiedPrefixLines(clipped.text, '-');

    return Success(
      ChatReviewFileDiff(
        path: path,
        oldPath: effectiveOldPath,
        status: status,
        isBinary: false,
        truncated: clipped.truncated,
        unifiedDiff: clipped.text,
        addedLines: addedLines,
        removedLines: removedLines,
        newSizeBytes: diskSize,
        notice: clipped.notice,
      ),
    );
  }

  Future<_RepoInfo> _inspectRepo(String folderPath) async {
    final inside = await _runGit(folderPath, const <String>[
      'rev-parse',
      '--is-inside-work-tree',
    ]);
    if (inside.launchError != null) {
      return const _RepoInfo(
        gitAvailable: false,
        isGitRepo: false,
        hasCommits: false,
      );
    }
    final isGitRepo =
        !inside.timedOut &&
        inside.exitCode == 0 &&
        inside.stdout.trim() == 'true';
    if (!isGitRepo) {
      return const _RepoInfo(
        gitAvailable: true,
        isGitRepo: false,
        hasCommits: false,
      );
    }

    final results = await Future.wait<ProcessRunResult>(
      <Future<ProcessRunResult>>[
        _runGit(folderPath, const <String>['rev-parse', '--verify', 'HEAD']),
        _runGit(folderPath, const <String>[
          'symbolic-ref',
          '--short',
          '-q',
          'HEAD',
        ]),
        _runGit(folderPath, const <String>['rev-parse', '--show-prefix']),
      ],
    );
    final head = results[0];
    final branch = results[1];
    final prefix = results[2];

    final hasCommits =
        head.launchError == null &&
        !head.timedOut &&
        head.exitCode == 0 &&
        head.stdout.trim().isNotEmpty;
    final branchName =
        branch.launchError == null &&
            !branch.timedOut &&
            branch.exitCode == 0 &&
            branch.stdout.trim().isNotEmpty
        ? branch.stdout.trim()
        : null;
    // Without the prefix, root-relative paths could name files outside the
    // chat folder, so nothing may be read.
    if (prefix.launchError != null || prefix.timedOut || prefix.exitCode != 0) {
      return const _RepoInfo(
        gitAvailable: true,
        isGitRepo: false,
        hasCommits: false,
      );
    }

    return _RepoInfo(
      gitAvailable: true,
      isGitRepo: true,
      hasCommits: hasCommits,
      branch: branchName,
      folderPrefix: prefix.stdout.replaceFirst(RegExp(r'\r?\n$'), ''),
    );
  }

  Future<_StatusEntry?> _statusForPath(
    String folderPath, {
    required String folderPrefix,
    required String path,
    String? oldPath,
  }) async {
    final result = await _runGit(folderPath, <String>[
      'status',
      '--porcelain=v2',
      '-z',
      '--untracked-files=all',
      '--ignore-submodules=all',
      '--',
      if (oldPath != null && oldPath != path) oldPath,
      path,
    ], literalPathspecs: true);
    if (result.launchError != null || result.timedOut || result.exitCode != 0) {
      return null;
    }
    return _parseStatusV2Z(
      result.stdout,
      folderPrefix: folderPrefix,
    ).where((entry) => entry.path == path).firstOrNull;
  }

  /// Line counts per path against [against], or against the index when it is
  /// null.
  Future<Map<String, _NumstatEntry>> _readNumstatMap(
    String folderPath, {
    String? against,
    List<String>? pathspecs,
  }) async {
    final args = <String>[
      'diff',
      if (against == null) '--cached',
      '--relative',
      '--numstat',
      '-z',
      '-M',
      '--no-ext-diff',
      '--no-textconv',
      ?against,
      '--',
      if (pathspecs != null) ...pathspecs else '.',
    ];
    final result = await _runGit(
      folderPath,
      args,
      timeout: GitClient.longTimeout,
      literalPathspecs: pathspecs != null,
    );
    if (result.launchError != null || result.timedOut || result.exitCode != 0) {
      return const <String, _NumstatEntry>{};
    }
    return _parseNumstatZ(result.stdout);
  }

  Future<ChatReviewFile> _buildFileEntry({
    required String folderPath,
    required String realTarget,
    required bool hasCommits,
    required _StatusEntry entry,
    required Map<String, _NumstatEntry> numstats,
  }) async {
    final isUntracked = entry.status == ChatReviewFileStatus.untracked;
    final isDeleted = entry.status == ChatReviewFileStatus.deleted;
    if (isUntracked || (!hasCommits && !isDeleted)) {
      final stat = await _inspectDiskFile(realTarget, entry.path);
      return ChatReviewFile(
        path: entry.path,
        oldPath: entry.oldPath,
        status: entry.status,
        staged: entry.staged,
        unstaged: entry.unstaged,
        isBinary: stat.isBinary,
        addedLines: stat.addedLines,
        newSizeBytes: stat.sizeBytes,
        statsTruncated: stat.truncated,
      );
    }

    final numstat = _lookupNumstat(numstats, entry.path, entry.oldPath);
    var isBinary = numstat?.isBinary ?? false;
    var diskSize = isDeleted ? null : _safeFileSize(realTarget, entry.path);

    if (!isBinary &&
        !isDeleted &&
        entry.status == ChatReviewFileStatus.renamed) {
      final sniff = await _sniffDiskFile(realTarget, entry.path);
      if (sniff.isBinary) {
        isBinary = true;
        diskSize = sniff.sizeBytes;
      }
    }

    int? oldSize;
    if (isBinary && hasCommits && entry.status != ChatReviewFileStatus.added) {
      oldSize = await _readBlobSize(
        folderPath,
        'HEAD',
        entry.oldPath ?? entry.path,
      );
    }

    return ChatReviewFile(
      path: entry.path,
      oldPath: entry.oldPath,
      status: entry.status,
      staged: entry.staged,
      unstaged: entry.unstaged,
      isBinary: isBinary,
      addedLines: isBinary ? 0 : (numstat?.added ?? 0),
      removedLines: isBinary ? 0 : (numstat?.removed ?? 0),
      oldSizeBytes: oldSize,
      newSizeBytes: diskSize,
    );
  }

  Future<int?> _readBlobSize(
    String folderPath,
    String ref,
    String relativePath,
  ) async {
    final result = await _runGit(folderPath, <String>[
      'cat-file',
      '-s',
      '$ref:./$relativePath',
    ]);
    if (result.launchError != null || result.timedOut || result.exitCode != 0) {
      return null;
    }
    return int.tryParse(result.stdout.trim());
  }

  static const List<String> _baseBranchNames = <String>[
    'main',
    'master',
    'development',
  ];

  /// The branch's base: the merge base with the first existing candidate, the
  /// remote default branch first, then the usual base names.
  /// shortcut: a fixed list of names instead of the branch's real parent,
  /// upgrade when a branch needs a configured base.
  Future<({String name, String commit})?> _branchBase(
    String folderPath,
    _RepoInfo repoInfo,
  ) async {
    final remoteHead = await _runGit(folderPath, const <String>[
      'symbolic-ref',
      '--short',
      '-q',
      'refs/remotes/origin/HEAD',
    ]);
    final candidates = <String>[
      if (remoteHead.exitCode == 0 && remoteHead.stdout.trim().isNotEmpty)
        remoteHead.stdout.trim(),
      ..._baseBranchNames,
      for (final name in _baseBranchNames) 'origin/$name',
    ];
    for (final candidate in candidates) {
      final branch = repoInfo.branch;
      if (branch != null &&
          (candidate == branch || candidate == 'origin/$branch')) {
        continue;
      }
      final result = await _runGit(folderPath, <String>[
        'merge-base',
        'HEAD',
        candidate,
      ]);
      final commit = result.stdout.trim();
      if (result.launchError == null &&
          !result.timedOut &&
          result.exitCode == 0 &&
          commit.isNotEmpty) {
        return (name: candidate, commit: commit);
      }
    }
    return null;
  }

  /// Every file changed since the branch base, including commits and
  /// working-tree changes of tracked files. Untracked files are not part of a
  /// branch yet.
  Future<Result<ChatReviewSummary>> _summarizeBranch(
    String folderPath,
    _RepoInfo repoInfo,
  ) async {
    final base = await _branchBase(folderPath, repoInfo);
    if (base == null) {
      return Success(
        ChatReviewSummary(
          gitAvailable: true,
          isGitRepo: true,
          hasCommits: repoInfo.hasCommits,
          folderMissing: false,
          source: ChatReviewSource.branch,
          branch: repoInfo.branch,
        ),
      );
    }

    final nameStatus = await _runGit(folderPath, <String>[
      'diff',
      '--name-status',
      '-z',
      '-M',
      '--relative',
      base.commit,
      '--',
      '.',
    ], timeout: GitClient.longTimeout);
    if (nameStatus.launchError != null ||
        nameStatus.timedOut ||
        nameStatus.exitCode != 0) {
      final detail = nameStatus.stderr.trim();
      return FailureResult(
        UnexpectedFailure(
          detail.isEmpty ? 'Could not read the branch changes.' : detail,
        ),
      );
    }

    final entries = _parseNameStatusZ(nameStatus.stdout);
    final totalFileCount = entries.length;
    final truncated = totalFileCount > _maxFiles;
    final visibleEntries = truncated ? entries.sublist(0, _maxFiles) : entries;
    final numstats = await _readNumstatMap(folderPath, against: base.commit);
    final realTarget = _resolveRealDir(folderPath);
    final files = <ChatReviewFile>[
      for (final entry in visibleEntries)
        _buildBranchFileEntry(realTarget, entry, numstats),
    ]..sort((a, b) => a.path.compareTo(b.path));

    return Success(
      ChatReviewSummary(
        gitAvailable: true,
        isGitRepo: true,
        hasCommits: true,
        folderMissing: false,
        source: ChatReviewSource.branch,
        branch: repoInfo.branch,
        baseBranch: base.name,
        files: files,
        totalAddedLines: files.fold(0, (sum, f) => sum + f.addedLines),
        totalRemovedLines: files.fold(0, (sum, f) => sum + f.removedLines),
        truncated: truncated,
        totalFileCount: totalFileCount,
      ),
    );
  }

  ChatReviewFile _buildBranchFileEntry(
    String realTarget,
    _StatusEntry entry,
    Map<String, _NumstatEntry> numstats,
  ) {
    final stat = _lookupNumstat(numstats, entry.path, entry.oldPath);
    final isBinary = stat?.isBinary ?? false;
    return ChatReviewFile(
      path: entry.path,
      oldPath: entry.oldPath,
      status: entry.status,
      isBinary: isBinary,
      addedLines: isBinary ? 0 : (stat?.added ?? 0),
      removedLines: isBinary ? 0 : (stat?.removed ?? 0),
      newSizeBytes: entry.status == ChatReviewFileStatus.deleted
          ? null
          : _safeFileSize(realTarget, entry.path),
    );
  }

  Future<_StatusEntry?> _branchStatusForPath(
    String folderPath, {
    required String against,
    required String path,
    String? oldPath,
  }) async {
    final result = await _runGit(folderPath, <String>[
      'diff',
      '--name-status',
      '-z',
      '-M',
      '--relative',
      against,
      '--',
      if (oldPath != null && oldPath != path) oldPath,
      path,
    ], literalPathspecs: true);
    if (result.launchError != null || result.timedOut || result.exitCode != 0) {
      return null;
    }
    return _parseNameStatusZ(result.stdout)
        .where((entry) => entry.path == path)
        .firstOrNull;
  }

  Future<ChatReviewFileDiff> _readAddedFileDiffFromDisk({
    required String realTarget,
    required String relativePath,
    required ChatReviewFileStatus status,
    String? oldPath,
  }) async {
    final resolved = _resolveContainedPath(realTarget, relativePath);
    if (resolved.escaped) {
      return ChatReviewFileDiff(
        path: relativePath,
        oldPath: oldPath,
        status: status,
        isBinary: false,
        notice:
            'This file points outside the chat folder and cannot be previewed.',
      );
    }
    final localPath = resolved.path;
    if (localPath == null) {
      return ChatReviewFileDiff(
        path: relativePath,
        oldPath: oldPath,
        status: status,
        isBinary: false,
        notice: 'This file is no longer present on disk.',
      );
    }

    final file = File(localPath);
    final int fileSize;
    try {
      fileSize = await file.length();
    } on FileSystemException {
      return ChatReviewFileDiff(
        path: relativePath,
        oldPath: oldPath,
        status: status,
        isBinary: false,
        notice: 'Could not read this file.',
      );
    }

    if (fileSize == 0) {
      return ChatReviewFileDiff(
        path: relativePath,
        oldPath: oldPath,
        status: status,
        isBinary: false,
        newSizeBytes: 0,
      );
    }

    final bytesToRead = fileSize > _maxDiffBytes ? _maxDiffBytes : fileSize;
    final Uint8List bytes;
    try {
      final raf = await file.open();
      try {
        bytes = await raf.read(bytesToRead);
      } finally {
        await raf.close();
      }
    } on FileSystemException {
      return ChatReviewFileDiff(
        path: relativePath,
        oldPath: oldPath,
        status: status,
        isBinary: false,
        newSizeBytes: fileSize,
        notice: 'Could not read this file.',
      );
    }

    final sniffLen = bytes.length < _binarySniffBytes
        ? bytes.length
        : _binarySniffBytes;
    if (_containsNul(bytes, length: sniffLen)) {
      return ChatReviewFileDiff(
        path: relativePath,
        oldPath: oldPath,
        status: status,
        isBinary: true,
        newSizeBytes: fileSize,
      );
    }

    final truncatedByBytes = fileSize > _maxDiffBytes;
    var slice = bytes;
    if (truncatedByBytes) {
      final lastNl = bytes.lastIndexOf(0x0A);
      if (lastNl > 0) {
        slice = Uint8List.sublistView(bytes, 0, lastNl + 1);
      }
    }

    final text = utf8.decode(slice, allowMalformed: true);
    final lines = _splitLinesForDiff(text);
    final truncatedByLines = lines.length > _maxDiffLines;
    final shownLines = truncatedByLines
        ? lines.sublist(0, _maxDiffLines)
        : lines;
    final truncated = truncatedByBytes || truncatedByLines;

    final buffer = StringBuffer()
      ..writeln('diff --git a/$relativePath b/$relativePath')
      ..writeln('new file mode 100644')
      ..writeln('--- /dev/null')
      ..writeln('+++ b/$relativePath')
      ..writeln('@@ -0,0 +1,${shownLines.length} @@');
    for (final line in shownLines) {
      buffer
        ..write('+')
        ..writeln(line);
    }

    // Count total lines accurately when within the stat read cap.
    var totalAddedLines = lines.length;
    if (truncatedByBytes && fileSize <= _maxStatReadBytes) {
      final full = await _inspectDiskFile(realTarget, relativePath);
      if (!full.truncated && !full.isBinary) {
        totalAddedLines = full.addedLines;
      }
    }

    return ChatReviewFileDiff(
      path: relativePath,
      oldPath: oldPath,
      status: status,
      isBinary: false,
      truncated: truncated,
      unifiedDiff: buffer.toString(),
      addedLines: totalAddedLines,
      newSizeBytes: fileSize,
      notice: truncated
          ? truncatedByBytes
                ? 'Preview truncated at ${_formatBytes(_maxDiffBytes)}.'
                : 'Preview truncated at $_maxDiffLines lines.'
          : null,
    );
  }

  Future<_DiskStat> _inspectDiskFile(
    String realTarget,
    String relativePath,
  ) async {
    final resolved = _resolveContainedPath(realTarget, relativePath);
    if (resolved.escaped || resolved.path == null) {
      return const _DiskStat(isBinary: false, addedLines: 0, truncated: true);
    }
    final file = File(resolved.path!);
    final int fileSize;
    try {
      fileSize = await file.length();
    } on FileSystemException {
      return const _DiskStat(isBinary: false, addedLines: 0, truncated: true);
    }
    if (fileSize == 0) {
      return const _DiskStat(
        isBinary: false,
        addedLines: 0,
        truncated: false,
        sizeBytes: 0,
      );
    }

    try {
      final raf = await file.open();
      try {
        final sniffLen = fileSize < _binarySniffBytes
            ? fileSize
            : _binarySniffBytes;
        final head = await raf.read(sniffLen);
        if (_containsNul(head)) {
          return _DiskStat(
            isBinary: true,
            addedLines: 0,
            truncated: false,
            sizeBytes: fileSize,
          );
        }
        if (fileSize > _maxStatReadBytes) {
          return _DiskStat(
            isBinary: false,
            addedLines: 0,
            truncated: true,
            sizeBytes: fileSize,
          );
        }
        var newlineCount = 0;
        var lastByte = 0;
        for (final b in head) {
          if (b == 0x0A) newlineCount++;
          lastByte = b;
        }
        if (fileSize > sniffLen) {
          var remaining = fileSize - sniffLen;
          while (remaining > 0) {
            final chunkSize = remaining < 65536 ? remaining : 65536;
            final chunk = await raf.read(chunkSize);
            if (chunk.isEmpty) break;
            for (final b in chunk) {
              if (b == 0x0A) newlineCount++;
              lastByte = b;
            }
            remaining -= chunk.length;
          }
        }
        final lines = lastByte == 0x0A ? newlineCount : newlineCount + 1;
        return _DiskStat(
          isBinary: false,
          addedLines: lines,
          truncated: false,
          sizeBytes: fileSize,
        );
      } finally {
        await raf.close();
      }
    } on FileSystemException {
      return _DiskStat(
        isBinary: false,
        addedLines: 0,
        truncated: true,
        sizeBytes: fileSize,
      );
    }
  }

  Future<({bool isBinary, int? sizeBytes})> _sniffDiskFile(
    String realTarget,
    String relativePath,
  ) async {
    final resolved = _resolveContainedPath(realTarget, relativePath);
    if (resolved.escaped || resolved.path == null) {
      return (isBinary: false, sizeBytes: null);
    }
    final file = File(resolved.path!);
    try {
      final size = await file.length();
      if (size == 0) return (isBinary: false, sizeBytes: 0);
      final raf = await file.open();
      try {
        final head = await raf.read(
          size < _binarySniffBytes ? size : _binarySniffBytes,
        );
        return (isBinary: _containsNul(head), sizeBytes: size);
      } finally {
        await raf.close();
      }
    } on FileSystemException {
      return (isBinary: false, sizeBytes: null);
    }
  }

  int? _safeFileSize(String realTarget, String relativePath) {
    final resolved = _resolveContainedPath(realTarget, relativePath);
    if (resolved.escaped || resolved.path == null) return null;
    try {
      return File(resolved.path!).lengthSync();
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<Result<ChatReviewFileContent>> readFileContent(
    String folderPath, {
    required String path,
  }) async {
    if (!Directory(folderPath).existsSync()) {
      return FailureResult(
        ChatFolderMissingFailure(
          "This chat's folder no longer exists.",
          path: folderPath,
        ),
      );
    }

    final normalized = path
        .replaceAll(r'\', '/')
        .split('/')
        .where((s) => s.isNotEmpty && s != '.')
        .toList();
    if (normalized.isEmpty ||
        normalized.any((s) => s == '..') ||
        path.startsWith('/') ||
        path.startsWith(r'\') ||
        RegExp('^[a-zA-Z]:').hasMatch(path)) {
      return const FailureResult(
        ValidationFailure('File path must stay inside the chat folder.'),
      );
    }
    final relativePosix = normalized.join('/');
    final realTarget = _resolveRealDir(folderPath);
    final resolved = _resolveContainedPath(realTarget, relativePosix);
    if (resolved.escaped) {
      return const FailureResult(
        ValidationFailure('Files outside the chat folder cannot be opened.'),
      );
    }
    if (resolved.path == null) {
      final joined = _path.normalize(
        _path.joinAll(<String>[realTarget, ...normalized]),
      );
      if (_isSameOrWithin(realTarget, joined) &&
          FileSystemEntity.typeSync(joined, followLinks: false) ==
              FileSystemEntityType.directory) {
        return FailureResult(
          ValidationFailure('Path "$relativePosix" is a folder, not a file.'),
        );
      }
      return FailureResult(
        NotFoundFailure('File "$relativePosix" was not found.'),
      );
    }

    final file = File(resolved.path!);
    try {
      final fileSize = await file.length();
      if (fileSize == 0) {
        return Success(
          ChatReviewFileContent(
            path: relativePosix,
            isBinary: false,
            sizeBytes: 0,
          ),
        );
      }

      final toRead = fileSize > _maxFileBytes ? _maxFileBytes : fileSize;
      final truncatedByBytes = fileSize > _maxFileBytes;
      final raf = await file.open();
      final Uint8List bytes;
      try {
        bytes = await raf.read(toRead);
      } finally {
        await raf.close();
      }

      if (_containsNul(bytes, length: _binarySniffBytes)) {
        return Success(
          ChatReviewFileContent(
            path: relativePosix,
            isBinary: true,
            sizeBytes: fileSize,
          ),
        );
      }

      var text = const Utf8Decoder(allowMalformed: true).convert(bytes);
      if (truncatedByBytes) {
        final lastNl = text.lastIndexOf('\n');
        if (lastNl > 0) {
          text = text.substring(0, lastNl + 1);
        }
      }
      final lines = _splitLinesForDiff(text);
      if (lines.length > _maxFileLines) {
        final kept = lines.sublist(0, _maxFileLines);
        return Success(
          ChatReviewFileContent(
            path: relativePosix,
            isBinary: false,
            content: kept.join('\n'),
            truncated: true,
            lineCount: kept.length,
            sizeBytes: fileSize,
            notice: truncatedByBytes
                ? 'File preview truncated at ${_formatBytes(_maxFileBytes)}.'
                : 'File preview truncated at $_maxFileLines lines.',
          ),
        );
      }

      return Success(
        ChatReviewFileContent(
          path: relativePosix,
          isBinary: false,
          content: text,
          truncated: truncatedByBytes,
          lineCount: lines.length,
          sizeBytes: fileSize,
          notice: truncatedByBytes
              ? 'File preview truncated at ${_formatBytes(_maxFileBytes)}.'
              : null,
        ),
      );
    } on FileSystemException catch (e) {
      return FailureResult(
        UnexpectedFailure('Could not read file "$relativePosix": ${e.message}'),
      );
    }
  }

  ({String? path, bool escaped}) _resolveContainedPath(
    String realTarget,
    String relativePath,
  ) {
    final joined = _path.normalize(
      _path.joinAll(<String>[realTarget, ...relativePath.split('/')]),
    );
    if (!_isSameOrWithin(realTarget, joined)) {
      return (path: null, escaped: true);
    }
    final entityType = FileSystemEntity.typeSync(joined, followLinks: false);
    if (entityType == FileSystemEntityType.notFound) {
      return (path: null, escaped: false);
    }
    if (entityType == FileSystemEntityType.link) {
      try {
        final resolved = Link(joined).resolveSymbolicLinksSync();
        if (!_isSameOrWithin(realTarget, resolved)) {
          return (path: null, escaped: true);
        }
        if (FileSystemEntity.typeSync(resolved) != FileSystemEntityType.file) {
          return (path: null, escaped: false);
        }
        return (path: resolved, escaped: false);
      } on FileSystemException {
        return (path: null, escaped: true);
      }
    }
    if (entityType != FileSystemEntityType.file) {
      return (path: null, escaped: false);
    }
    // Guard against parent directory symlinks escaping outside the chat folder.
    try {
      final resolved = File(joined).resolveSymbolicLinksSync();
      if (!_isSameOrWithin(realTarget, resolved)) {
        return (path: null, escaped: true);
      }
      return (path: resolved, escaped: false);
    } on FileSystemException {
      return (path: null, escaped: false);
    }
  }

  bool _isSameOrWithin(String root, String candidate) =>
      _path.equals(root, candidate) || _path.isWithin(root, candidate);

  String _resolveRealDir(String dirPath) {
    try {
      return _path.normalize(Directory(dirPath).resolveSymbolicLinksSync());
    } on FileSystemException {
      return _path.normalize(dirPath);
    }
  }

  Future<_BoundedGitResult> _runGitStdoutBounded(
    String folderPath,
    List<String> subcommand, {
    required int maxBytes,
    Duration timeout = GitClient.defaultTimeout,
    bool literalPathspecs = false,
  }) async {
    final Process process;
    try {
      process = await Process.start(
        'git',
        _gitArgs(folderPath, subcommand, literalPathspecs: literalPathspecs),
        environment: _readOnlyEnv,
      );
    } on ProcessException catch (e) {
      return _BoundedGitResult(
        exitCode: -1,
        bytes: Uint8List(0),
        stderr: '',
        launchError: e.message,
      );
    }

    try {
      await process.stdin.close();
    } on Object {
      // Child may exit before stdin closes.
    }

    final stderrBuffer = StringBuffer();
    final stderrDone = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .forEach(stderrBuffer.write);

    final outBuilder = BytesBuilder(copy: false);
    var truncated = false;
    var timedOut = false;
    final completer = Completer<void>();

    late final StreamSubscription<List<int>> sub;
    sub = process.stdout.listen(
      (chunk) {
        if (truncated) return;
        final remaining = maxBytes - outBuilder.length;
        if (chunk.length > remaining) {
          if (remaining > 0) {
            outBuilder.add(chunk.sublist(0, remaining));
          }
          truncated = true;
          process.kill();
          unawaited(sub.cancel());
          if (!completer.isCompleted) completer.complete();
        } else {
          outBuilder.add(chunk);
        }
      },
      onDone: () {
        if (!completer.isCompleted) completer.complete();
      },
      onError: (_) {
        if (!completer.isCompleted) completer.complete();
      },
      cancelOnError: true,
    );

    final timer = Timer(timeout, () {
      timedOut = true;
      process.kill();
      if (!completer.isCompleted) completer.complete();
    });

    await completer.future;
    final exitCode = await process.exitCode.timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        process.kill(ProcessSignal.sigkill);
        return -1;
      },
    );
    timer.cancel();
    await stderrDone.timeout(const Duration(seconds: 2), onTimeout: () {});

    var bytes = outBuilder.takeBytes();
    if (truncated) {
      final lastNl = bytes.lastIndexOf(0x0A);
      if (lastNl > 0) {
        bytes = Uint8List.sublistView(bytes, 0, lastNl + 1);
      }
    }
    return _BoundedGitResult(
      exitCode: exitCode,
      bytes: bytes,
      stderr: stderrBuffer.toString(),
      truncatedByBytes: truncated,
      timedOut: timedOut,
    );
  }

  ({String text, bool truncated, String? notice}) _truncateDiffLines(
    String rawText, {
    required bool truncatedByBytes,
  }) {
    if (rawText.isEmpty) {
      return (
        text: '',
        truncated: truncatedByBytes,
        notice: truncatedByBytes
            ? 'Diff preview truncated at ${_formatBytes(_maxDiffBytes)}.'
            : null,
      );
    }
    final lines = rawText.split('\n');
    if (lines.length <= _maxDiffLines) {
      return (
        text: rawText,
        truncated: truncatedByBytes,
        notice: truncatedByBytes
            ? 'Diff preview truncated at ${_formatBytes(_maxDiffBytes)}.'
            : null,
      );
    }
    return (
      text: lines.sublist(0, _maxDiffLines).join('\n'),
      truncated: true,
      notice: truncatedByBytes
          ? 'Diff preview truncated at ${_formatBytes(_maxDiffBytes)}.'
          : 'Diff preview truncated at $_maxDiffLines lines.',
    );
  }
}

final class _RepoInfo {
  const new({
    required this.gitAvailable,
    required this.isGitRepo,
    required this.hasCommits,
    this.branch,
    this.folderPrefix = '',
  });

  final bool gitAvailable;
  final bool isGitRepo;
  final bool hasCommits;
  final String? branch;

  /// Chat folder relative to the repository root, with a trailing slash; empty
  /// at the root.
  final String folderPrefix;
}

final class _StatusEntry {
  const new({
    required this.path,
    required this.status,
    required this.staged,
    required this.unstaged,
    this.oldPath,
  });

  final String path;
  final String? oldPath;
  final ChatReviewFileStatus status;
  final bool staged;
  final bool unstaged;

  /// This entry with paths relative to [folderPrefix], which contains [path].
  _StatusEntry relativeTo(String folderPrefix) {
    final source = oldPath;
    final sourceInside = source != null && source.startsWith(folderPrefix);
    return _StatusEntry(
      path: path.substring(folderPrefix.length),
      oldPath: sourceInside ? source.substring(folderPrefix.length) : null,
      status: status == ChatReviewFileStatus.renamed && !sourceInside
          ? ChatReviewFileStatus.added
          : status,
      staged: staged,
      unstaged: unstaged,
    );
  }
}

final class _NumstatEntry {
  const new({
    required this.added,
    required this.removed,
    required this.isBinary,
  });

  final int added;
  final int removed;
  final bool isBinary;
}

final class _DiskStat {
  const new({
    required this.isBinary,
    required this.addedLines,
    required this.truncated,
    this.sizeBytes,
  });

  final bool isBinary;
  final int addedLines;
  final bool truncated;
  final int? sizeBytes;
}

final class _BoundedGitResult {
  const new({
    required this.exitCode,
    required this.bytes,
    required this.stderr,
    this.truncatedByBytes = false,
    this.timedOut = false,
    this.launchError,
  });

  final int exitCode;
  final Uint8List bytes;
  final String stderr;
  final bool truncatedByBytes;
  final bool timedOut;
  final String? launchError;
}

/// Parses `git status --porcelain=v2 -z`, whose paths are always relative to
/// the repository root, into entries relative to the chat folder
/// [folderPrefix].
List<_StatusEntry> _parseStatusV2Z(
  String stdout, {
  required String folderPrefix,
}) => <_StatusEntry>[
  for (final entry in _parseRootStatusV2Z(stdout))
    if (entry.path.startsWith(folderPrefix)) entry.relativeTo(folderPrefix),
];

/// Parses `git diff --name-status -z` run with `--relative`, so paths are
/// already relative to the chat folder.
List<_StatusEntry> _parseNameStatusZ(String stdout) {
  final tokens = stdout.split('\x00');
  final entries = <_StatusEntry>[];
  var i = 0;
  while (i < tokens.length) {
    final code = tokens[i++];
    if (code.isEmpty) continue;
    final letter = code[0];
    if (i >= tokens.length) break;
    final first = tokens[i++];
    final twoPaths = letter == 'R' || letter == 'C';
    final second = twoPaths && i < tokens.length ? tokens[i++] : null;
    entries.add(
      _StatusEntry(
        path: second ?? first,
        oldPath: letter == 'R' ? first : null,
        status: switch (letter) {
          'A' || 'C' => ChatReviewFileStatus.added,
          'D' => ChatReviewFileStatus.deleted,
          'R' => ChatReviewFileStatus.renamed,
          _ => ChatReviewFileStatus.modified,
        },
        staged: false,
        unstaged: false,
      ),
    );
  }
  return entries;
}

List<_StatusEntry> _parseRootStatusV2Z(String stdout) {
  if (stdout.isEmpty) return const <_StatusEntry>[];
  final tokens = stdout.split('\x00');
  final entries = <_StatusEntry>[];
  var i = 0;
  while (i < tokens.length) {
    final token = tokens[i++];
    if (token.isEmpty) continue;
    if (token.startsWith('? ')) {
      entries.add(
        _StatusEntry(
          path: token.substring(2),
          status: ChatReviewFileStatus.untracked,
          staged: false,
          unstaged: true,
        ),
      );
      continue;
    }
    if (token.startsWith('1 ')) {
      final path = _afterNthSpace(token, 8);
      final xy = _fieldAt(token, 1);
      if (path == null || xy == null || xy.length < 2) continue;
      final x = xy[0];
      final y = xy[1];
      entries.add(
        _StatusEntry(
          path: path,
          status: _statusFromXY(x, y, renamed: false),
          staged: x != '.',
          unstaged: y != '.',
        ),
      );
      continue;
    }
    if (token.startsWith('2 ')) {
      final path = _afterNthSpace(token, 9);
      final xy = _fieldAt(token, 1);
      final origPath = i < tokens.length ? tokens[i++] : null;
      if (path == null || xy == null || xy.length < 2) continue;
      final x = xy[0];
      final y = xy[1];
      entries.add(
        _StatusEntry(
          path: path,
          oldPath: origPath,
          status: _statusFromXY(x, y, renamed: true),
          staged: x != '.',
          unstaged: y != '.',
        ),
      );
      continue;
    }
    if (token.startsWith('u ')) {
      final path = _afterNthSpace(token, 10);
      if (path == null) continue;
      entries.add(
        _StatusEntry(
          path: path,
          status: ChatReviewFileStatus.modified,
          staged: true,
          unstaged: true,
        ),
      );
    }
  }
  return entries;
}

ChatReviewFileStatus _statusFromXY(
  String x,
  String y, {
  required bool renamed,
}) {
  if (x == 'D' || y == 'D') return ChatReviewFileStatus.deleted;
  if (renamed || x == 'R' || y == 'R') return ChatReviewFileStatus.renamed;
  if (x == 'A' || y == 'A') return ChatReviewFileStatus.added;
  return ChatReviewFileStatus.modified;
}

String? _fieldAt(String line, int index) {
  var start = 0;
  var current = 0;
  for (var i = 0; i <= line.length; i++) {
    if (i == line.length || line.codeUnitAt(i) == 0x20) {
      if (current == index) return line.substring(start, i);
      current++;
      start = i + 1;
    }
  }
  return null;
}

String? _afterNthSpace(String line, int spaceCount) {
  var seen = 0;
  for (var i = 0; i < line.length; i++) {
    if (line.codeUnitAt(i) == 0x20) {
      seen++;
      if (seen == spaceCount) {
        return line.substring(i + 1);
      }
    }
  }
  return null;
}

Map<String, _NumstatEntry> _parseNumstatZ(String stdout) {
  if (stdout.isEmpty) return const <String, _NumstatEntry>{};
  final tokens = stdout.split('\x00');
  final map = <String, _NumstatEntry>{};
  var i = 0;
  while (i < tokens.length) {
    final token = tokens[i++];
    if (token.isEmpty) continue;
    final firstTab = token.indexOf('\t');
    if (firstTab < 0) continue;
    final secondTab = token.indexOf('\t', firstTab + 1);
    if (secondTab < 0) continue;
    final addedRaw = token.substring(0, firstTab);
    final removedRaw = token.substring(firstTab + 1, secondTab);
    final rest = token.substring(secondTab + 1);
    final isBinary = addedRaw == '-' || removedRaw == '-';
    final entry = _NumstatEntry(
      added: isBinary ? 0 : (int.tryParse(addedRaw) ?? 0),
      removed: isBinary ? 0 : (int.tryParse(removedRaw) ?? 0),
      isBinary: isBinary,
    );
    if (rest.isEmpty) {
      // Rename/copy format: "added\tremoved\t\0oldPath\0newPath\0".
      if (i + 1 >= tokens.length) break;
      final oldPath = tokens[i++];
      final newPath = tokens[i++];
      map[newPath] = entry;
      if (oldPath.isNotEmpty) {
        map['$oldPath->$newPath'] = entry;
      }
    } else {
      map[rest] = entry;
    }
  }
  return map;
}

_NumstatEntry? _lookupNumstat(
  Map<String, _NumstatEntry> numstats,
  String path,
  String? oldPath,
) {
  if (oldPath != null && oldPath != path) {
    final renamed = numstats['$oldPath->$path'];
    if (renamed != null) return renamed;
  }
  return numstats[path];
}

bool _containsNul(Uint8List bytes, {int? length}) {
  final end = length == null || length > bytes.length ? bytes.length : length;
  for (var i = 0; i < end; i++) {
    if (bytes[i] == 0) return true;
  }
  return false;
}

List<String> _splitLinesForDiff(String text) {
  if (text.isEmpty) return const <String>[];
  var normalized = text;
  if (normalized.contains('\r')) {
    normalized = normalized.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  }
  if (normalized.endsWith('\n')) {
    normalized = normalized.substring(0, normalized.length - 1);
  }
  return normalized.split('\n');
}

int _countUnifiedPrefixLines(String diff, String prefix) {
  if (diff.isEmpty) return 0;
  var inHunk = false;
  var count = 0;
  for (final line in diff.split('\n')) {
    if (line.startsWith('@@ ')) {
      inHunk = true;
      continue;
    }
    if (!inHunk) continue;
    if (line.startsWith(prefix)) count++;
  }
  return count;
}

String _formatBytes(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${bytes ~/ (1024 * 1024)} MiB';
  }
  if (bytes >= 1024) {
    return '${bytes ~/ 1024} KiB';
  }
  return '$bytes B';
}
