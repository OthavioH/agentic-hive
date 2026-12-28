import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_review_discarder.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// Git implementation of [ChatReviewDiscarder].
///
/// Before touching anything it copies each file's working-tree content under
/// `<undoRootDir>/<undoId>/` and records the index entry, so [undoDiscard] can
/// restore the exact previous bytes and staging (ADR 0051).
final class GitChatReviewDiscarder implements ChatReviewDiscarder {
  /// Creates a [GitChatReviewDiscarder].
  new({required this._processRunner, p.Context? pathContext})
    : _path = pathContext ?? p.context;

  final ProcessRunner _processRunner;
  final p.Context _path;
  final Random _random = Random.secure();

  static final RegExp _undoIdPattern = RegExp(r'^[0-9a-f]{32}$');

  Future<ProcessRunResult> _git(String folderPath, List<String> args) =>
      _processRunner.run(
        'git',
        <String>[
          '--literal-pathspecs',
          '-c',
          'core.fsmonitor=false',
          '-c',
          'core.quotePath=false',
          '-c',
          'core.hooksPath=',
          '-c',
          'core.longpaths=true',
          '-C',
          folderPath,
          ...args,
        ],
        timeout: GitClient.defaultTimeout,
        environment: const <String, String>{'GIT_TERMINAL_PROMPT': '0'},
      );

  @override
  Future<Result<ChatReviewDiscardResult>> discardFile(
    String folderPath, {
    required String undoRootDir,
    required String path,
    String? oldPath,
  }) async {
    try {
      final prefixResult = await _git(folderPath, const <String>[
        'rev-parse',
        '--show-prefix',
      ]);
      if (prefixResult.launchError != null ||
          prefixResult.timedOut ||
          prefixResult.exitCode != 0) {
        return const FailureResult(
          ValidationFailure("This chat's folder is not a git repository."),
        );
      }
      final prefix = prefixResult.stdout.replaceFirst(RegExp(r'\r?\n$'), '');

      final names = <String>[
        path,
        if (oldPath != null && oldPath != path) oldPath,
      ];
      final entries = <_Entry>[];
      for (final name in names) {
        final containment = _checkContained(folderPath, name);
        if (containment != null) return FailureResult(containment);
        if (Directory(_path.join(folderPath, name)).existsSync() ||
            !await _isSingleFile(folderPath, prefix, name)) {
          return FailureResult(
            ValidationFailure(
              '"$name" is not a single file. Discard one file at a time.',
            ),
          );
        }
        final unmerged = await _git(folderPath, <String>[
          'ls-files',
          '-u',
          '--',
          name,
        ]);
        if (unmerged.stdout.isNotEmpty) {
          return FailureResult(
            ConflictFailure(
              '"$name" has merge conflicts. Resolve them before discarding.',
            ),
          );
        }
        final entry = await _inspect(folderPath, prefix, name);
        if (entry != null) entries.add(entry);
      }
      if (entries.isEmpty) {
        return FailureResult(
          ConflictFailure('"$path" has no uncommitted changes to discard.'),
        );
      }

      final undoId = _newUndoId();
      final undoDir = Directory(p.join(undoRootDir, undoId))
        ..createSync(recursive: true);
      // Once discarding starts the backup is never deleted: it may be the only
      // copy of the user's content.
      var discarding = false;
      try {
        for (var i = 0; i < entries.length; i++) {
          final file = File(_path.join(folderPath, entries[i].name));
          if (entries[i].hadWorking) {
            await file.copy(p.join(undoDir.path, '$i.bak'));
          }
        }
        for (final entry in entries) {
          discarding = true;
          final failure = await _discardEntry(folderPath, entry);
          if (failure != null) {
            return FailureResult(
              UnexpectedFailure(
                '${failure.message} A backup was kept in "${undoDir.path}".',
              ),
            );
          }
        }
        final after = <Map<String, Object?>>[];
        for (final entry in entries) {
          after.add(await _stateOf(folderPath, entry.name));
        }
        final manifest = <String, Object?>{
          'prefix': prefix,
          'entries': <Map<String, Object?>>[
            for (var i = 0; i < entries.length; i++)
              <String, Object?>{...entries[i].toJson(), 'after': after[i]},
          ],
        };
        await File(p.join(undoDir.path, 'manifest.json'))
            .writeAsString(jsonEncode(manifest), flush: true);
      } on Object {
        if (!discarding) await _undoDirDelete(undoDir);
        rethrow;
      }
      return Success(
        ChatReviewDiscardResult(
          undoId: undoId,
          path: path,
          oldPath: oldPath,
          status: oldPath != null && oldPath != path
              ? ChatReviewFileStatus.renamed
              : !entries.first.inHead
              ? ChatReviewFileStatus.added
              : !entries.first.hadWorking
              ? ChatReviewFileStatus.deleted
              : ChatReviewFileStatus.modified,
        ),
      );
    } on FileSystemException catch (e, st) {
      return FailureResult(
        UnexpectedFailure(
          'Could not discard "$path": ${e.message}.',
          cause: e,
          stackTrace: st,
        ),
      );
    }
  }

