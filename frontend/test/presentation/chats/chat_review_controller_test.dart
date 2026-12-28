import 'dart:async';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/chats/chat_providers.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_review_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_repository.dart';

void main() {
  const fileA = ChatReviewFile(
    path: 'a.dart',
    status: ChatReviewFileStatus.modified,
    addedLines: 2,
    removedLines: 1,
  );
  const fileB = ChatReviewFile(
    path: 'b.dart',
    status: ChatReviewFileStatus.untracked,
    addedLines: 4,
  );
  const diffA = ChatReviewFileDiff(
    path: 'a.dart',
    status: ChatReviewFileStatus.modified,
    isBinary: false,
    unifiedDiff: '@@ -1,1 +1,2 @@\n-old\n+new\n+more\n',
    addedLines: 2,
    removedLines: 1,
  );
  const diffB = ChatReviewFileDiff(
    path: 'b.dart',
    status: ChatReviewFileStatus.untracked,
    isBinary: false,
    unifiedDiff: '@@ -0,0 +1,4 @@\n+1\n+2\n+3\n+4\n',
    addedLines: 4,
  );

  test('opens, auto-selects first file, loads diff, and closes', () async {
    final repo = FakeChatRepository()
      ..reviewByChat['c1'] = const ChatReviewSummary(
        gitAvailable: true,
        isGitRepo: true,
        hasCommits: true,
        folderMissing: false,
        branch: 'main',
        files: <ChatReviewFile>[fileA, fileB],
        totalAddedLines: 6,
        totalRemovedLines: 1,
        totalFileCount: 2,
      )
      ..reviewDiffs['c1:a.dart'] = diffA
      ..reviewDiffs['c1:b.dart'] = diffB;
    addTearDown(repo.dispose);

    final container = ProviderContainer.test(
      overrides: [chatRepositoryProvider.overrideWithValue(repo)],
    );
    final provider = chatReviewControllerProvider('c1');
    final sub = container.listen(provider, (_, _) {});
    addTearDown(sub.close);
    final notifier = container.read(provider.notifier);

    expect(container.read(provider).isOpen, isFalse);

    await notifier.open();
    final opened = container.read(provider);
    expect(opened.isOpen, isTrue);
    expect(opened.selectedPath, 'a.dart');
    expect(opened.diff?.unifiedDiff, contains('+new'));

    await notifier.selectFile(fileB);
    expect(container.read(provider).selectedPath, 'b.dart');
    expect(container.read(provider).diff?.unifiedDiff, contains('+4'));

    notifier.close();
    expect(container.read(provider).isOpen, isFalse);
  });

  test('live reviewChanged event refreshes only while open', () async {
    final repo = FakeChatRepository()
      ..reviewByChat['c1'] = const ChatReviewSummary(
        gitAvailable: true,
        isGitRepo: true,
        hasCommits: true,
        folderMissing: false,
        files: <ChatReviewFile>[fileA],
        totalAddedLines: 2,
        totalRemovedLines: 1,
        totalFileCount: 1,
      )
      ..reviewDiffs['c1:a.dart'] = diffA;
    addTearDown(repo.dispose);

    final container = ProviderContainer.test(
      overrides: [chatRepositoryProvider.overrideWithValue(repo)],
    );
    final provider = chatReviewControllerProvider('c1');
    final sub = container.listen(provider, (_, _) {});
    addTearDown(sub.close);
    final notifier = container.read(provider.notifier);

    // Closed: ignore events.
    repo.eventsController.add(
      const ChatEventPayload.reviewChanged(chatId: 'c1'),
    );
    await Future<void>.delayed(Duration.zero);
    expect(repo.getReviewCalls, isEmpty);

    await notifier.open();
    expect(repo.getReviewCalls, hasLength(1));

    // Event for another chat is ignored.
    repo.eventsController.add(
      const ChatEventPayload.reviewChanged(chatId: 'c2'),
    );
    await Future<void>.delayed(Duration.zero);
    expect(repo.getReviewCalls, hasLength(1));

    // Event for this chat refreshes while open.
    repo.eventsController.add(
      const ChatEventPayload.reviewChanged(chatId: 'c1'),
    );
    await pumpEventQueue();
    expect(repo.getReviewCalls, hasLength(2));
  });

  test(
    'ignores stale diff responses when user switches files rapidly',
    () async {
      final slowDiffA = Completer<Result<ChatReviewFileDiff>>();
      final repo = FakeChatRepository()
        ..reviewByChat['c1'] = const ChatReviewSummary(
          gitAvailable: true,
          isGitRepo: true,
          hasCommits: true,
          folderMissing: false,
          files: <ChatReviewFile>[fileA, fileB],
          totalAddedLines: 6,
          totalRemovedLines: 1,
          totalFileCount: 2,
        )
        ..reviewDiffs['c1:b.dart'] = diffB
        ..reviewDiffCompleter = slowDiffA;
      addTearDown(repo.dispose);

      final container = ProviderContainer.test(
        overrides: [chatRepositoryProvider.overrideWithValue(repo)],
      );
      final provider = chatReviewControllerProvider('c1');
      final sub = container.listen(provider, (_, _) {});
      addTearDown(sub.close);
      final notifier = container.read(provider.notifier);

      final openFuture = notifier.open();
      await Future<void>.delayed(Duration.zero);

      // Switch to file B with an immediate response.
      repo.reviewDiffCompleter = null;
      await notifier.selectFile(fileB);
      expect(container.read(provider).selectedPath, 'b.dart');
      expect(container.read(provider).diff?.path, 'b.dart');

      // Now resolve the stale file A diff; it must not overwrite B.
      slowDiffA.complete(const Success<ChatReviewFileDiff>(diffA));
      await openFuture;
      expect(container.read(provider).selectedPath, 'b.dart');
      expect(container.read(provider).diff?.path, 'b.dart');
    },
  );

  test('clamps split fractions and toggles collapsed dirs', () {
    final repo = FakeChatRepository();
    addTearDown(repo.dispose);
    final container = ProviderContainer.test(
      overrides: [chatRepositoryProvider.overrideWithValue(repo)],
    );
    final provider = chatReviewControllerProvider('c1');
    final sub = container.listen(provider, (_, _) {});
    addTearDown(sub.close);
    container.read(provider.notifier)
      ..setSplitFraction(0.01)
      ..setTreeSplitFraction(0.99)
      ..toggleDir('lib/src');

    final state = container.read(provider);
    expect(state.splitFraction, 0.15);
    expect(state.treeSplitFraction, 0.75);
    expect(state.collapsedDirs, contains('lib/src'));

    container.read(provider.notifier).toggleDir('lib/src');
    expect(container.read(provider).collapsedDirs, isEmpty);
  });

  test('openFullFile opens panel, loads file content, refreshes on watcher '
      'events, and clears on closeFullFile or selectFile', () async {
    const fileA = ChatReviewFile(
      path: 'lib/a.dart',
      status: ChatReviewFileStatus.modified,
      unstaged: true,
      addedLines: 1,
    );
    const diffA = ChatReviewFileDiff(
      path: 'lib/a.dart',
      status: ChatReviewFileStatus.modified,
      isBinary: false,
      unifiedDiff: '@@ -1,1 +1,2 @@\n a\n+b\n',
      addedLines: 1,
    );
    final repo = FakeChatRepository()
      ..reviewByChat['c1'] = const ChatReviewSummary(
        gitAvailable: true,
        isGitRepo: true,
        hasCommits: true,
        folderMissing: false,
        files: <ChatReviewFile>[fileA],
        totalAddedLines: 1,
        totalFileCount: 1,
      )
      ..reviewDiffs['c1:lib/a.dart'] = diffA
      ..reviewFiles['c1:lib/a.dart'] = const ChatReviewFileContent(
        path: 'lib/a.dart',
        isBinary: false,
        content: 'a\nb\n',
        lineCount: 2,
        sizeBytes: 4,
      );
    addTearDown(repo.dispose);

    final container = ProviderContainer.test(
      overrides: [chatRepositoryProvider.overrideWithValue(repo)],
    );
    final provider = chatReviewControllerProvider('c1');
    final sub = container.listen(provider, (_, _) {});
    addTearDown(sub.close);
    final notifier = container.read(provider.notifier);

    await notifier.openFullFile('lib/a.dart', line: 2);
    await Future<void>.delayed(Duration.zero);

    final opened = container.read(provider);
    expect(opened.isOpen, isTrue);
    expect(opened.openFilePath, 'lib/a.dart');
    expect(opened.openFileLine, 2);
    expect(opened.fileContent?.content, 'a\nb\n');

    // Live filesystem change reloads the open full file too.
    repo.reviewFiles['c1:lib/a.dart'] = const ChatReviewFileContent(
      path: 'lib/a.dart',
      isBinary: false,
      content: 'a\nb\nc\n',
      lineCount: 3,
      sizeBytes: 6,
    );
    repo.eventsController.add(const ChatEventReviewChanged(chatId: 'c1'));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(provider).fileContent?.content, 'a\nb\nc\n');

    // Closing full file returns to diff view.
    notifier.closeFullFile();
    expect(container.read(provider).openFilePath, isNull);
    expect(container.read(provider).fileContent, isNull);

    // Re-opening full file then selecting a file in the tree exits full file.
    await notifier.openFullFile('lib/a.dart');
    expect(container.read(provider).openFilePath, 'lib/a.dart');
    await notifier.selectFile(fileA);
    expect(container.read(provider).openFilePath, isNull);
    expect(container.read(provider).diff?.path, 'lib/a.dart');
  });
}
