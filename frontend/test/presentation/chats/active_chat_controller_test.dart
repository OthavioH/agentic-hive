import 'dart:async';
import 'dart:typed_data';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/chats/chat_providers.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_attachment_drafts.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/active_chat_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_chat_repository.dart';

void main() {
  final now = DateTime.utc(2026, 12, 7, 10);

  ChatDetail makeDetail({
    String id = 'c1',
    bool folderMissing = false,
    List<ChatTurn> turns = const <ChatTurn>[],
    List<ChatBlock> blocks = const <ChatBlock>[],
  }) {
    return ChatDetail(
      chat: Chat(
        id: id,
        title: 'Active chat',
        targetKind: ChatTargetKind.scratch,
        targetPath: '/tmp/$id',
        harnessId: HarnessId.claudeCode,
        fullPermissions: false,
        folderMissing: folderMissing,
        createdAt: now,
        updatedAt: now,
        lastUsedAt: now,
      ),
      turns: turns,
      blocks: blocks,
      attachments: const <ChatAttachment>[],
    );
  }

  group('ActiveChatController', () {
    test('reports presence true on build and false on dispose', () async {
      final repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{'c1': makeDetail()},
      );
      final container = ProviderContainer.test(
        overrides: [chatRepositoryProvider.overrideWithValue(repo)],
      )..listen(activeChatControllerProvider('c1'), (_, _) {});

      await container.read(activeChatControllerProvider('c1').future);
      expect(repo.viewedCalls, <({String chatId, bool viewed})>[
        (chatId: 'c1', viewed: true),
      ]);

      container.dispose();
      await pumpEventQueue();
      expect(repo.viewedCalls, <({String chatId, bool viewed})>[
        (chatId: 'c1', viewed: true),
        (chatId: 'c1', viewed: false),
      ]);
    });

    test(
      'streaming deltas build agent message and selectorsLocked tracks active',
      () async {
        final repo = FakeChatRepository(
          initialDetails: <String, ChatDetail>{'c1': makeDetail()},
        );
        final container = ProviderContainer.test(
          overrides: [chatRepositoryProvider.overrideWithValue(repo)],
        )..listen(activeChatControllerProvider('c1'), (_, _) {});

        await container.read(activeChatControllerProvider('c1').future);
        expect(
          container
              .read(activeChatControllerProvider('c1'))
              .requireValue
              .selectorsLocked,
          isFalse,
        );

        repo.eventsController.add(
          ChatEventPayload.turnStarted(
            chatId: 'c1',
            turn: ChatTurn(
              id: 't1',
              chatId: 'c1',
              sequence: 1,
              status: ChatTurnStatus.running,
              startedAt: now,
            ),
          ),
        );
        repo.eventsController.add(
          ChatEventPayload.blockUpserted(
            chatId: 'c1',
            block: ChatBlock.agentMessage(
              id: 'b1',
              sequence: 1,
              createdAt: now,
              turnId: 't1',
              markdown: 'Hello',
            ),
          ),
        );
        repo.eventsController.add(
          const ChatEventPayload.markdownDelta(
            chatId: 'c1',
            turnId: 't1',
            blockId: 'b1',
            text: ' world',
          ),
        );
        await pumpEventQueue();

        final active = container
            .read(activeChatControllerProvider('c1'))
            .requireValue;
        expect(active.selectorsLocked, isTrue);
        expect(
          (active.detail.blocks.single as ChatBlockAgentMessage).markdown,
          'Hello world',
        );

        repo.eventsController.add(
          ChatEventPayload.turnFinished(
            chatId: 'c1',
            turn: ChatTurn(
              id: 't1',
              chatId: 'c1',
              sequence: 1,
              status: ChatTurnStatus.completed,
              startedAt: now,
              finishedAt: now,
            ),
          ),
        );
        await pumpEventQueue();

        expect(
          container
              .read(activeChatControllerProvider('c1'))
              .requireValue
              .selectorsLocked,
          isFalse,
        );
      },
    );

    test(
      'send ignores blank text and refetches on 409 chatFolderMissing',
      () async {
        final repo = FakeChatRepository(
          initialDetails: <String, ChatDetail>{'c1': makeDetail()},
        );
        final container = ProviderContainer.test(
          overrides: [chatRepositoryProvider.overrideWithValue(repo)],
        )..listen(activeChatControllerProvider('c1'), (_, _) {});

        await container.read(activeChatControllerProvider('c1').future);
        final notifier = container.read(
          activeChatControllerProvider('c1').notifier,
        );

        await notifier.send('   ');
        expect(repo.sendCalls, isEmpty);

        repo.sendResult = const FailureResult<ChatTurn>(
          BackendFailure(
            'Folder missing',
            code: ApiErrorCode.chatFolderMissing,
            statusCode: 409,
          ),
        );
        repo.details['c1'] = makeDetail(folderMissing: true);

        await notifier.send('Hello');
        await pumpEventQueue();

        final state = container
            .read(activeChatControllerProvider('c1'))
            .requireValue;
        expect(state.readOnly, isTrue);
        expect(repo.getChatCalls.length, greaterThanOrEqualTo(2));
      },
    );

    test('stop toggles isStopping while in flight', () async {
      final completer = Completer<Result<ChatTurn>>();
      final repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{'c1': makeDetail()},
      )..stopCompleter = completer;

      final container = ProviderContainer.test(
        overrides: [chatRepositoryProvider.overrideWithValue(repo)],
      )..listen(activeChatControllerProvider('c1'), (_, _) {});

      await container.read(activeChatControllerProvider('c1').future);
      final stopFuture = container
          .read(activeChatControllerProvider('c1').notifier)
          .stop();

      expect(
        container
            .read(activeChatControllerProvider('c1'))
            .requireValue
            .isStopping,
        isTrue,
      );

      completer.complete(
        Success<ChatTurn>(
          ChatTurn(
            id: 't1',
            chatId: 'c1',
            sequence: 1,
            status: ChatTurnStatus.cancelled,
            startedAt: now,
          ),
        ),
      );
      await stopFuture;

      expect(
        container
            .read(activeChatControllerProvider('c1'))
            .requireValue
            .isStopping,
        isFalse,
      );
    });

    test(
      'permission and question pending maps add and remove on events',
      () async {
        final repo = FakeChatRepository(
          initialDetails: <String, ChatDetail>{'c1': makeDetail()},
        );
        final container = ProviderContainer.test(
          overrides: [chatRepositoryProvider.overrideWithValue(repo)],
        )..listen(activeChatControllerProvider('c1'), (_, _) {});

        await container.read(activeChatControllerProvider('c1').future);

        repo.eventsController.add(
          const ChatEventPayload.permissionRequested(
            chatId: 'c1',
            turnId: 't1',
            requestId: 'p1',
            toolTitle: 'Edit file',
            options: <ChatPermissionOption>[
              ChatPermissionOption(
                optionId: 'allow',
                name: 'Allow',
                kind: 'allow_once',
              ),
            ],
          ),
        );
        repo.eventsController.add(
          const ChatEventPayload.questionRequested(
            chatId: 'c1',
            turnId: 't1',
            questionId: 'q1',
            questions: <Question>[Question(question: 'Proceed?')],
          ),
        );
        await pumpEventQueue();

        var state = container
            .read(activeChatControllerProvider('c1'))
            .requireValue;
        expect(state.pendingPermissions.keys, contains('p1'));
        expect(state.pendingQuestions.keys, contains('q1'));

        repo.eventsController.add(
          const ChatEventPayload.permissionResolved(
            chatId: 'c1',
            requestId: 'p1',
          ),
        );
        repo.eventsController.add(
          const ChatEventPayload.questionResolved(
            chatId: 'c1',
            questionId: 'q1',
          ),
        );
        await pumpEventQueue();

        state = container.read(activeChatControllerProvider('c1')).requireValue;
        expect(state.pendingPermissions, isEmpty);
        expect(state.pendingQuestions, isEmpty);
      },
    );

    test('send forwards attachment payloads even when text is empty', () async {
      final repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{'c1': makeDetail()},
      );
      addTearDown(repo.dispose);

      final container = ProviderContainer(
        overrides: [chatRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      await container.read(activeChatControllerProvider('c1').future);
      await container
          .read(activeChatControllerProvider('c1').notifier)
          .send(
            '',
            attachments: <ChatAttachmentDraft>[
              ChatAttachmentDraft(
                fileName: 'note.txt',
                mimeType: 'text/plain',
                bytes: Uint8List.fromList(<int>[104, 105]),
              ),
            ],
          );

      expect(repo.sendCalls, hasLength(1));
      expect(repo.sendCalls.single.text, '');
      expect(repo.sendAttachmentsCalls.single, const <ChatAttachmentPayload>[
        ChatAttachmentPayload(
          fileName: 'note.txt',
          mimeType: 'text/plain',
          data: 'aGk=',
        ),
      ]);
    });

    test('selectorsLocked is true while isSending is true', () async {
      final completer = Completer<Result<ChatTurn>>();
      final repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{'c1': makeDetail()},
      )..sendCompleter = completer;
      addTearDown(repo.dispose);
      final container = ProviderContainer.test(
        overrides: [chatRepositoryProvider.overrideWithValue(repo)],
      )..listen(activeChatControllerProvider('c1'), (_, _) {});

      await container.read(activeChatControllerProvider('c1').future);
      final notifier = container.read(
        activeChatControllerProvider('c1').notifier,
      );

      final sendFuture = notifier.send('Hello');
      final during = container
          .read(activeChatControllerProvider('c1'))
          .requireValue;
      expect(during.isSending, isTrue);
      expect(during.selectorsLocked, isTrue);

      completer.complete(
        Success<ChatTurn>(
          ChatTurn(
            id: 't1',
            chatId: 'c1',
            sequence: 1,
            status: ChatTurnStatus.running,
            startedAt: now,
          ),
        ),
      );
      await sendFuture;
    });

    test(
      'updateSettings sets sendError on failure and clears on success',
      () async {
        final detail = makeDetail();
        final repo = FakeChatRepository(
          initialChats: <Chat>[detail.chat],
          initialDetails: <String, ChatDetail>{'c1': detail},
        );
        addTearDown(repo.dispose);
        final container = ProviderContainer.test(
          overrides: [chatRepositoryProvider.overrideWithValue(repo)],
        )..listen(activeChatControllerProvider('c1'), (_, _) {});

        await container.read(activeChatControllerProvider('c1').future);
        final notifier = container.read(
          activeChatControllerProvider('c1').notifier,
        );

        const err = ConflictFailure(
          'Cannot change chat settings while a turn is running.',
        );
        repo.updateSettingsResult = const FailureResult<Chat>(err);
        final failRes = await notifier.updateSettings(
          const UpdateChatSettingsRequest(
            harnessId: HarnessId.codex,
            fullPermissions: false,
          ),
        );
        expect(failRes.isFailure, isTrue);
        expect(
          container
              .read(activeChatControllerProvider('c1'))
              .requireValue
              .sendError,
          err,
        );

        repo.updateSettingsResult = null;
        final okRes = await notifier.updateSettings(
          const UpdateChatSettingsRequest(
            harnessId: HarnessId.codex,
            fullPermissions: false,
          ),
        );
        expect(okRes.isSuccess, isTrue);
        final state = container
            .read(activeChatControllerProvider('c1'))
            .requireValue;
        expect(state.sendError, isNull);
        expect(state.detail.chat.harnessId, HarnessId.codex);
      },
    );

    test(
      'blockUpserted divider event inserts divider in sequence order',
      () async {
        final repo = FakeChatRepository(
          initialDetails: <String, ChatDetail>{
            'c1': makeDetail(
              turns: <ChatTurn>[
                ChatTurn(
                  id: 't1',
                  chatId: 'c1',
                  sequence: 1,
                  status: ChatTurnStatus.completed,
                  startedAt: now,
                ),
              ],
              blocks: <ChatBlock>[
                ChatBlock.userMessage(
                  id: 'b1',
                  sequence: 1,
                  createdAt: now,
                  turnId: 't1',
                  text: 'Hi',
                ),
                ChatBlock.userMessage(
                  id: 'b3',
                  sequence: 3,
                  createdAt: now,
                  turnId: 't2',
                  text: 'Next',
                ),
              ],
            ),
          },
        );
        addTearDown(repo.dispose);
        final container = ProviderContainer.test(
          overrides: [chatRepositoryProvider.overrideWithValue(repo)],
        )..listen(activeChatControllerProvider('c1'), (_, _) {});

        await container.read(activeChatControllerProvider('c1').future);
        final divider = ChatBlock.divider(
          id: 'd2',
          sequence: 2,
          createdAt: now,
          kind: ChatDividerKind.sessionRestored,
        );
        repo.eventsController.add(
          ChatEventPayload.blockUpserted(chatId: 'c1', block: divider),
        );
        await pumpEventQueue();

        final blocks = container
            .read(activeChatControllerProvider('c1'))
            .requireValue
            .detail
            .blocks;
        expect(blocks.map((b) => b.id), ['b1', 'd2', 'b3']);
      },
    );
  });
}
