import 'dart:io';
import 'dart:typed_data';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/chats/git_chat_review_reader.dart';
import 'package:agentic_hive_backend/src/data/harnesses/io_process_runner.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

Future<void> _git(String cwd, List<String> args) async {
  final result = await Process.run('git', args, workingDirectory: cwd);
  if (result.exitCode != 0) {
    throw StateError(
      'git ${args.join(' ')} failed (${result.exitCode}): '
      '${result.stderr}\n${result.stdout}',
    );
  }
}

Future<String> _gitOut(String cwd, List<String> args) async {
  final result = await Process.run('git', args, workingDirectory: cwd);
  if (result.exitCode != 0) {
    throw StateError(
      'git ${args.join(' ')} failed (${result.exitCode}): ${result.stderr}',
    );
  }
  return result.stdout as String;
}

Future<Directory> _initRepo(Directory dir) async {
  await _git(dir.path, const <String>['init', '-b', 'main']);
  await _git(dir.path, const <String>['config', 'user.name', 'Test User']);
  await _git(dir.path, const <String>[
    'config',
    'user.email',
    'test@example.com',
  ]);
  await _git(dir.path, const <String>['config', 'core.autocrlf', 'false']);
  return dir;
}

Set<String> _dotGitEntries(String repoPath) {
  final gitDir = Directory(p.join(repoPath, '.git'));
  if (!gitDir.existsSync()) return const <String>{};
  return <String>{
    for (final entity in gitDir.listSync(recursive: true, followLinks: false))
      p.relative(entity.path, from: gitDir.path),
  };
}