  @override
  Future<Result<ChatReviewUndoResult>> undoDiscard(
    String folderPath, {
    required String undoRootDir,
    required String undoId,
  }) async {
    if (!_undoIdPattern.hasMatch(undoId)) {
      return const FailureResult(ValidationFailure('Invalid undo id.'));
    }
    final undoDir = Directory(p.join(undoRootDir, undoId));
    final manifestFile = File(p.join(undoDir.path, 'manifest.json'));
    if (!manifestFile.existsSync()) {
      return const FailureResult(
        NotFoundFailure('There is nothing to undo for this discard.'),
      );
    }
    try {
      final manifest =
          jsonDecode(await manifestFile.readAsString()) as Map<String, Object?>;
      final entries = <_Entry>[
        for (final raw in manifest['entries']! as List<Object?>)
          _Entry.fromJson(raw! as Map<String, Object?>),
      ];
      final expected = <Map<String, Object?>>[
        for (final raw in manifest['entries']! as List<Object?>)
          (raw! as Map<String, Object?>)['after']! as Map<String, Object?>,
      ];
      final prefix = manifest['prefix']! as String;

      for (var i = 0; i < entries.length; i++) {
        final containment = _checkContained(folderPath, entries[i].name);
        if (containment != null) return FailureResult(containment);
        final now = await _stateOf(folderPath, entries[i].name);
        if (now['exists'] != expected[i]['exists'] ||
            now['sha256'] != expected[i]['sha256']) {
          return FailureResult(
            ConflictFailure(
              '"${entries[i].name}" changed after it was discarded, so Undo '
              'did not restore it.',
            ),
          );
        }
      }

      for (var i = 0; i < entries.length; i++) {
        final entry = entries[i];
        final file = File(_path.join(folderPath, entry.name));
        if (entry.hadWorking) {
          file.parent.createSync(recursive: true);
          await File(p.join(undoDir.path, '$i.bak')).copy(file.path);
        } else if (file.existsSync()) {
          await file.delete();
        }
        if (entry.indexMode != null) {
          final result = await _git(folderPath, <String>[
            'update-index',
            '--add',
            '--cacheinfo',
            '${entry.indexMode},${entry.indexHash},$prefix${entry.name}',
          ]);
          if (result.exitCode != 0) {
            return FailureResult(
              UnexpectedFailure('Could not restore "${entry.name}" in git.'),
            );
          }
        } else if (entry.inHead) {
          await _git(folderPath, <String>[
            'rm',
            '--cached',
            '--ignore-unmatch',
            '-q',
            '--',
            entry.name,
          ]);
        }
      }
      await _undoDirDelete(undoDir);
      return Success(
        ChatReviewUndoResult(
          path: entries.first.name,
          oldPath: entries.length > 1 ? entries[1].name : null,
        ),
      );
    } on FileSystemException catch (e, st) {
      return FailureResult(
        UnexpectedFailure(
          'Could not undo the discard: ${e.message}.',
          cause: e,
          stackTrace: st,
        ),
      );
    }
  }

  /// Whether [name] is one file: not a tree in HEAD and not a prefix of other
  /// tracked paths. A folder would otherwise discard its files unsaved.
  Future<bool> _isSingleFile(
    String folderPath,
    String prefix,
    String name,
  ) async {
    final type = await _git(folderPath, <String>[
      'cat-file',
      '-t',
      'HEAD:$prefix$name',
    ]);
    if (type.exitCode == 0 && type.stdout.trim() == 'tree') return false;
    final tracked = await _git(folderPath, <String>[
      'ls-files',
      '-z',
      '--',
      name,
    ]);
    return tracked.stdout
        .split('\x00')
        .where((path) => path.isNotEmpty)
        .every((path) => path == name);
  }

