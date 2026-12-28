import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_edit_review.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_repository.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_review_reader.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_review_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_review_watcher.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('chatEditSummary relative keys', () {
    final windows = p.Context(style: p.Style.windows);
    const root = r'C:\Users\x\repo';

    test('mixed slash paths inside a Windows root become relative', () {
      final summary = chatEditSummary(
        <ChatBlock>[
          _toolCall('b', 1, <ChatFileDiff>[
            const ChatFileDiff(path: 'C:/Users/x/repo/calc.py', newText: 'a\n'),
            const ChatFileDiff(
              path: r'C:\Users\x\repo\lib\a.py',
              newText: 'a\n',
            ),
            const ChatFileDiff(path: 'D:/other/b.py', newText: 'a\n'),
          ]),
        ],
        rootDir: root,
        pathContext: windows,
      );
      expect(
        summary.files.map((f) => f.path),
        unorderedEquals(<String>['calc.py', 'lib/a.py', 'D:/other/b.py']),
      );
    });

    test('stored file URI paths like /C:/x become relative', () {
      final summary = chatEditSummary(
        <ChatBlock>[
          _toolCall('b', 1, <ChatFileDiff>[
            const ChatFileDiff(
              path: '/C:/Users/x/repo/calc.py',
              newText: 'a\n',
            ),
          ]),
        ],
        rootDir: root,
        pathContext: windows,
      );
      expect(summary.files.map((f) => f.path), <String>['calc.py']);
    });
  });

  group('validateReviewRelativePath', () {
    test(
      'accepts normal, spaced, unicode, and leading-dash relative paths',
      () {
        expect(validateReviewRelativePath('lib/main.dart'), isNull);
        expect(
          validateReviewRelativePath('dir with spaces/file (1).txt'),
          isNull,
        );
        expect(validateReviewRelativePath('docs/café.md'), isNull);
        expect(validateReviewRelativePath('-flag.txt'), isNull);
      },
    );

    test(
      'rejects empty, absolute, drive-letter, traversal, and control chars',
      () {
        expect(validateReviewRelativePath(''), isNotNull);
        expect(validateReviewRelativePath('/etc/passwd'), isNotNull);
        expect(validateReviewRelativePath(r'\windows\system32'), isNotNull);
        expect(validateReviewRelativePath('C:/secret.txt'), isNotNull);
        expect(validateReviewRelativePath('../secret.txt'), isNotNull);
        expect(validateReviewRelativePath('lib/../secret.txt'), isNotNull);
        expect(validateReviewRelativePath('lib/..'), isNotNull);
        expect(validateReviewRelativePath('lib/a\x00b.dart'), isNotNull);
        expect(validateReviewRelativePath('lib/a\nb.dart'), isNotNull);
        expect(validateReviewRelativePath('lib/a\rb.dart'), isNotNull);
      },
    );
  });

  group('ChatReviewService', () {
    late Directory tempDir;
    late _FakeChatRepo chats;
    late _FakeReader reader;
    late _FakeWatcher watcher;
    late ChatReviewService service;
    final now = DateTime.utc(2026, 12, 27, 12);

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('chat_review_svc_');
      chats = _FakeChatRepo();
      reader = _FakeReader();
      watcher = _FakeWatcher();
      service = ChatReviewService(
        chats: chats,
        reader: reader,
        watcher: watcher,
      );
      chats.items['c1'] = Chat(
        id: 'c1',
        title: 'Test',
        targetKind: ChatTargetKind.scratch,
        targetPath: tempDir.path,
        harnessId: HarnessId.claudeCode,
        fullPermissions: false,
        createdAt: now,
        updatedAt: now,
        lastUsedAt: now,
      );
    });

    tearDown(() async {
      await watcher.close();
      if (tempDir.existsSync()) await tempDir.delete(recursive: true);
    });

    test(
      'returns NotFoundFailure for unknown chatId without calling reader',
      () async {
        final res = await service.getSummary('missing');
        expect(res, isA<FailureResult<ChatReviewSummary>>());
        expect(
          (res as FailureResult<ChatReviewSummary>).failure,
          isA<NotFoundFailure>(),
        );
        expect(reader.summarizeCalls, isEmpty);
        expect(watcher.watched, isEmpty);
      },
    );

    test('derives folder strictly from chatId and starts watching', () async {
      final res = await service.getSummary('c1');
      expect(res.isSuccess, isTrue);
      expect(reader.summarizeCalls, <String>[tempDir.path]);
      expect(watcher.watched['c1'], tempDir.path);
    });

    test(
      'stops watching and returns folderMissing when folder is gone',
      () async {
        await tempDir.delete(recursive: true);
        final res = await service.getSummary('c1');
        expect(res.isSuccess, isTrue);
        expect(res.valueOrNull!.folderMissing, isTrue);
        expect(watcher.stopped, contains('c1'));
        expect(reader.summarizeCalls, isEmpty);
      },
    );

    test('rejects invalid path and oldPath before touching reader', () async {
      final badPath = await service.getFileDiff('c1', path: '../escape.txt');
      expect(badPath.isFailure, isTrue);
      expect(
        (badPath as FailureResult<ChatReviewFileDiff>).failure,
        isA<ValidationFailure>(),
      );

      final badOld = await service.getFileDiff(
        'c1',
        path: 'a.dart',
        oldPath: '/abs/old.dart',
      );
      expect(badOld.isFailure, isTrue);
      expect(
        (badOld as FailureResult<ChatReviewFileDiff>).failure,
        isA<ValidationFailure>(),
      );
      expect(reader.diffCalls, isEmpty);
    });

    test(
      'whole branch goes to the reader, with the folder from chatId',
      () async {
        final res = await service.getSummary(
          'c1',
          source: ChatReviewSource.branch,
        );
        expect(res.valueOrNull!.source, ChatReviewSource.branch);
        expect(reader.summarizeCalls, <String>[tempDir.path]);
      },
    );

    test('this chat is built from reported diffs without the folder', () async {
      await tempDir.delete(recursive: true);
      chats.blocks.addAll(<ChatBlock>[
        _toolCall('b1', 1, <ChatFileDiff>[
          const ChatFileDiff(path: 'lib/new.dart', newText: 'a\nb\n'),
        ]),
        _toolCall('b2', 2, <ChatFileDiff>[
          const ChatFileDiff(
            path: 'lib/new.dart',
            oldText: 'a\nb\n',
            newText: 'a\nc\n',
          ),
        ]),
      ]);

      final summary = (await service.getSummary(
        'c1',
        source: ChatReviewSource.thisChat,
      )).valueOrNull!;
      expect(summary.source, ChatReviewSource.thisChat);
      expect(summary.files.single.status, ChatReviewFileStatus.added);
      // First edit adds two lines, the second replaces "b" with "c".
      expect(summary.totalAddedLines, 3);
      expect(summary.totalRemovedLines, 1);
      expect(reader.summarizeCalls, isEmpty);
      expect(watcher.watched, isEmpty);

      final diff = (await service.getFileDiff(
        'c1',
        path: 'lib/new.dart',
        source: ChatReviewSource.thisChat,
      )).valueOrNull!;
      expect(diff.unifiedDiff, '+a\n+b\n-b\n+c\n');
      expect(reader.diffCalls, isEmpty);
    });

    test(
      'This chat keys diffs inside the chat folder relative to it',
      () async {
        final inside = p.join(tempDir.path, 'lib', 'calc.py');
        final outside = '${p.dirname(tempDir.path)}/elsewhere/x.py';
        chats.blocks.addAll(<ChatBlock>[
          _toolCall('b1', 1, <ChatFileDiff>[
            ChatFileDiff(path: inside, newText: 'x\n'),
            ChatFileDiff(path: outside, newText: 'y\n'),
          ]),
        ]);

        final summary = (await service.getSummary(
          'c1',
          source: ChatReviewSource.thisChat,
        )).valueOrNull!;
        expect(
          summary.files.map((f) => f.path),
          unorderedEquals(<String>['lib/calc.py', outside]),
        );

        final diff = (await service.getFileDiff(
          'c1',
          path: 'lib/calc.py',
          source: ChatReviewSource.thisChat,
        )).valueOrNull!;
        expect(diff.unifiedDiff, '+x\n');
      },
    );

    test(
      'getFileContent rejects invalid/traversal paths before touching reader',
      () async {
        for (final bad in <String>[
          '',
          '.',
          './',
          '../secret.txt',
          'lib/../../secret.txt',
          '/etc/passwd',
          r'\windows\win.ini',
          'C:/secret.txt',
          'lib/a\x00b.dart',
        ]) {
          final res = await service.getFileContent('c1', path: bad);
          expect(res.isFailure, isTrue, reason: bad);
          expect(
            (res as FailureResult<ChatReviewFileContent>).failure,
            isA<ValidationFailure>(),
            reason: bad,
          );
        }
        expect(reader.fileCalls, isEmpty);
      },
    );

    test(
      'getFileContent normalizes relative paths and checks folder existence',
      () async {
        final ok = await service.getFileContent('c1', path: r'./lib\main.dart');
        expect(ok.isSuccess, isTrue);
        expect(reader.fileCalls, hasLength(1));
        expect(reader.fileCalls.single.path, 'lib/main.dart');

        final missingChat = await service.getFileContent(
          'nope',
          path: 'lib/main.dart',
        );
        expect(
          (missingChat as FailureResult<ChatReviewFileContent>).failure,
          isA<NotFoundFailure>(),
        );

        await tempDir.delete(recursive: true);
        final gone = await service.getFileContent('c1', path: 'lib/main.dart');
        expect(
          (gone as FailureResult<ChatReviewFileContent>).failure,
          isA<ChatFolderMissingFailure>(),
        );
      },
    );
  });
}

