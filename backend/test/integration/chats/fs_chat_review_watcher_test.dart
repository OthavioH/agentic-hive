import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_backend/src/data/chats/fs_chat_review_watcher.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory tempDir;
  late FsChatReviewWatcher watcher;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('fs_review_watcher_');
    watcher = FsChatReviewWatcher(
      debounceDuration: const Duration(milliseconds: 50),
      idleTimeout: const Duration(seconds: 5),
    );
  });

  tearDown(() async {
    await watcher.close();
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  test(
    'emits debounced reviewChanged on file edits and stops cleanly',
    () async {
      final events = <ChatEventPayload>[];
      final sub = watcher.events.listen(events.add);
      addTearDown(sub.cancel);

      watcher.watchChat('c1', tempDir.path);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final file = File(p.join(tempDir.path, 'hello.txt'));
      await file.writeAsString('one');
      await file.writeAsString('two');
      await file.writeAsString('three');

      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(events, isNotEmpty);
      expect(events.first, const ChatEventPayload.reviewChanged(chatId: 'c1'));

      final countBeforeStop = events.length;
      watcher.stopChat('c1');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await file.writeAsString('four');
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(events.length, countBeforeStop);
    },
  );

  test('ignores .git/index.lock and .git/objects noise', () async {
    final gitObjects = Directory(p.join(tempDir.path, '.git', 'objects', 'ab'))
      ..createSync(recursive: true);
    final events = <ChatEventPayload>[];
    final sub = watcher.events.listen(events.add);
    addTearDown(sub.cancel);

    watcher.watchChat('c2', tempDir.path);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    await File(p.join(tempDir.path, '.git', 'index.lock')).writeAsString('');
    await File(p.join(gitObjects.path, 'cdef01')).writeAsBytes(<int>[1, 2, 3]);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(events, isEmpty);
  });
}
