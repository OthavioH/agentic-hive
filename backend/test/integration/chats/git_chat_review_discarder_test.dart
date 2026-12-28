import 'dart:io';
import 'dart:typed_data';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/chats/git_chat_review_discarder.dart';
import 'package:agentic_hive_backend/src/data/harnesses/io_process_runner.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

Future<String> _git(String cwd, List<String> args) async {
  final result = await Process.run('git', args, workingDirectory: cwd);
  if (result.exitCode != 0) {
    throw StateError('git ${args.join(' ')} failed: ${result.stderr}');
  }
  return result.stdout as String;
}

void main() {
  late Directory repo;
  late Directory undoRoot;
  late GitChatReviewDiscarder discarder;

  File file(String name) => File(p.join(repo.path, name));

  Future<void> commitAll(String message) async {
    await _git(repo.path, <String>['add', '-A']);
    await _git(repo.path, <String>['commit', '-m', message]);
  }

  Future<String> status() => _git(repo.path, <String>[
    'status',
    '--porcelain=v1',
    '--untracked-files=all',
  ]);

  Future<ChatReviewDiscardResult> discard(
    String path, {
    String? oldPath,
  }) async {
    final result = await discarder.discardFile(
      repo.path,
      undoRootDir: undoRoot.path,
      path: path,
      oldPath: oldPath,
    );
    return result.valueOrNull!;
  }

  Future<Result<ChatReviewUndoResult>> undo(String undoId) => discarder
      .undoDiscard(repo.path, undoRootDir: undoRoot.path, undoId: undoId);

  setUp(() async {
    final temp = await Directory.systemTemp.createTemp('review_discarder_');
    repo = Directory(p.join(temp.path, 'repo'))..createSync();
    undoRoot = Directory(p.join(temp.path, 'undo'));
    discarder = GitChatReviewDiscarder(processRunner: const IoProcessRunner());
    await _git(repo.path, <String>['init', '-b', 'main']);
    await _git(repo.path, <String>['config', 'user.name', 'Test User']);
    await _git(repo.path, <String>['config', 'user.email', 't@example.com']);
    await _git(repo.path, <String>['config', 'core.autocrlf', 'false']);
    file('a.txt').writeAsStringSync('one\n');
    file('keep.txt').writeAsStringSync('keep\n');
    file('old.txt').writeAsStringSync('rename me\nline2\nline3\nline4\n');
    await commitAll('init');
  });

  tearDown(() async {
    final root = repo.parent;
    if (root.existsSync()) await root.delete(recursive: true);
  });

  test(
    'discards an untracked file and undo restores its exact bytes',
    () async {
      final bytes = Uint8List.fromList(<int>[0, 1, 2, 255, 13, 10, 200]);
      file('new.bin').writeAsBytesSync(bytes);

      final result = await discard('new.bin');
      expect(file('new.bin').existsSync(), isFalse);
      expect(result.status, ChatReviewFileStatus.added);

      final undone = await undo(result.undoId);
      expect(undone.isSuccess, isTrue);
      expect(file('new.bin').readAsBytesSync(), bytes);
      expect(await status(), '?? new.bin\n');
    },
  );

  test('discards a modified tracked file and undo restores edits', () async {
    file('a.txt').writeAsStringSync('one\ntwo\n');

    final result = await discard('a.txt');
    expect(file('a.txt').readAsStringSync(), 'one\n');
    expect(await status(), isEmpty);

    expect((await undo(result.undoId)).isSuccess, isTrue);
    expect(file('a.txt').readAsStringSync(), 'one\ntwo\n');
    expect(await status(), ' M a.txt\n');
  });

  test('discards staged edits and undo restores working and index', () async {
    file('a.txt').writeAsStringSync('staged\n');
    await _git(repo.path, <String>['add', 'a.txt']);
    file('a.txt').writeAsStringSync('staged\nplus unstaged\n');

    final result = await discard('a.txt');
    expect(file('a.txt').readAsStringSync(), 'one\n');
    expect(await status(), isEmpty);

    await undo(result.undoId);
    expect(file('a.txt').readAsStringSync(), 'staged\nplus unstaged\n');
    expect(await status(), 'MM a.txt\n');
  });

  test('discards a deleted file and undo deletes it again', () async {
    file('a.txt').deleteSync();

    final result = await discard('a.txt');
    expect(result.status, ChatReviewFileStatus.deleted);
    expect(file('a.txt').readAsStringSync(), 'one\n');

    await undo(result.undoId);
    expect(file('a.txt').existsSync(), isFalse);
    expect(await status(), ' D a.txt\n');
  });

  test('discards a staged new file and undo stages it again', () async {
    file('added.txt').writeAsStringSync('fresh\n');
    await _git(repo.path, <String>['add', 'added.txt']);

    final result = await discard('added.txt');
    expect(file('added.txt').existsSync(), isFalse);
    expect(await status(), isEmpty);

    await undo(result.undoId);
    expect(file('added.txt').readAsStringSync(), 'fresh\n');
    expect(await status(), 'A  added.txt\n');
  });

  test('discards a staged rename on both sides and undo restores it', () async {
    await _git(repo.path, <String>['mv', 'old.txt', 'new.txt']);
    file('new.txt').writeAsStringSync('rename me\nline2\nline3\nline4\nedit\n');

    final result = await discard('new.txt', oldPath: 'old.txt');
    expect(result.status, ChatReviewFileStatus.renamed);
    expect(file('new.txt').existsSync(), isFalse);
    expect(
      file('old.txt').readAsStringSync(),
      'rename me\nline2\nline3\nline4\n',
    );
    expect(await status(), isEmpty);

    await undo(result.undoId);
    expect(file('old.txt').existsSync(), isFalse);
    expect(
      file('new.txt').readAsStringSync(),
      'rename me\nline2\nline3\nline4\nedit\n',
    );
    expect(await status(), contains('new.txt'));
    expect(await status(), isNot(contains('?? ')));
  });

  test('undo refuses when the file changed after the discard', () async {
    file('a.txt').writeAsStringSync('mine\n');
    final result = await discard('a.txt');
    file('a.txt').writeAsStringSync('someone else\n');

    final undone = await undo(result.undoId);
    expect(undone, isA<FailureResult<ChatReviewUndoResult>>());
    final failure = (undone as FailureResult<ChatReviewUndoResult>).failure;
    expect(failure, isA<ConflictFailure>());
    expect(failure.message, contains('changed after it was discarded'));
    expect(file('a.txt').readAsStringSync(), 'someone else\n');
  });

  test('undo can only be used once', () async {
    file('a.txt').writeAsStringSync('mine\n');
    final result = await discard('a.txt');
    expect((await undo(result.undoId)).isSuccess, isTrue);
    final again = await undo(result.undoId);
    expect(
      (again as FailureResult<ChatReviewUndoResult>).failure,
      isA<NotFoundFailure>(),
    );
  });

  test('rejects an unchanged file and a malformed undo id', () async {
    final unchanged = await discarder.discardFile(
      repo.path,
      undoRootDir: undoRoot.path,
      path: 'keep.txt',
    );
    expect(
      (unchanged as FailureResult<ChatReviewDiscardResult>).failure,
      isA<ConflictFailure>(),
    );
    expect(file('keep.txt').readAsStringSync(), 'keep\n');

    final bad = await undo('../escape');
    expect(
      (bad as FailureResult<ChatReviewUndoResult>).failure,
      isA<ValidationFailure>(),
    );
  });

  test('rejects a folder that is not a git repository', () async {
    final plain = await Directory.systemTemp.createTemp('plain_');
    addTearDown(() => plain.delete(recursive: true));
    final result = await discarder.discardFile(
      plain.path,
      undoRootDir: undoRoot.path,
      path: 'x.txt',
    );
    expect(
      (result as FailureResult<ChatReviewDiscardResult>).failure,
      isA<ValidationFailure>(),
    );
  });

  test('works from a subfolder of the repository', () async {
    Directory(p.join(repo.path, 'sub')).createSync();
    file('sub/s.txt').writeAsStringSync('s\n');
    await commitAll('sub');
    file('sub/s.txt').writeAsStringSync('s2\n');
    file('a.txt').writeAsStringSync('outside\n');

    final sub = p.join(repo.path, 'sub');
    final result = await discarder.discardFile(
      sub,
      undoRootDir: undoRoot.path,
      path: 's.txt',
    );
    expect(result.isSuccess, isTrue);
    expect(file('sub/s.txt').readAsStringSync(), 's\n');
    expect(file('a.txt').readAsStringSync(), 'outside\n');
  });

  test(
    'refuses a folder path and leaves the files inside it untouched',
    () async {
      Directory(p.join(repo.path, 'sub')).createSync();
      file('sub/s.txt').writeAsStringSync('s\n');
      await commitAll('sub');
      file('sub/s.txt').writeAsStringSync('mine\n');

      final result = await discarder.discardFile(
        repo.path,
        undoRootDir: undoRoot.path,
        path: 'sub',
      );
      expect(result, isA<FailureResult<ChatReviewDiscardResult>>());
      expect(file('sub/s.txt').readAsStringSync(), 'mine\n');

      Directory(p.join(repo.path, 'fresh')).createSync();
      file('fresh/new.txt').writeAsStringSync('new\n');
      final untracked = await discarder.discardFile(
        repo.path,
        undoRootDir: undoRoot.path,
        path: 'fresh',
      );
      expect(untracked, isA<FailureResult<ChatReviewDiscardResult>>());
      expect(file('fresh/new.txt').readAsStringSync(), 'new\n');
    },
  );
}