void main() {
  _branchTests();
  late Directory tempDir;
  late GitChatReviewReader reader;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('git_review_reader_');
    reader = GitChatReviewReader(processRunner: const IoProcessRunner());
  });

  tearDown(() async {
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  test('reports non-git folder and missing folder honestly', () async {
    final nonGit = await reader.summarize(tempDir.path);
    expect(nonGit.isSuccess, isTrue);
    final summary = nonGit.valueOrNull!;
    expect(summary.gitAvailable, isTrue);
    expect(summary.isGitRepo, isFalse);
    expect(summary.folderMissing, isFalse);
    expect(summary.files, isEmpty);

    final missingPath = p.join(tempDir.path, 'does-not-exist');
    final missing = await reader.summarize(missingPath);
    expect(missing.isSuccess, isTrue);
    expect(missing.valueOrNull!.folderMissing, isTrue);
  });

  test('handles unborn HEAD repository cleanly', () async {
    final repo = await _initRepo(
      Directory(p.join(tempDir.path, 'unborn'))..createSync(),
    );
    final emptySummary = (await reader.summarize(repo.path)).valueOrNull!;
    expect(emptySummary.isGitRepo, isTrue);
    expect(emptySummary.hasCommits, isFalse);
    expect(emptySummary.branch, 'main');
    expect(emptySummary.files, isEmpty);

    File(p.join(repo.path, 'staged.txt')).writeAsStringSync('line 1\nline 2\n');
    await _git(repo.path, const <String>['add', 'staged.txt']);
    File(p.join(repo.path, 'staged.txt'))
        .writeAsStringSync('line 1\nline 2\nline 3\n');
    File(p.join(repo.path, 'untracked.txt')).writeAsStringSync('hello\n');

    final indexBefore = File(p.join(repo.path, '.git', 'index'))
        .readAsBytesSync();
    final summary = (await reader.summarize(repo.path)).valueOrNull!;
    expect(summary.hasCommits, isFalse);
    expect(summary.files.map((f) => f.path), <String>[
      'staged.txt',
      'untracked.txt',
    ]);
    final stagedFile = summary.files.firstWhere((f) => f.path == 'staged.txt');
    expect(stagedFile.status, ChatReviewFileStatus.added);
    expect(stagedFile.staged, isTrue);
    expect(stagedFile.unstaged, isTrue);
    expect(stagedFile.addedLines, 3);

    final diff = (await reader.readFileDiff(
      repo.path,
      path: 'staged.txt',
    )).valueOrNull!;
    expect(diff.unifiedDiff, contains('+line 3'));
    expect(diff.addedLines, 3);

    final indexAfter = File(p.join(repo.path, '.git', 'index'))
        .readAsBytesSync();
    expect(indexAfter, equals(indexBefore));
  });

  test('covers modified, staged+unstaged, added, untracked, deleted, renamed, '
      'binary, unicode, spaces, and never modifies .git', () async {
    final repo = await _initRepo(
      Directory(p.join(tempDir.path, 'repo'))..createSync(),
    );

    // Seed initial commit.
    File(p.join(repo.path, 'mod.txt')).writeAsStringSync('one\ntwo\nthree\n');
    File(p.join(repo.path, 'del_unstaged.txt')).writeAsStringSync('bye\n');
    File(p.join(repo.path, 'del_staged.txt')).writeAsStringSync('gone\n');
    File(p.join(repo.path, 'old_pure.txt')).writeAsStringSync('same\n');
    File(p.join(repo.path, 'old_edit.txt'))
        .writeAsStringSync('line1\nline2\nline3\nalpha\nbeta\n');
    File(p.join(repo.path, 'image.bin')).writeAsBytesSync(<int>[0, 1, 2, 3]);
    File(p.join(repo.path, 'same.bin')).writeAsBytesSync(<int>[0, 9, 8, 7]);
    File(p.join(repo.path, 'dir with spaces', 'café.txt'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('bonjour\n');
    File(p.join(repo.path, '-flag.txt')).writeAsStringSync('dash\n');
    await _git(repo.path, const <String>['add', '-A']);
    await _git(repo.path, const <String>['commit', '-m', 'init']);

    // Create every change state.
    File(p.join(repo.path, 'mod.txt'))
        .writeAsStringSync('one\nTWO staged\nthree\n');
    await _git(repo.path, const <String>['add', 'mod.txt']);
    File(p.join(repo.path, 'mod.txt'))
        .writeAsStringSync('one\nTWO staged\nTHREE unstaged\nfour\n');

    File(p.join(repo.path, 'staged_new.txt')).writeAsStringSync('fresh\n');
    await _git(repo.path, const <String>['add', 'staged_new.txt']);

    File(p.join(repo.path, 'untracked.txt'))
        .writeAsStringSync('new a\nnew b\n');
    File(p.join(repo.path, 'empty.txt')).writeAsStringSync('');
    File(p.join(repo.path, 'new.bin'))
        .writeAsBytesSync(Uint8List.fromList(<int>[0x89, 0x50, 0x00, 0x01]));

    File(p.join(repo.path, 'del_unstaged.txt')).deleteSync();
    await _git(repo.path, const <String>['rm', 'del_staged.txt']);

    await _git(repo.path, const <String>['mv', 'old_pure.txt', 'new_pure.txt']);
    await _git(repo.path, const <String>['mv', 'old_edit.txt', 'new_edit.txt']);
    File(p.join(repo.path, 'new_edit.txt'))
        .writeAsStringSync('line1\nline2\nline3\nalpha\nBETA\ngamma\n');

    File(p.join(repo.path, 'image.bin'))
        .writeAsBytesSync(<int>[0, 1, 2, 3, 4, 5, 6]);
    await _git(repo.path, const <String>['mv', 'same.bin', 'moved.bin']);

    File(p.join(repo.path, 'dir with spaces', 'café.txt'))
        .writeAsStringSync('bonjour le monde\n');
    File(p.join(repo.path, '-flag.txt')).writeAsStringSync('dash updated\n');

    // Configure hostile diff.external & core.fsmonitor to prove they never run.
    final markerFile = File(p.join(tempDir.path, 'hostile-ran'));
    await _git(repo.path, <String>[
      'config',
      'diff.external',
      'touch "${markerFile.path}"',
    ]);
    await _git(repo.path, <String>[
      'config',
      'core.fsmonitor',
      'touch "${markerFile.path}"',
    ]);

    final indexFile = File(p.join(repo.path, '.git', 'index'));
    final indexBefore = indexFile.readAsBytesSync();
    final entriesBefore = _dotGitEntries(repo.path);
    final statusBefore = await _gitOut(repo.path, const <String>[
      '--no-optional-locks',
      '-c',
      'core.fsmonitor=false',
      'status',
      '--porcelain=v2',
      '-z',
      '-uall',
    ]);

    final summaryResult = await reader.summarize(repo.path);
    expect(summaryResult.isSuccess, isTrue);
    final summary = summaryResult.valueOrNull!;
    expect(summary.isGitRepo, isTrue);
    expect(summary.hasCommits, isTrue);
    expect(summary.branch, 'main');
    expect(summary.truncated, isFalse);

    final byPath = <String, ChatReviewFile>{
      for (final f in summary.files) f.path: f,
    };

    expect(byPath['mod.txt']?.status, ChatReviewFileStatus.modified);
    expect(byPath['mod.txt']?.staged, isTrue);
    expect(byPath['mod.txt']?.unstaged, isTrue);
    expect(byPath['mod.txt']?.addedLines, 3);
    expect(byPath['mod.txt']?.removedLines, 2);

    expect(byPath['staged_new.txt']?.status, ChatReviewFileStatus.added);
    expect(byPath['staged_new.txt']?.staged, isTrue);

    expect(byPath['untracked.txt']?.status, ChatReviewFileStatus.untracked);
    expect(byPath['untracked.txt']?.addedLines, 2);
    expect(byPath['untracked.txt']?.removedLines, 0);

    expect(byPath['empty.txt']?.status, ChatReviewFileStatus.untracked);
    expect(byPath['empty.txt']?.addedLines, 0);

    expect(byPath['new.bin']?.isBinary, isTrue);
    expect(byPath['new.bin']?.newSizeBytes, 4);

    expect(byPath['image.bin']?.isBinary, isTrue);
    expect(byPath['image.bin']?.oldSizeBytes, 4);
    expect(byPath['image.bin']?.newSizeBytes, 7);

    expect(byPath['moved.bin']?.status, ChatReviewFileStatus.renamed);
    expect(byPath['moved.bin']?.oldPath, 'same.bin');
    expect(byPath['moved.bin']?.isBinary, isTrue);

    expect(byPath['del_unstaged.txt']?.status, ChatReviewFileStatus.deleted);
    expect(byPath['del_staged.txt']?.status, ChatReviewFileStatus.deleted);

    expect(byPath['new_pure.txt']?.status, ChatReviewFileStatus.renamed);
    expect(byPath['new_pure.txt']?.oldPath, 'old_pure.txt');

    expect(byPath['new_edit.txt']?.status, ChatReviewFileStatus.renamed);
    expect(byPath['new_edit.txt']?.oldPath, 'old_edit.txt');
    expect(byPath['new_edit.txt']?.addedLines, 2);
    expect(byPath['new_edit.txt']?.removedLines, 1);

    expect(
      byPath['dir with spaces/café.txt']?.status,
      ChatReviewFileStatus.modified,
    );
    expect(byPath['-flag.txt']?.status, ChatReviewFileStatus.modified);

    // Read diffs for every interesting entry.
    final modDiff = (await reader.readFileDiff(
      repo.path,
      path: 'mod.txt',
    )).valueOrNull!;
    expect(modDiff.unifiedDiff, contains('+THREE unstaged'));
    expect(modDiff.unifiedDiff, contains('-two'));

    final untrackedDiff = (await reader.readFileDiff(
      repo.path,
      path: 'untracked.txt',
    )).valueOrNull!;
    expect(untrackedDiff.unifiedDiff, contains('@@ -0,0 +1,2 @@'));
    expect(untrackedDiff.unifiedDiff, contains('+new a'));

    final emptyDiff = (await reader.readFileDiff(
      repo.path,
      path: 'empty.txt',
    )).valueOrNull!;
    expect(emptyDiff.unifiedDiff, isEmpty);

    final delDiff = (await reader.readFileDiff(
      repo.path,
      path: 'del_unstaged.txt',
    )).valueOrNull!;
    expect(delDiff.unifiedDiff, contains('-bye'));

    final pureRenameDiff = (await reader.readFileDiff(
      repo.path,
      path: 'new_pure.txt',
      oldPath: 'old_pure.txt',
    )).valueOrNull!;
    expect(pureRenameDiff.status, ChatReviewFileStatus.renamed);
    expect(pureRenameDiff.oldPath, 'old_pure.txt');

    final editRenameDiff = (await reader.readFileDiff(
      repo.path,
      path: 'new_edit.txt',
      oldPath: 'old_edit.txt',
    )).valueOrNull!;
    expect(editRenameDiff.unifiedDiff, contains('+BETA'));
    expect(editRenameDiff.unifiedDiff, contains('+gamma'));

    final binDiff = (await reader.readFileDiff(
      repo.path,
      path: 'image.bin',
    )).valueOrNull!;
    expect(binDiff.isBinary, isTrue);
    expect(binDiff.oldSizeBytes, 4);
    expect(binDiff.newSizeBytes, 7);
    expect(binDiff.unifiedDiff, isEmpty);

    final dashDiff = (await reader.readFileDiff(
      repo.path,
      path: '-flag.txt',
    )).valueOrNull!;
    expect(dashDiff.unifiedDiff, contains('+dash updated'));

    final unicodeDiff = (await reader.readFileDiff(
      repo.path,
      path: 'dir with spaces/café.txt',
    )).valueOrNull!;
    expect(unicodeDiff.unifiedDiff, contains('+bonjour le monde'));

    // Read-only invariant: index bytes, .git file list, and status unchanged.
    expect(markerFile.existsSync(), isFalse);
    expect(indexFile.readAsBytesSync(), equals(indexBefore));
    expect(_dotGitEntries(repo.path), equals(entriesBefore));
    final statusAfter = await _gitOut(repo.path, const <String>[
      '--no-optional-locks',
      '-c',
      'core.fsmonitor=false',
      'status',
      '--porcelain=v2',
      '-z',
      '-uall',
    ]);
    expect(statusAfter, equals(statusBefore));
  });

  test('truncates oversized untracked and tracked diffs cleanly', () async {
    final capped = GitChatReviewReader(
      processRunner: const IoProcessRunner(),
      maxDiffBytes: 120,
      maxDiffLines: 10,
      maxStatReadBytes: 80,
    );
    final repo = await _initRepo(
      Directory(p.join(tempDir.path, 'large'))..createSync(),
    );
    File(p.join(repo.path, 'tracked.txt')).writeAsStringSync('base\n');
    await _git(repo.path, const <String>['add', '-A']);
    await _git(repo.path, const <String>['commit', '-m', 'init']);

    final bigLines = List<String>.generate(
      40,
      (i) => 'line-$i-0123456789abcdef',
    ).join('\n');
    File(p.join(repo.path, 'tracked.txt')).writeAsStringSync('$bigLines\n');
    File(p.join(repo.path, 'untracked_big.txt'))
        .writeAsStringSync('$bigLines\n');

    final summary = (await capped.summarize(repo.path)).valueOrNull!;
    final untracked = summary.files.firstWhere(
      (f) => f.path == 'untracked_big.txt',
    );
    expect(untracked.statsTruncated, isTrue);

    final trackedDiff = (await capped.readFileDiff(
      repo.path,
      path: 'tracked.txt',
    )).valueOrNull!;
    expect(trackedDiff.truncated, isTrue);
    expect(trackedDiff.notice, isNotNull);

    final untrackedDiff = (await capped.readFileDiff(
      repo.path,
      path: 'untracked_big.txt',
    )).valueOrNull!;
    expect(untrackedDiff.truncated, isTrue);
    expect(untrackedDiff.notice, isNotNull);
  });

  test('guards against symlink escape outside the chat folder', () async {
    final repo = await _initRepo(
      Directory(p.join(tempDir.path, 'sym_repo'))..createSync(),
    );
    File(p.join(repo.path, 'seed.txt')).writeAsStringSync('seed\n');
    await _git(repo.path, const <String>['add', '-A']);
    await _git(repo.path, const <String>['commit', '-m', 'init']);

    final secret = File(p.join(tempDir.path, 'secret.txt'))
      ..writeAsStringSync('TOP_SECRET_VALUE\n');
    final linkPath = p.join(repo.path, 'escape.txt');
    var created = false;
    try {
      Link(linkPath).createSync(secret.path);
      created = true;
    } on FileSystemException {
      // On Windows without Developer Mode/admin, creating file symlinks may fail.
    }
    if (!created) return;

    final diff = (await reader.readFileDiff(
      repo.path,
      path: 'escape.txt',
    )).valueOrNull!;
    expect(diff.unifiedDiff, isNot(contains('TOP_SECRET_VALUE')));
    expect(diff.notice, isNotNull);
  });

  group('chat in a subfolder of a repository', () {
    late Directory repo;
    late Directory chat;

    void write(String relative, String content) =>
        File(p.joinAll(<String>[repo.path, ...relative.split('/')]))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(content);

    setUp(() async {
      repo = await _initRepo(
        Directory(p.join(tempDir.path, 'mono'))..createSync(),
      );
      write('same.txt', 'root base\n');
      write('source.txt', 'SIBLING one\nSIBLING two\nSIBLING three\n');
      write('app/same.txt', 'app base\n');
      write('app/old.txt', 'line1\nline2\nline3\nline4\n');
      write('app/lib/gone.txt', 'bye\n');
      write('app2/other.txt', 'app2 base\n');
      File(p.join(repo.path, 'app', 'data.bin')).writeAsBytesSync(<int>[0, 1]);
      await _git(repo.path, const <String>['add', '-A']);
      await _git(repo.path, const <String>['commit', '-m', 'init']);
      chat = Directory(p.join(repo.path, 'app'));

      write('same.txt', 'ROOT_CHANGE\n');
      write('app2/other.txt', 'SIBLING_CHANGE\n');
      write('app/same.txt', 'app change\n');
      write('app/lib/new.txt', 'fresh\n');
      File(p.join(chat.path, 'lib', 'gone.txt')).deleteSync();
      File(p.join(chat.path, 'data.bin')).writeAsBytesSync(<int>[0, 1, 2]);
      await _git(repo.path, const <String>['mv', 'app/old.txt', 'app/new.txt']);
      await _git(repo.path, const <String>[
        'mv',
        'source.txt',
        'app/moved_in.txt',
      ]);
    });

    test('lists only its own files, relative to the chat folder', () async {
      final summary = (await reader.summarize(chat.path)).valueOrNull!;
      final byPath = <String, ChatReviewFile>{
        for (final f in summary.files) f.path: f,
      };
      expect(byPath.keys, <String>[
        'data.bin',
        'lib/gone.txt',
        'lib/new.txt',
        'moved_in.txt',
        'new.txt',
        'same.txt',
      ]);
      expect(byPath['same.txt']!.addedLines, 1);
      expect(byPath['same.txt']!.removedLines, 1);
      expect(byPath['lib/new.txt']!.addedLines, 1);
      expect(byPath['data.bin']!.oldSizeBytes, 2);
      expect(byPath['data.bin']!.newSizeBytes, 3);
      expect(byPath['new.txt']!.status, ChatReviewFileStatus.renamed);
      expect(byPath['new.txt']!.oldPath, 'old.txt');
      // Its source is outside the chat folder, so it reads as a new file.
      expect(byPath['moved_in.txt']!.status, ChatReviewFileStatus.added);
      expect(byPath['moved_in.txt']!.oldPath, isNull);
      expect(byPath['moved_in.txt']!.addedLines, 3);
    });

    test('every listed file opens its own diff', () async {
      final expected = <String, String>{
        'same.txt': '+app change',
        'lib/gone.txt': '-bye',
        'lib/new.txt': '+fresh',
        'new.txt': 'rename from old.txt',
        'moved_in.txt': '+SIBLING one',
      };
      for (final MapEntry(key: path, value: text) in expected.entries) {
        final diff = (await reader.readFileDiff(
          chat.path,
          path: path,
          oldPath: path == 'new.txt' ? 'old.txt' : null,
        )).valueOrNull!;
        expect(diff.path, path);
        expect(diff.unifiedDiff, contains(text), reason: path);
        expect(diff.unifiedDiff, isNot(contains('ROOT_CHANGE')));
      }
      final binary = (await reader.readFileDiff(
        chat.path,
        path: 'data.bin',
      )).valueOrNull!;
      expect(binary.isBinary, isTrue);
      expect(binary.oldSizeBytes, 2);
      expect(binary.newSizeBytes, 3);
    });

    test('never returns content from outside the chat folder', () async {
      for (final path in <String>[
        '../same.txt',
        '../app2/other.txt',
        'app2/other.txt',
        '../source.txt',
        p.join(repo.path, 'same.txt'),
      ]) {
        for (final oldPath in <String?>[null, 'same.txt']) {
          final diff = (await reader.readFileDiff(
            chat.path,
            path: path,
            oldPath: oldPath,
          )).valueOrNull;
          expect(
            diff?.unifiedDiff ?? '',
            isNot(anyOf(contains('_CHANGE'), contains('SIBLING'))),
            reason: path,
          );
        }
      }
      final viaOldPath = (await reader.readFileDiff(
        chat.path,
        path: 'same.txt',
        oldPath: '../app2/other.txt',
      )).valueOrNull;
      expect(viaOldPath?.unifiedDiff ?? '', isNot(contains('SIBLING')));
    });
  });

  test('a path without changes does not borrow another entry', () async {
    final repo = await _initRepo(
      Directory(p.join(tempDir.path, 'borrow'))..createSync(),
    );
    File(p.join(repo.path, 'kept.txt')).writeAsStringSync('kept\n');
    await _git(repo.path, const <String>['add', '-A']);
    await _git(repo.path, const <String>['commit', '-m', 'init']);
    File(p.join(repo.path, 'dir', 'untracked.txt'))
      ..parent.createSync()
      ..writeAsStringSync('new\n');

    final diff = (await reader.readFileDiff(
      repo.path,
      path: 'kept.txt',
      oldPath: 'dir/untracked.txt',
    )).valueOrNull!;
    expect(diff.status, ChatReviewFileStatus.modified);
    expect(diff.oldPath, isNull);
    expect(diff.unifiedDiff, isEmpty);
  });

  test('reads untracked file content without blocking the isolate', () async {
    final repo = await _initRepo(
      Directory(p.join(tempDir.path, 'async'))..createSync(),
    );
    File(p.join(repo.path, 'moved.txt')).writeAsStringSync('same\n');
    await _git(repo.path, const <String>['add', '-A']);
    await _git(repo.path, const <String>['commit', '-m', 'init']);
    await _git(repo.path, const <String>['mv', 'moved.txt', 'renamed.txt']);
    File(p.join(repo.path, 'new.txt')).writeAsStringSync('a\nb\n');

    final summary = (await IOOverrides.runWithIOOverrides(
      () => reader.summarize(repo.path),
      _NoSyncReads(),
    )).valueOrNull!;
    expect(summary.files.map((f) => f.path), <String>[
      'new.txt',
      'renamed.txt',
    ]);
    expect(summary.files.first.addedLines, 2);
  });

  group('readFileContent', () {
    test('reads text and binary files even without git', () async {
      final folder = Directory(p.join(tempDir.path, 'plain_folder'))
        ..createSync();
      File(p.join(folder.path, 'notes.md')).writeAsStringSync('# Hi\nline 2\n');
      File(p.join(folder.path, 'img.bin'))
          .writeAsBytesSync(<int>[0x89, 0x50, 0x4E, 0x47, 0x00, 0x01]);
      File(p.join(folder.path, 'empty.txt')).writeAsStringSync('');

      final text = (await reader.readFileContent(
        folder.path,
        path: 'notes.md',
      )).valueOrNull!;
      expect(text.isBinary, isFalse);
      expect(text.content, '# Hi\nline 2\n');
      expect(text.lineCount, 2);
      expect(text.truncated, isFalse);

      final bin = (await reader.readFileContent(
        folder.path,
        path: 'img.bin',
      )).valueOrNull!;
      expect(bin.isBinary, isTrue);
      expect(bin.content, isEmpty);
      expect(bin.sizeBytes, 6);

      final empty = (await reader.readFileContent(
        folder.path,
        path: 'empty.txt',
      )).valueOrNull!;
      expect(empty.isBinary, isFalse);
      expect(empty.content, isEmpty);
      expect(empty.lineCount, 0);
      expect(empty.sizeBytes, 0);
    });

    test('truncates files exceeding line or byte limits', () async {
      final folder = Directory(p.join(tempDir.path, 'capped'))..createSync();
      File(p.join(folder.path, 'many.txt')).writeAsStringSync(
        <String>[for (var i = 1; i <= 20; i++) 'line $i'].join('\n'),
      );
      final smallReader = GitChatReviewReader(
        processRunner: const IoProcessRunner(),
        maxFileLines: 5,
      );
      final capped = (await smallReader.readFileContent(
        folder.path,
        path: 'many.txt',
      )).valueOrNull!;
      expect(capped.truncated, isTrue);
      expect(capped.lineCount, 5);
      expect(capped.notice, isNotNull);
    });

    test(
      'never serves files outside the chat folder or via symlinks',
      () async {
        final parent = Directory(p.join(tempDir.path, 'contain'))..createSync();
        final chatDir = Directory(p.join(parent.path, 'chat'))..createSync();
        final secret = File(p.join(parent.path, 'secret.txt'))
          ..writeAsStringSync('TOP_SECRET');
        final subDir = Directory(p.join(chatDir.path, 'sub'))..createSync();
        File(p.join(subDir.path, 'ok.txt')).writeAsStringSync('OK');

        for (final bad in <String>[
          '../secret.txt',
          'sub/../../secret.txt',
          secret.path,
          '/etc/passwd',
        ]) {
          final res = await reader.readFileContent(chatDir.path, path: bad);
          expect(res.isFailure, isTrue, reason: bad);
          expect(
            (res as FailureResult<ChatReviewFileContent>).failure,
            isA<ValidationFailure>(),
            reason: bad,
          );
        }

        // Directory returns validation failure, missing returns not found.
        final dirRes = await reader.readFileContent(chatDir.path, path: 'sub');
        expect(
          (dirRes as FailureResult<ChatReviewFileContent>).failure,
          isA<ValidationFailure>(),
        );
        final missingRes = await reader.readFileContent(
          chatDir.path,
          path: 'nope.txt',
        );
        expect(
          (missingRes as FailureResult<ChatReviewFileContent>).failure,
          isA<NotFoundFailure>(),
        );

        // Symlink escaping outside chatDir is rejected when symlinks are
        // permitted by the OS.
        final link = Link(p.join(chatDir.path, 'escape_link.txt'));
        var createdLink = false;
        try {
          link.createSync(secret.path);
          createdLink = true;
        } on FileSystemException {
          // Windows without Developer Mode may disallow symlink creation.
        }
        if (createdLink) {
          final escaped = await reader.readFileContent(
            chatDir.path,
            path: 'escape_link.txt',
          );
          expect(escaped.isFailure, isTrue);
          expect(
            (escaped as FailureResult<ChatReviewFileContent>).failure,
            isA<ValidationFailure>(),
          );
        }
      },
    );
  });
}

void _branchTests() => group('branch source', () {
  late Directory tempDir;
  late GitChatReviewReader reader;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('git_review_branch_');
    reader = GitChatReviewReader(processRunner: const IoProcessRunner());
  });

  tearDown(() async {
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  test('whole branch lists commits and tracked edits since its base', () async {
    final repo = await _initRepo(
      Directory(p.join(tempDir.path, 'branch'))..createSync(),
    );
    File(p.join(repo.path, 'base.txt')).writeAsStringSync('base\n');
    await _git(repo.path, const <String>['add', 'base.txt']);
    await _git(repo.path, const <String>['commit', '-m', 'base']);
    await _git(repo.path, const <String>['checkout', '-b', 'feature/x']);
    File(p.join(repo.path, 'feature.txt')).writeAsStringSync('one\ntwo\n');
    await _git(repo.path, const <String>['add', 'feature.txt']);
    await _git(repo.path, const <String>['commit', '-m', 'feature']);
    File(p.join(repo.path, 'base.txt')).writeAsStringSync('base\nedited\n');

    final summary = (await reader.summarize(
      repo.path,
      source: ChatReviewSource.branch,
    )).valueOrNull!;
    expect(summary.baseBranch, 'main');
    expect(summary.branch, 'feature/x');
    expect(
      {for (final f in summary.files) f.path: f.status},
      <String, ChatReviewFileStatus>{
        'feature.txt': ChatReviewFileStatus.added,
        'base.txt': ChatReviewFileStatus.modified,
      },
    );
    expect(summary.totalAddedLines, 3);

    final diff = (await reader.readFileDiff(
      repo.path,
      path: 'feature.txt',
      source: ChatReviewSource.branch,
    )).valueOrNull!;
    expect(diff.status, ChatReviewFileStatus.added);
    expect(diff.unifiedDiff, contains('+two'));
  });

  test('whole branch starts where the branch left its base, not at the base '
      'tip', () async {
    final repo = await _initRepo(
      Directory(p.join(tempDir.path, 'fork'))..createSync(),
    );
    File(p.join(repo.path, 'base.txt')).writeAsStringSync('base\n');
    await _git(repo.path, const <String>['add', 'base.txt']);
    await _git(repo.path, const <String>['commit', '-m', 'base']);
    await _git(repo.path, const <String>['checkout', '-b', 'feature/x']);
    File(p.join(repo.path, 'feature.txt')).writeAsStringSync('one\n');
    await _git(repo.path, const <String>['add', 'feature.txt']);
    await _git(repo.path, const <String>['commit', '-m', 'feature']);
    await _git(repo.path, const <String>['checkout', 'main']);
    File(p.join(repo.path, 'later.txt')).writeAsStringSync('later\n');
    await _git(repo.path, const <String>['add', 'later.txt']);
    await _git(repo.path, const <String>['commit', '-m', 'later on main']);
    await _git(repo.path, const <String>['checkout', 'feature/x']);

    final summary = (await reader.summarize(
      repo.path,
      source: ChatReviewSource.branch,
    )).valueOrNull!;
    expect(summary.baseBranch, 'main');
    expect(
      {for (final f in summary.files) f.path: f.status},
      <String, ChatReviewFileStatus>{'feature.txt': ChatReviewFileStatus.added},
    );
  });

  test('whole branch explains an unknown base instead of guessing', () async {
    final repo = await _initRepo(
      Directory(p.join(tempDir.path, 'trunk'))..createSync(),
    );
    File(p.join(repo.path, 'base.txt')).writeAsStringSync('base\n');
    await _git(repo.path, const <String>['add', 'base.txt']);
    await _git(repo.path, const <String>['commit', '-m', 'base']);
    await _git(repo.path, const <String>['branch', '-m', 'trunk']);
    await _git(repo.path, const <String>['checkout', '-b', 'feature']);

    final summary = (await reader.summarize(
      repo.path,
      source: ChatReviewSource.branch,
    )).valueOrNull!;
    expect(summary.isGitRepo, isTrue);
    expect(summary.baseBranch, isNull);
    expect(summary.files, isEmpty);

    final diff = await reader.readFileDiff(
      repo.path,
      path: 'base.txt',
      source: ChatReviewSource.branch,
    );
    expect(diff.isFailure, isTrue);
  });
});

/// Hands out `.txt` files that refuse to be opened synchronously.
final class _NoSyncReads extends IOOverrides {
  @override
  File createFile(String path) => path.endsWith('.txt')
      ? _AsyncOnlyFile(super.createFile(path))
      : super.createFile(path);
}

final class _AsyncOnlyFile implements File {
  const new(this._file);

  final File _file;

  @override
  Future<int> length() => _file.length();

  @override
  int lengthSync() => _file.lengthSync();

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) =>
      _file.open(mode: mode);

  @override
  String resolveSymbolicLinksSync() => _file.resolveSymbolicLinksSync();

  @override
  Object? noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Unexpected ${invocation.memberName}');
}
