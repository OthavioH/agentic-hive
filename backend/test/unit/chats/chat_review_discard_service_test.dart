import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/chats/folder_operation_queue.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_folder_activity_checker.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_folder_store.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_repository.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_review_discard_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_review_discarder.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  group('ChatReviewDiscardService', () {
    final now = DateTime.utc(2026, 12, 28, 12);
    late Directory tempDir;
    late _FakeChatRepo chats;
    late _FakeActivity activity;
    late _FakeDiscarder discarder;
    late ChatReviewDiscardService service;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('discard_svc_');
      chats = _FakeChatRepo()
        ..items['c1'] = Chat(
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
      activity = _FakeActivity();
      discarder = _FakeDiscarder();
      service = ChatReviewDiscardService(
        chats: chats,
        folders: _FakeFolders(tempDir.path),
        activity: activity,
        discarder: discarder,
        queue: FolderOperationQueue(),
      );
    });

    tearDown(() async {
      if (tempDir.existsSync()) await tempDir.delete(recursive: true);
    });

    test('refuses to discard or undo while a turn or run is active', () async {
      activity.reason =
          'Cannot modify files while a turn is active in this chat.';

      final discard = await service.discard(
        'c1',
        const DiscardChatReviewFileRequest(path: 'a.txt'),
      );
      expect(discard, isA<FailureResult<ChatReviewDiscardResult>>());
      expect(
        (discard as FailureResult<ChatReviewDiscardResult>).failure,
        isA<ConflictFailure>(),
      );

      final undo = await service.undo(
        'c1',
        UndoChatReviewDiscardRequest(undoId: 'a' * 32),
      );
      expect(undo, isA<FailureResult<ChatReviewUndoResult>>());
      expect(discarder.calls, isEmpty);
    });

    test('discards in the chat folder when the folder is idle', () async {
      final discard = await service.discard(
        'c1',
        const DiscardChatReviewFileRequest(path: 'a.txt'),
      );
      expect(discard.isSuccess, isTrue);
      expect(discarder.calls, <String>['discard:${tempDir.path}:a.txt']);
    });
  });
}

final class _FakeChatRepo implements ChatRepository {
  final Map<String, Chat> items = <String, Chat>{};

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

final class _FakeFolders implements ChatFolderStore {
  new(this._root);

  final String _root;

  @override
  String reviewUndoDir(String chatId) => '$_root-undo';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeActivity implements ChatFolderActivityChecker {
  String? reason;

  @override
  Future<Result<String?>> activeWorkReason(Chat chat) async =>
      Success<String?>(reason);
}

final class _FakeDiscarder implements ChatReviewDiscarder {
  final List<String> calls = <String>[];

  @override
  Future<Result<ChatReviewDiscardResult>> discardFile(
    String folderPath, {
    required String undoRootDir,
    required String path,
    String? oldPath,
  }) async {
    calls.add('discard:$folderPath:$path');
    return Success<ChatReviewDiscardResult>(
      ChatReviewDiscardResult(
        undoId: 'a' * 32,
        path: path,
        status: ChatReviewFileStatus.modified,
      ),
    );
  }

  @override
  Future<Result<ChatReviewUndoResult>> undoDiscard(
    String folderPath, {
    required String undoRootDir,
    required String undoId,
  }) async {
    calls.add('undo:$folderPath:$undoId');
    return const Success<ChatReviewUndoResult>(
      ChatReviewUndoResult(path: 'a.txt'),
    );
  }
}
