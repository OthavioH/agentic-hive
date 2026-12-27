import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_backend/src/data/chats/fs_chat_review_watcher.dart';
import 'package:agentic_hive_backend/src/data/harnesses/io_process_runner.dart';
import 'package:agentic_hive_backend/src/data/watching/folder_tree_watcher.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

Future<void> _git(String cwd, List<String> args) async {
  final result = await Process.run('git', args, workingDirectory: cwd);
  if (result.exitCode != 0) {
    throw StateError('git ${args.join(' ')} failed: ${result.stderr}');
  }
}

Future<void> _waitUntil(bool Function() condition, String reason) async {
  final watch = Stopwatch()..start();
  while (!condition()) {
    if (watch.elapsed > const Duration(seconds: 15)) fail(reason);
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  late Directory tempDir;
  late FsChatReviewWatcher watcher;
  late List<ChatEventPayload> events;

  /// Lets the scan and pending debounces finish, then forgets their events.
  Future<void> settle() async {
    await Future<void>.delayed(const Duration(seconds: 1));
    events.clear();
  }

  Future<void> waitForEvent(String reason) =>
      _waitUntil(() => events.isNotEmpty, reason);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('fs_review_watcher_');
    watcher = FsChatReviewWatcher(
      tree: currentFolderTreeWatcher(processRunner: const IoProcessRunner()),
      debounceDuration: const Duration(milliseconds: 50),
      idleTimeout: const Duration(minutes: 1),
    );
    events = <ChatEventPayload>[];
    final sub = watcher.events.listen(events.add);
    addTearDown(sub.cancel);
  });

  tearDown(() async {
    await watcher.close();
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  test(
    'emits debounced reviewChanged on file edits and stops cleanly',
    () async {
      watcher.watchChat('c1', tempDir.path);
      await settle();

      final file = File(p.join(tempDir.path, 'hello.txt'));
      await file.writeAsString('one');
      await file.writeAsString('two');
      await file.writeAsString('three');

      await waitForEvent('no event for a file in the root');
      expect(events.first, const ChatEventPayload.reviewChanged(chatId: 'c1'));

      watcher.stopChat('c1');
      await settle();
      await file.writeAsString('four');
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(events, isEmpty);
    },
  );

  test('ignores .git/index.lock and .git/objects noise', () async {
    final gitObjects = Directory(p.join(tempDir.path, '.git', 'objects', 'ab'))
      ..createSync(recursive: true);

    watcher.watchChat('c2', tempDir.path);
    await settle();

    await File(p.join(tempDir.path, '.git', 'index.lock')).writeAsString('');
    await File(p.join(gitObjects.path, 'cdef01')).writeAsBytes(<int>[1, 2, 3]);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(events, isEmpty);
  });

  test('sees changes in nested folders, including new and moved', () async {
    await _git(tempDir.path, const <String>['init', '-b', 'main']);
    final nested = Directory(p.join(tempDir.path, 'lib', 'src'))
      ..createSync(recursive: true);
    final file = File(p.join(nested.path, 'a.txt'))..writeAsStringSync('one');

    watcher.watchChat('c3', tempDir.path);
    await settle();
    file.writeAsStringSync('two');
    await waitForEvent('no event for an existing nested folder');

    await settle();
    final added = Directory(p.join(nested.path, 'new'))..createSync();
    await waitForEvent('no event for a new folder');
    await settle();
    File(p.join(added.path, 'b.txt')).writeAsStringSync('one');
    await waitForEvent('no event inside a new folder');
  });

  test('sees staging in the repository above a subfolder chat', () async {
    await _git(tempDir.path, const <String>['init', '-b', 'main']);
    final chat = Directory(p.join(tempDir.path, 'app'))..createSync();
    File(p.join(chat.path, 'a.txt')).writeAsStringSync('one');

    watcher.watchChat('c4', chat.path);
    await settle();
    await _git(tempDir.path, const <String>['add', '-A']);
    await waitForEvent('no event for the index of the parent repository');
  });

  test('sees nested folders after a later git init', () async {
    final nested = Directory(p.join(tempDir.path, 'lib'))..createSync();
    watcher.watchChat('c5', tempDir.path);
    await settle();
    await _git(tempDir.path, const <String>['init', '-b', 'main']);
    await waitForEvent('no event for git init');
    await settle();
    File(p.join(nested.path, 'a.txt')).writeAsStringSync('one');
    await waitForEvent('no event in a nested folder after git init');
  });

  group('PerFolderTreeWatcher', () {
    late List<String> seen;

    File file(String path) =>
        File(p.joinAll(<String>[tempDir.path, ...path.split('/')]))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync('content');

    Future<void> start() async {
      seen = <String>[];
      var scanned = false;
      final sub = const PerFolderTreeWatcher(processRunner: IoProcessRunner())
          .watch(
            tempDir.path,
            isRelevant: (event) {
              seen.add(event.path);
              return true;
            },
          )
          .listen((_) => scanned = true);
      addTearDown(sub.cancel);
      await _waitUntil(() => scanned, 'the first scan never finished');
      await Future<void>.delayed(const Duration(milliseconds: 500));
      seen.clear();
    }

    test('skips ignored folders and nested repositories', () async {
      await _git(tempDir.path, const <String>['init', '-b', 'main']);
      File(p.join(tempDir.path, '.gitignore')).writeAsStringSync('build/\n');
      const ignored = <String>['build/x', 'app/build/x', 'app/build', 'clone'];
      for (final folder in ignored) {
        file('$folder/seed.txt');
      }
      file('app/src/seed.txt');
      await _git(p.join(tempDir.path, 'clone'), const <String>[
        'init',
        '-b',
        'main',
      ]);
      await start();

      for (final folder in ignored) {
        file('$folder/noise.txt');
      }
      final change = file('app/src/change.txt');
      await _waitUntil(
        () => seen.contains(change.path),
        'no event in a watched nested folder',
      );
      expect(seen.where((path) => path.endsWith('noise.txt')), isEmpty);
    });

    test(
      'follows a moved folder',
      () async {
        await _git(tempDir.path, const <String>['init', '-b', 'main']);
        file('old/deep/seed.txt');
        await start();

        Directory(p.join(tempDir.path, 'old'))
            .renameSync(p.join(tempDir.path, 'new'));
        await Future<void>.delayed(const Duration(seconds: 1));
        final change = file('new/deep/change.txt');
        await _waitUntil(
          () => seen.contains(change.path),
          'no event inside a moved folder',
        );
      },
      // Windows refuses to move a folder while one below it is watched.
      testOn: 'linux',
    );
  });
}
