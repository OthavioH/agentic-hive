import 'dart:io';
import 'dart:typed_data';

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
}
