import 'package:agentic_hive_frontend/domain/chats/chat_review_tree.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const files = <ChatReviewFile>[
    ChatReviewFile(
      path: 'README.md',
      status: ChatReviewFileStatus.modified,
      addedLines: 2,
      removedLines: 1,
    ),
    ChatReviewFile(
      path: 'lib/src/domain/a.dart',
      status: ChatReviewFileStatus.added,
      addedLines: 10,
    ),
    ChatReviewFile(
      path: 'lib/src/domain/b.dart',
      status: ChatReviewFileStatus.renamed,
      oldPath: 'lib/legacy/old_b.dart',
      addedLines: 1,
      removedLines: 1,
    ),
    ChatReviewFile(
      path: 'lib/src/api/handler.dart',
      status: ChatReviewFileStatus.deleted,
      removedLines: 5,
    ),
  ];

  test(
    'compacts single-child directory chains and counts files per folder',
    () {
      final nodes = buildChatReviewTree(files);
      expect(nodes, hasLength(7));

      final topFolder = nodes[0] as ChatReviewTreeFolder;
      expect(topFolder.label, 'lib/src');
      expect(topFolder.path, 'lib/src');
      expect(topFolder.fileCount, 3);
      expect(topFolder.depth, 0);

      final apiFolder = nodes[1] as ChatReviewTreeFolder;
      expect(apiFolder.label, 'api');
      expect(apiFolder.fileCount, 1);
      expect(apiFolder.depth, 1);

      final handlerFile = nodes[2] as ChatReviewTreeFile;
      expect(handlerFile.name, 'handler.dart');
      expect(handlerFile.depth, 2);

      final domainFolder = nodes[3] as ChatReviewTreeFolder;
      expect(domainFolder.label, 'domain');
      expect(domainFolder.fileCount, 2);

      final rootFile = nodes[6] as ChatReviewTreeFile;
      expect(rootFile.name, 'README.md');
      expect(rootFile.depth, 0);
    },
  );

  test('hides children of collapsed dirs until searching', () {
    final collapsed = buildChatReviewTree(
      files,
      collapsedDirs: const <String>{'lib/src/domain'},
    );
    expect(
      collapsed.whereType<ChatReviewTreeFile>().map((f) => f.name),
      <String>['handler.dart', 'README.md'],
    );

    final searched = buildChatReviewTree(
      files,
      query: 'old_b',
      collapsedDirs: const <String>{'lib/src', 'lib/src/domain'},
    );
    expect(
      searched.whereType<ChatReviewTreeFile>().map((f) => f.name),
      <String>['b.dart'],
    );
    expect(countFilteredReviewFiles(files, 'old_b'), 1);
    expect(countFilteredReviewFiles(files, 'missing'), 0);
  });
}
