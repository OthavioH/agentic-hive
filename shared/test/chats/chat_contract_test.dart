import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 6, 12);
  final later = DateTime.utc(2026, 12, 6, 12, 5);

  group('ChatTurnStatus', () {
    test('isActive is true only for running and waiting', () {
      expect(ChatTurnStatus.running.isActive, isTrue);
      expect(ChatTurnStatus.waiting.isActive, isTrue);
      expect(ChatTurnStatus.completed.isActive, isFalse);
      expect(ChatTurnStatus.cancelled.isActive, isFalse);
      expect(ChatTurnStatus.interrupted.isActive, isFalse);
      expect(ChatTurnStatus.failed.isActive, isFalse);
    });
  });

  group('ChatTurn settings', () {
    test('round-trips all four settings through JSON', () {
      final turn = ChatTurn(
        id: 't-1',
        chatId: 'chat-1',
        sequence: 1,
        status: ChatTurnStatus.completed,
        startedAt: now,
        harnessId: HarnessId.claudeCode,
        model: 'sonnet',
        effort: 'high',
        agentId: 'agent-1',
      );
      final json = turn.toJson();
      expect(json['harnessId'], 'claude_code');
      expect(json['model'], 'sonnet');
      expect(json['effort'], 'high');
      expect(json['agentId'], 'agent-1');
      expect(ChatTurn.fromJson(json), turn);
    });

    test('omits null settings keys when partially set and round-trips', () {
      final turn = ChatTurn(
        id: 't-2',
        chatId: 'chat-1',
        sequence: 2,
        status: ChatTurnStatus.running,
        startedAt: now,
        harnessId: HarnessId.codex,
        model: 'gpt-5',
      );
      final json = turn.toJson();
      expect(json['harnessId'], 'codex');
      expect(json['model'], 'gpt-5');
      expect(json.containsKey('effort'), isFalse);
      expect(json.containsKey('agentId'), isFalse);
      expect(ChatTurn.fromJson(json), turn);
    });

    test(
      'omits all four keys when null and decodes legacy or explicit null maps',
      () {
        final turn = ChatTurn(
          id: 't-3',
          chatId: 'chat-1',
          sequence: 3,
          status: ChatTurnStatus.completed,
          startedAt: now,
        );
        final json = turn.toJson();
        expect(json.containsKey('harnessId'), isFalse);
        expect(json.containsKey('model'), isFalse);
        expect(json.containsKey('effort'), isFalse);
        expect(json.containsKey('agentId'), isFalse);

        final legacy = ChatTurn.fromJson(<String, Object?>{
          'id': 't-3',
          'chatId': 'chat-1',
          'sequence': 3,
          'status': 'completed',
          'startedAt': now.toIso8601String(),
        });
        expect(legacy, turn);

        final explicitNulls = ChatTurn.fromJson(<String, Object?>{
          'id': 't-3',
          'chatId': 'chat-1',
          'sequence': 3,
          'status': 'completed',
          'startedAt': now.toIso8601String(),
          'harnessId': null,
          'model': null,
          'effort': null,
          'agentId': null,
        });
        expect(explicitNulls, turn);
      },
    );
  });

  test('ChatBlockCompaction round-trips and omits what is not known', () {
    final block = ChatBlock.compaction(
      id: 'b-1',
      sequence: 1,
      createdAt: now,
      turnId: 't-1',
      status: ChatCompactionStatus.inProgress,
    );
    final json = block.toJson();
    expect(json['type'], 'compaction');
    expect(json['status'], 'in_progress');
    expect(json.containsKey('summary'), isFalse);
    expect(ChatBlock.fromJson(json), block);
  });

  group('ChatTargetKind & Chat', () {
    test('Chat round-trips through JSON with snake_case targetKind', () {
      final chat = Chat(
        id: 'chat-1',
        title: 'Fix bug',
        workspaceId: 'ws-1',
        targetKind: ChatTargetKind.primaryCheckout,
        targetPath: '/tmp/ws',
        harnessId: HarnessId.claudeCode,
        model: 'sonnet',
        effort: 'high',
        agentId: 'reviewer',
        fullPermissions: true,
        latestTurnStatus: ChatTurnStatus.completed,
        createdAt: now,
        updatedAt: now,
        lastUsedAt: later,
      );

      final json = chat.toJson();
      expect(json['targetKind'], 'primary_checkout');
      expect(json['latestTurnStatus'], 'completed');
      expect(json.containsKey('worktreeId'), isFalse);
      expect(Chat.fromJson(json), chat);
    });

    test('Chat defaults folderMissing to false when omitted', () {
      final chat = Chat.fromJson(<String, Object?>{
        'id': 'chat-2',
        'title': '',
        'targetKind': 'scratch',
        'targetPath': '/tmp/chats/chat-2/scratch',
        'harnessId': 'codex',
        'fullPermissions': false,
        'createdAt': now.toIso8601String(),
        'updatedAt': now.toIso8601String(),
        'lastUsedAt': now.toIso8601String(),
      });
      expect(chat.folderMissing, isFalse);
      expect(chat.workspaceId, isNull);
      expect(chat.latestTurnStatus, isNull);
    });
  });

  group('ChatBlock', () {
    test('round-trips every variant through JSON', () {
      final blocks = <ChatBlock>[
        ChatBlock.userMessage(
          id: 'b-1',
          sequence: 1,
          turnId: 't-1',
          createdAt: now,
          text: 'Hello',
          attachmentIds: const ['att-1'],
        ),
        ChatBlock.agentMessage(
          id: 'b-2',
          sequence: 2,
          turnId: 't-1',
          createdAt: now,
          markdown: '# Hi',
        ),
        ChatBlock.thought(
          id: 'b-3',
          sequence: 3,
          turnId: 't-1',
          createdAt: now,
          text: 'Thinking...',
          endedAt: now,
        ),
        ChatBlock.toolCall(
          id: 'b-4',
          sequence: 4,
          turnId: 't-1',
          createdAt: now,
          toolCallId: 'tc-1',
          title: 'Read file',
          kind: 'read',
          status: 'failed',
          toolName: 'mcp__files__read',
          mcpServer: 'files',
          mcpTool: 'read',
          parentToolCallId: 'tc-0',
          exitCode: 1,
          output: 'last lines',
          outputTruncated: true,
          input: 'text: hi',
          inputTruncated: true,
          paths: const ['a.dart'],
          diffs: const [
            ChatFileDiff(path: 'a.dart', oldText: 'old', newText: 'new'),
          ],
        ),
        ChatBlock.plan(
          id: 'b-5',
          sequence: 5,
          turnId: 't-1',
          createdAt: now,
          items: const [
            ChatPlanItem(
              content: 'Step 1',
              status: ChatPlanItemStatus.inProgress,
            ),
            ChatPlanItem(content: 'Step 2', status: ChatPlanItemStatus.pending),
            ChatPlanItem(
              content: 'Step 3',
              status: ChatPlanItemStatus.completed,
            ),
          ],
        ),
        ChatBlock.editedFiles(
          id: 'b-6',
          sequence: 6,
          turnId: 't-1',
          createdAt: now,
          paths: const [],
        ),
        ChatBlock.divider(
          id: 'b-7',
          sequence: 7,
          createdAt: now,
          kind: ChatDividerKind.harnessChanged,
          label: 'Switched to Codex',
        ),
      ];

      for (final block in blocks) {
        final json = block.toJson();
        expect(ChatBlock.fromJson(json), block);
      }

      expect(blocks[4].toJson()['items'], [
        {'content': 'Step 1', 'status': 'in_progress'},
        {'content': 'Step 2', 'status': 'pending'},
        {'content': 'Step 3', 'status': 'completed'},
      ]);
      expect(blocks[6].toJson()['kind'], 'harness_changed');
    });

    test('decodes a tool call stored before outputs were recorded', () {
      final block = ChatBlock.fromJson(<String, Object?>{
        'type': 'toolCall',
        'id': 'b-1',
        'sequence': 1,
        'createdAt': now.toIso8601String(),
        'toolCallId': 'tc-1',
        'title': 'npm test',
        'kind': 'execute',
        'status': 'completed',
        'paths': <String>[],
        'diffs': <Object?>[],
      }) as ChatBlockToolCall;

      expect(block.output, isNull);
      expect(block.outputTruncated, isFalse);
      expect((block.input, block.inputTruncated), (null, false));
      expect(block.exitCode, isNull);
    });

    test('throws FormatException on unknown type', () {
      expect(
        () => ChatBlock.fromJson(<String, Object?>{
          'type': 'unknown_block',
          'id': 'b-x',
          'sequence': 1,
          'createdAt': now.toIso8601String(),
        }),
        throwsFormatException,
      );
    });
  });

  group('ChatEventPayload', () {
    test('round-trips every variant through JSON', () {
      final turn = ChatTurn(
        id: 't-1',
        chatId: 'chat-1',
        sequence: 1,
        status: ChatTurnStatus.running,
        startedAt: now,
      );
      final finishedTurn = turn.copyWith(
        status: ChatTurnStatus.completed,
        finishedAt: later,
      );
      final events = <ChatEventPayload>[
        ChatEventPayload.turnStarted(chatId: 'chat-1', turn: turn),
        const ChatEventPayload.markdownDelta(
          chatId: 'chat-1',
          turnId: 't-1',
          blockId: 'b-2',
          text: 'delta',
        ),
        const ChatEventPayload.thinkingDelta(
          chatId: 'chat-1',
          turnId: 't-1',
          blockId: 'b-3',
          text: 'thought',
        ),
        ChatEventPayload.blockUpserted(
          chatId: 'chat-1',
          block: ChatBlock.agentMessage(
            id: 'b-2',
            sequence: 2,
            turnId: 't-1',
            createdAt: now,
            markdown: 'done',
          ),
        ),
        ChatEventPayload.turnFinished(
          chatId: 'chat-1',
          turn: finishedTurn,
          usageLimitReached: true,
        ),
        const ChatEventPayload.permissionRequested(
          chatId: 'chat-1',
          turnId: 't-1',
          requestId: 'req-1',
          toolTitle: 'Run shell',
          toolKind: 'execute',
          details: 'echo hi',
          options: [
            ChatPermissionOption(
              optionId: 'opt-1',
              name: 'Allow once',
              kind: 'allow_once',
            ),
          ],
        ),
        const ChatEventPayload.permissionResolved(
          chatId: 'chat-1',
          requestId: 'req-1',
          optionId: 'opt-1',
        ),
        const ChatEventPayload.questionRequested(
          chatId: 'chat-1',
          turnId: 't-1',
          questionId: 'q-1',
          questions: [
            Question(question: 'Proceed?', suggestions: ['Yes', 'No']),
          ],
        ),
        const ChatEventPayload.questionResolved(
          chatId: 'chat-1',
          questionId: 'q-1',
        ),
        ChatEventPayload.queueUpdated(
          chatId: 'chat-1',
          queue: ChatQueue(
            messages: [
              ChatQueuedMessage(
                id: 'm-1',
                text: 'Next',
                createdAt: now,
                attachments: [
                  ChatAttachment(
                    id: 'a-1',
                    chatId: 'chat-1',
                    fileName: 'a.txt',
                    mimeType: 'text/plain',
                    sizeBytes: 1,
                    kind: ChatAttachmentKind.document,
                    createdAt: now,
                  ),
                ],
              ),
            ],
            pauseReason: ChatQueuePauseReason.notStarted,
          ),
        ),
      ];

      for (final event in events) {
        final json = event.toJson();
        expect(ChatEventPayload.fromJson(json), event);
      }
    });

    test(
      'defaults new permissionRequested and turnFinished fields when absent',
      () {
        final legacyPermission = ChatEventPayload.fromJson(<String, Object?>{
          'type': 'permissionRequested',
          'chatId': 'chat-1',
          'turnId': 't-1',
          'requestId': 'req-1',
          'toolTitle': 'Run shell',
          'options': const [
            {'optionId': 'opt-1', 'name': 'Allow', 'kind': 'allow_once'},
          ],
        });
        expect(
          legacyPermission,
          isA<ChatEventPermissionRequested>()
              .having((e) => e.toolKind, 'toolKind', 'other')
              .having((e) => e.details, 'details', isNull),
        );

        final legacyFinished = ChatEventPayload.fromJson(<String, Object?>{
          'type': 'turnFinished',
          'chatId': 'chat-1',
          'turn': ChatTurn(
            id: 't-1',
            chatId: 'chat-1',
            sequence: 1,
            status: ChatTurnStatus.failed,
            startedAt: now,
          ).toJson(),
        });
        expect(
          legacyFinished,
          isA<ChatEventTurnFinished>().having(
            (e) => e.usageLimitReached,
            'usageLimitReached',
            isFalse,
          ),
        );
      },
    );

    test('throws FormatException on unknown type', () {
      expect(
        () => ChatEventPayload.fromJson(<String, Object?>{
          'type': 'bogus',
          'chatId': 'chat-1',
        }),
        throwsFormatException,
      );
    });
  });

  group('Chat DTOs and WS constants', () {
    test('CreateChatRequest round-trips with each RunTarget', () {
      final targets = <RunTarget>[
        const RunTarget.primary(),
        const RunTarget.worktree(worktreeId: 'wt-1'),
        const RunTarget.newWorktree(name: 'feat', branch: 'b', baseBranch: 'm'),
      ];
      for (final target in targets) {
        final req = CreateChatRequest(
          workspaceId: 'ws-1',
          target: target,
          harnessId: HarnessId.codex,
          fullPermissions: true,
        );
        expect(CreateChatRequest.fromJson(req.toJson()), req);
      }
    });

    test('ChatDetail and other DTOs round-trip', () {
      final chat = Chat(
        id: 'chat-1',
        title: 'Title',
        targetKind: ChatTargetKind.scratch,
        targetPath: '/tmp/scratch',
        harnessId: HarnessId.antigravity,
        fullPermissions: false,
        createdAt: now,
        updatedAt: now,
        lastUsedAt: now,
      );
      final turn = ChatTurn(
        id: 't-1',
        chatId: 'chat-1',
        sequence: 1,
        status: ChatTurnStatus.waiting,
        startedAt: now,
      );
      final block = ChatBlock.userMessage(
        id: 'b-1',
        sequence: 1,
        turnId: 't-1',
        createdAt: now,
        text: 'hi',
      );
      final att = ChatAttachment(
        id: 'att-1',
        chatId: 'chat-1',
        blockId: 'b-1',
        fileName: 'pic.png',
        mimeType: 'image/png',
        sizeBytes: 123,
        kind: ChatAttachmentKind.image,
        createdAt: now,
      );
      final fileAtt = ChatAttachment(
        id: 'att-2',
        chatId: 'chat-1',
        blockId: 'b-1',
        fileName: 'demo.mp4',
        mimeType: 'video/mp4',
        sizeBytes: 456,
        kind: ChatAttachmentKind.file,
        createdAt: now,
      );
      expect(ChatAttachment.fromJson(fileAtt.toJson()), fileAtt);
      expect(fileAtt.toJson()['kind'], 'file');

      final detail = ChatDetail(
        chat: chat,
        turns: [turn],
        blocks: [block],
        attachments: [att, fileAtt],
      );
      expect(ChatDetail.fromJson(detail.toJson()), detail);
      expect(
        ChatListResponse.fromJson(ChatListResponse(items: [chat]).toJson()),
        ChatListResponse(items: [chat]),
      );
      const preset = ChatPreset(
        harnessId: HarnessId.claudeCode,
        fullPermissions: false,
      );
      expect(ChatPreset.fromJson(preset.toJson()), preset);
      const rename = RenameChatRequest(title: 'New');
      expect(RenameChatRequest.fromJson(rename.toJson()), rename);
      const updateSettings = UpdateChatSettingsRequest(
        harnessId: HarnessId.codex,
        fullPermissions: true,
      );
      expect(
        UpdateChatSettingsRequest.fromJson(updateSettings.toJson()),
        updateSettings,
      );
      const presence = ChatPresencePayload(chatId: 'chat-1');
      expect(ChatPresencePayload.fromJson(presence.toJson()), presence);
      const sendMsg = SendChatMessageRequest(text: 'Hello agent');
      expect(SendChatMessageRequest.fromJson(sendMsg.toJson()), sendMsg);

      const attachmentPayload = ChatAttachmentPayload(
        fileName: 'note.txt',
        mimeType: 'text/plain',
        data: 'aGk=',
      );
      expect(
        ChatAttachmentPayload.fromJson(attachmentPayload.toJson()),
        attachmentPayload,
      );
      expect(
        ChatAttachmentPayload.fromJson(<String, Object?>{
          'fileName': 'note.txt',
          'mimeType': 'text/plain',
          'data': 'aGk=',
        }),
        attachmentPayload,
      );

      const pathPayload = ChatAttachmentPayload(
        fileName: 'demo.mp4',
        path: '/tmp/demo.mp4',
      );
      expect(ChatAttachmentPayload.fromJson(pathPayload.toJson()), pathPayload);
      expect(
        ChatAttachmentLimits.mimeTypeForOtherFile('clip.MP4'),
        'video/mp4',
      );
      expect(
        ChatAttachmentLimits.mimeTypeForOtherFile('archive.zip'),
        'application/zip',
      );
      expect(
        ChatAttachmentLimits.mimeTypeForOtherFile('deck.pptx'),
        'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      );
      expect(
        ChatAttachmentLimits.mimeTypeForOtherFile('fake.png'),
        ChatAttachmentLimits.octetStreamMimeType,
      );
      expect(
        ChatAttachmentLimits.mimeTypeForOtherFile('/dir.v1/README'),
        ChatAttachmentLimits.octetStreamMimeType,
      );
      expect(
        ChatAttachmentLimits.mimeTypeForOtherFile('unknown.xyz'),
        ChatAttachmentLimits.octetStreamMimeType,
      );

      const attachmentOnlyMsg = SendChatMessageRequest(
        attachments: [attachmentPayload],
      );
      expect(attachmentOnlyMsg.text, '');
      expect(
        SendChatMessageRequest.fromJson(attachmentOnlyMsg.toJson()),
        attachmentOnlyMsg,
      );

      final blockUpsertedWithAtt = ChatEventPayload.blockUpserted(
        chatId: 'chat-1',
        block: block,
        attachments: [att],
      );
      expect(
        ChatEventPayload.fromJson(blockUpsertedWithAtt.toJson()),
        blockUpsertedWithAtt,
      );

      final legacyBlockUpserted = ChatEventPayload.fromJson(<String, Object?>{
        'type': 'blockUpserted',
        'chatId': 'chat-1',
        'block': block.toJson(),
      });
      expect(
        legacyBlockUpserted,
        ChatEventPayload.blockUpserted(chatId: 'chat-1', block: block),
      );

      const permAnswer = AnswerChatPermissionRequest(optionId: 'opt-1');
      expect(
        AnswerChatPermissionRequest.fromJson(permAnswer.toJson()),
        permAnswer,
      );

      const qAnswer = AnswerChatQuestionRequest(answers: ['Yes', 'No']);
      expect(AnswerChatQuestionRequest.fromJson(qAnswer.toJson()), qAnswer);

      final legacyDetail = ChatDetail.fromJson(<String, Object?>{
        'chat': chat.toJson(),
        'turns': [turn.toJson()],
        'blocks': [block.toJson()],
        'attachments': [att.toJson()],
      });
      expect(legacyDetail.pendingRequests, isEmpty);

      const pendingEvent = ChatEventPayload.permissionRequested(
        chatId: 'chat-1',
        turnId: 't-1',
        requestId: 'req-1',
        toolTitle: 'Edit file',
        toolKind: 'edit',
        options: [
          ChatPermissionOption(
            optionId: 'opt-1',
            name: 'Allow once',
            kind: 'allow_once',
          ),
        ],
      );
      final detailWithPending = detail.copyWith(
        pendingRequests: [pendingEvent],
      );
      expect(
        ChatDetail.fromJson(detailWithPending.toJson()),
        detailWithPending,
      );

      // A backend without the queue leaves it out.
      final withoutQueue = detail.toJson()..remove('queue');
      expect(ChatDetail.fromJson(withoutQueue).queue, const ChatQueue());
      const reorder = ReorderChatQueueRequest(messageIds: ['b', 'a']);
      expect(ReorderChatQueueRequest.fromJson(reorder.toJson()), reorder);
      const edit = EditQueuedMessageRequest(text: 'New text');
      expect(EditQueuedMessageRequest.fromJson(edit.toJson()), edit);
    });

    test('WsMessageType and ApiErrorCode expose chat constants', () {
      expect(WsMessageType.chatEvent, 'chat.event');
      expect(WsMessageType.chatViewed, 'chat.viewed');
      expect(WsMessageType.chatClosed, 'chat.closed');
      expect(ApiErrorCode.chatFolderMissing, 'chat_folder_missing');
    });
  });
}