final class _FakeChatRepo implements ChatRepository {
  final Map<String, Chat> items = <String, Chat>{};
  final List<ChatBlock> blocks = <ChatBlock>[];

  @override
  Future<Result<ChatDetail>> getDetail(String id) async {
    final chat = items[id];
    if (chat == null) {
      return FailureResult<ChatDetail>(
        NotFoundFailure('Chat "$id" not found.'),
      );
    }
    return Success<ChatDetail>(
      ChatDetail(
        chat: chat,
        turns: const [],
        blocks: blocks,
        attachments: const [],
      ),
    );
  }

  @override
  Future<Result<Chat>> getById(String id) async {
    final chat = items[id];
    if (chat == null) {
      return FailureResult<Chat>(NotFoundFailure('Chat "$id" not found.'));
    }
    return Success<Chat>(chat);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ChatBlock _toolCall(String id, int sequence, List<ChatFileDiff> diffs) =>
    ChatBlock.toolCall(
      id: id,
      sequence: sequence,
      createdAt: DateTime.utc(2026, 12, 27, 12),
      toolCallId: 'tc-$id',
      title: 'Edit',
      diffs: diffs,
    );

final class _FakeReader implements ChatReviewReader {
  final List<String> summarizeCalls = <String>[];
  final List<({String folder, String path, String? oldPath})> diffCalls =
      <({String folder, String path, String? oldPath})>[];
  final List<({String folder, String path})> fileCalls =
      <({String folder, String path})>[];

  @override
  Future<Result<ChatReviewSummary>> summarize(
    String folderPath, {
    ChatReviewSource source = ChatReviewSource.uncommitted,
  }) async {
    summarizeCalls.add(folderPath);
    return Success<ChatReviewSummary>(
      ChatReviewSummary(
        gitAvailable: true,
        isGitRepo: true,
        hasCommits: true,
        folderMissing: false,
        source: source,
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
    diffCalls.add((folder: folderPath, path: path, oldPath: oldPath));
    return Success<ChatReviewFileDiff>(
      ChatReviewFileDiff(
        path: path,
        oldPath: oldPath,
        status: ChatReviewFileStatus.modified,
        isBinary: false,
      ),
    );
  }

  @override
  Future<Result<ChatReviewFileContent>> readFileContent(
    String folderPath, {
    required String path,
  }) async {
    fileCalls.add((folder: folderPath, path: path));
    return Success<ChatReviewFileContent>(
      ChatReviewFileContent(
        path: path,
        isBinary: false,
        content: 'hello\n',
        lineCount: 1,
        sizeBytes: 6,
      ),
    );
  }
}

final class _FakeWatcher implements ChatReviewWatcher {
  final Map<String, String> watched = <String, String>{};
  final List<String> stopped = <String>[];

  @override
  Stream<ChatEventPayload> get events => const Stream<ChatEventPayload>.empty();

  @override
  void watchChat(String chatId, String targetPath) =>
      watched[chatId] = targetPath;

  @override
  void stopChat(String chatId) {
    watched.remove(chatId);
    stopped.add(chatId);
  }

  @override
  Future<void> close() async {}
}