  /// Returns the entry's state, or null when [name] has no uncommitted change.
  Future<_Entry?> _inspect(
    String folderPath,
    String prefix,
    String name,
  ) async {
    final rootPath = '$prefix$name';
    final status = await _git(folderPath, <String>[
      'status',
      '--porcelain=v1',
      '-z',
      '--untracked-files=all',
      '--',
      name,
    ]);
    if (status.exitCode != 0 || status.stdout.isEmpty) return null;
    final head = await _git(folderPath, <String>[
      'cat-file',
      '-e',
      'HEAD:$rootPath',
    ]);
    final index = await _git(folderPath, <String>[
      'ls-files',
      '-s',
      '-z',
      '--',
      name,
    ]);
    String? mode;
    String? hash;
    final line = index.stdout.split('\x00').first;
    if (index.exitCode == 0 && line.isNotEmpty) {
      final fields = line.split('\t').first.split(' ');
      mode = fields[0];
      hash = fields[1];
    }
    final file = File(_path.join(folderPath, name));
    return _Entry(
      name: name,
      inHead: head.exitCode == 0,
      hadWorking: file.existsSync(),
      indexMode: mode,
      indexHash: hash,
    );
  }

  Future<Failure?> _discardEntry(String folderPath, _Entry entry) async {
    if (entry.inHead) {
      final result = await _git(folderPath, <String>[
        'restore',
        '--source=HEAD',
        '--staged',
        '--worktree',
        '--',
        entry.name,
      ]);
      if (result.exitCode != 0) {
        return UnexpectedFailure('Could not discard "${entry.name}".');
      }
      return null;
    }
    final result = await _git(folderPath, <String>[
      'rm',
      '--cached',
      '--ignore-unmatch',
      '-q',
      '-f',
      '--',
      entry.name,
    ]);
    if (result.exitCode != 0) {
      return UnexpectedFailure('Could not discard "${entry.name}".');
    }
    final file = File(_path.join(folderPath, entry.name));
    if (file.existsSync()) await file.delete();
    return null;
  }

  Future<Map<String, Object?>> _stateOf(String folderPath, String name) async {
    final file = File(_path.join(folderPath, name));
    if (!file.existsSync()) {
      return const <String, Object?>{'exists': false, 'sha256': null};
    }
    final digest = sha256.convert(await file.readAsBytes()).toString();
    return <String, Object?>{'exists': true, 'sha256': digest};
  }

  /// Rejects paths whose parent folder or the file itself leaves the chat
  /// folder through a symlink.
  Failure? _checkContained(String folderPath, String name) {
    final target = _path.join(folderPath, name);
    if (FileSystemEntity.isLinkSync(target)) {
      return ValidationFailure(
        '"$name" is a symbolic link and cannot be discarded.',
      );
    }
    final parent = Directory(_path.dirname(target));
    if (!parent.existsSync()) return null;
    final root = Directory(folderPath).resolveSymbolicLinksSync();
    final resolved = parent.resolveSymbolicLinksSync();
    if (!_path.equals(root, resolved) && !_path.isWithin(root, resolved)) {
      return ValidationFailure('"$name" is outside the chat folder.');
    }
    return null;
  }

  String _newUndoId() => List<String>.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  Future<void> _undoDirDelete(Directory dir) async {
    if (dir.existsSync()) await dir.delete(recursive: true);
  }
}

final class _Entry {
  const new({
    required this.name,
    required this.inHead,
    required this.hadWorking,
    this.indexMode,
    this.indexHash,
  });

  factory fromJson(Map<String, Object?> json) => _Entry(
    name: json['name']! as String,
    inHead: json['inHead']! as bool,
    hadWorking: json['hadWorking']! as bool,
    indexMode: json['indexMode'] as String?,
    indexHash: json['indexHash'] as String?,
  );

  final String name;
  final bool inHead;
  final bool hadWorking;
  final String? indexMode;
  final String? indexHash;

  Map<String, Object?> toJson() => <String, Object?>{
    'name': name,
    'inHead': inHead,
    'hadWorking': hadWorking,
    'indexMode': indexMode,
    'indexHash': indexHash,
  };
}
