@Timeout(Duration(seconds: 90))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/agents/local_agent_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/drift_chat_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/file_chat_folder_store.dart';
import 'package:agentic_hive_backend/src/data/harnesses/io_process_runner.dart';
import 'package:agentic_hive_backend/src/data/workspace/drift_workspace_repository.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/domain/agents/agent_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_session_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/nodes/claude_code_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/settings/execution_settings_service.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:drift/drift.dart' show Value;
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';

const _done = {
  'respond': {'stopReason': 'end_turn'},
};
const _gate = {'waitForFile': 'go'};

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DriftChatRepository chatRepo;
  late FileChatFolderStore folders;
  late RedirectingDuplexLauncher launcher;
  late ChatSessionManager sessions;
  late ChatService service;
  late _Agents agents;
  late List<ChatEventPayload> events;
  final now = DateTime.utc(2026, 12, 27, 12);

  Future<Chat> start(
    List<List<Map<String, Object?>>> turns, {
    bool steering = false,
  }) async {
    tempDir = await Directory.systemTemp.createTemp('chat_queue_');
    db = AppDatabase.open(File(p.join(tempDir.path, 'app.db')));
    chatRepo = DriftChatRepository(db);
    folders = FileChatFolderStore(chatsDir: p.join(tempDir.path, 'chats'));
    launcher = RedirectingDuplexLauncher(
      writeScenario(Directory(p.join(tempDir.path, 'scenario'))..createSync(), {
        'turns': turns,
        'steeringSupported': steering,
      }),
    );
    agents = _Agents();
    sessions = ChatSessionManager(
      chats: chatRepo,
      folders: folders,
      profiles: [
        ClaudeCodeAcpNode(
          processLauncher: launcher,
          resultContract: const FileResultContract(),
          agentPromptResolver: const ToolAgentResolver(),
        ),
      ],
    );
    service = ChatService(
      chats: chatRepo,
      folders: folders,
      workspaces: DriftWorkspaceRepository(db),
      worktrees: WorktreeService(
        git: const GitClient(IoProcessRunner()),
        activeRuns: _NoActiveRuns(),
        worktreesDir: p.join(tempDir.path, 'worktrees'),
      ),
      agents: AgentService(
        LocalAgentRepository(agentsDir: p.join(tempDir.path, 'agents')),
      ),
      harnesses: _FakeHarnessService([
        HarnessInfo(
          id: HarnessId.claudeCode,
          displayName: 'Claude Code',
          status: HarnessStatus.ready,
          adapterStatus: HarnessAdapterStatus.acpInUse,
          checkedAt: now,
        ),
      ]),
      executionSettings: _FakeExecutionSettingsService(),
      sessions: sessions,
      agentPrompts: agents,
    );
    events = <ChatEventPayload>[];
    sessions.events.listen(events.add);
    addTearDown(() async {
      await sessions.dispose();
      await db.close();
      await deleteFolder(tempDir);
    });
    return (await service.create(const CreateChatRequest())).valueOrNull!;
  }

  void release(Chat chat) =>
      File(p.join(chat.targetPath, 'go')).writeAsStringSync('');

  Future<void> waitUntil(FutureOr<bool> Function() condition) async {
    while (!await condition()) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  Future<void> waitFinishedTurns(int count) => waitUntil(
    () => events.whereType<ChatEventTurnFinished>().length >= count,
  );

  Future<ChatDetail> detailOf(Chat chat) async =>
      (await service.get(chat.id)).valueOrNull!;

  Future<ChatQueue> add(
    Chat chat,
    String text, {
    List<ChatAttachmentPayload> attachments = const [],
  }) async => (await service.queue.add(
    chat.id,
    SendChatMessageRequest(text: text, attachments: attachments),
  )).valueOrNull!;

  Future<void> send(Chat chat, String text) async => expect(
    (await service.sendMessage(
      chat.id,
      SendChatMessageRequest(text: text),
    )).isSuccess,
    isTrue,
  );

  List<String> sentTexts(ChatDetail detail) => [
    for (final block in detail.blocks.whereType<ChatBlockUserMessage>())
      block.text,
  ];

  List<String> queuedTexts(ChatQueue queue) => [
    for (final message in queue.messages) message.text,
  ];

  /// What the harness received, one entry per prompt.
  List<String> prompts(Chat chat) => [
    for (final line in File(
      p.join(chat.targetPath, 'prompts.jsonl'),
    ).readAsLinesSync())
      (((jsonDecode(line) as Map)['prompt'] as List).first as Map)['text']
          as String,
  ];

  List<String> storedFiles(Chat chat) {
    final dir = Directory(folders.attachmentsDir(chat.id));
    if (!dir.existsSync()) return const [];
    return [for (final f in dir.listSync()) p.basename(f.path)];
  }

  ChatAttachmentPayload textFile(String name) => ChatAttachmentPayload(
    fileName: name,
    mimeType: 'text/plain',
    data: base64Encode(utf8.encode('content of $name')),
  );

  test(
    'advances in order with no app connected, on the same session',
    () async {
      final chat = await start([
        [_gate, _done],
        [_done],
        [_done],
      ]);
      await send(chat, 'one');
      await add(chat, 'two');
      final queue = await add(chat, 'three');
      expect(queuedTexts(queue), ['two', 'three']);
      expect(queue.pauseReason, isNull);
      expect((await detailOf(chat)).queue, queue);

      release(chat);
      await waitFinishedTurns(3);

      final detail = await detailOf(chat);
      expect(sentTexts(detail), ['one', 'two', 'three']);
      expect(detail.queue, const ChatQueue());
      expect(prompts(chat).skip(1), ['two', 'three']);
      expect(launcher.invocations, hasLength(1));
      await waitUntil(() => !sessions.isLive(chat.id));
    },
  );

  test('Stop pauses the queue until resumed; the message uses the settings '
      'selected by then', () async {
    final chat = await start([
      [
        {'hangUntilCancel': true},
      ],
      [_done],
    ]);
    sessions.viewed(chat.id, 'app');
    await send(chat, 'one');
    await add(chat, 'two');
    await waitUntil(
      () => File(p.join(chat.targetPath, 'prompts.jsonl')).existsSync(),
    );
    expect((await service.stop(chat.id)).isSuccess, isTrue);
    await waitUntil(() => !sessions.isTurnActive(chat.id));

    var detail = await detailOf(chat);
    expect(sentTexts(detail), ['one']);
    expect(detail.queue.pauseReason, ChatQueuePauseReason.stopped);
    expect(events.whereType<ChatEventQueueUpdated>().last.queue, detail.queue);

    await service.updateSettings(
      chat.id,
      UpdateChatSettingsRequest(
        harnessId: chat.harnessId,
        fullPermissions: false,
        model: 'opus',
        effort: 'high',
      ),
    );
    final resumed = await service.queue.resume(chat.id);
    expect(resumed.valueOrNull, const ChatQueue());
    await waitFinishedTurns(2);
    detail = await detailOf(chat);
    expect(sentTexts(detail), ['one', 'two']);
    expect(detail.turns.last.model, 'opus');
    expect(detail.turns.last.effort, 'high');
    expect(detail.turns.first.model, isNull);
  });

  test('a failed turn pauses the queue, and a message sent directly does not '
      'resume it', () async {
    final chat = await start([
      [
        _gate,
        {
          'errorResponse': {'code': -32000, 'message': 'Boom'},
        },
      ],
      [_done],
      [_done],
    ]);
    sessions.viewed(chat.id, 'app');
    await send(chat, 'one');
    await add(chat, 'queued');
    release(chat);
    await waitFinishedTurns(1);
    await waitUntil(() => !sessions.isTurnActive(chat.id));
    expect(
      (await detailOf(chat)).queue.pauseReason,
      ChatQueuePauseReason.failed,
    );

    await send(chat, 'direct');
    await waitFinishedTurns(2);
    await waitUntil(() => !sessions.isTurnActive(chat.id));
    final detail = await detailOf(chat);
    expect(sentTexts(detail), ['one', 'direct']);
    expect(queuedTexts(detail.queue), ['queued']);
    expect(detail.queue.pauseReason, ChatQueuePauseReason.failed);

    await service.queue.resume(chat.id);
    await waitFinishedTurns(3);
    expect(sentTexts(await detailOf(chat)), ['one', 'direct', 'queued']);
  });

  test('a message queued after the turn ended starts at once, or waits if '
      'that turn failed', () async {
    final chat = await start([
      [_done],
      [
        {
          'errorResponse': {'code': -32000, 'message': 'Boom'},
        },
      ],
    ]);
    sessions.viewed(chat.id, 'app');
    expect(await add(chat, 'one'), const ChatQueue());
    await waitFinishedTurns(1);
    await add(chat, 'two');
    await waitFinishedTurns(2);
    await waitUntil(() => !sessions.isTurnActive(chat.id));

    final queue = await add(chat, 'three');
    expect(queuedTexts(queue), ['three']);
    expect(queue.pauseReason, ChatQueuePauseReason.failed);
    expect(sentTexts(await detailOf(chat)), ['one', 'two']);
  });

  test('edits, reorders and removes, ignoring ids that already left', () async {
    final chat = await start([
      [_gate, _done],
      [_done],
      [_done],
    ]);
    sessions.viewed(chat.id, 'app');
    await send(chat, 'one');
    await add(chat, 'a');
    await add(chat, 'b');
    final [a, b, c] = (await add(chat, 'c')).messages;

    final reordered = await service.queue.reorder(
      chat.id,
      ReorderChatQueueRequest(messageIds: [c.id, 'gone', a.id]),
    );
    expect(queuedTexts(reordered.valueOrNull!), ['c', 'a', 'b']);
    final edited = await service.queue.edit(
      chat.id,
      a.id,
      const EditQueuedMessageRequest(text: 'a2'),
    );
    expect(queuedTexts(edited.valueOrNull!), ['c', 'a2', 'b']);
    final blank = await service.queue.edit(
      chat.id,
      a.id,
      const EditQueuedMessageRequest(text: ' '),
    );
    expect(blank.failureOrNull, isA<ValidationFailure>());
    final removed = await service.queue.remove(chat.id, b.id);
    expect(queuedTexts(removed.valueOrNull!), ['c', 'a2']);
    expect(
      (await service.queue.remove(chat.id, b.id)).failureOrNull,
      isA<NotFoundFailure>(),
    );

    release(chat);
    await waitFinishedTurns(3);
    expect(sentTexts(await detailOf(chat)), ['one', 'c', 'a2']);
    expect(
      (await service.queue.edit(
        chat.id,
        c.id,
        const EditQueuedMessageRequest(text: 'late'),
      )).failureOrNull,
      isA<NotFoundFailure>(),
    );
  });

  test('removing a queued message deletes only its own files', () async {
    final chat = await start([
      [_gate, _done],
      [_done],
    ]);
    await send(chat, 'one');
    await add(chat, 'keep', attachments: [textFile('keep.txt')]);
    final queue = await add(
      chat,
      '',
      attachments: [textFile('drop.txt'), textFile('drop2.txt')],
    );
    expect(storedFiles(chat), hasLength(3));
    final before = await detailOf(chat);
    expect(before.attachments, isEmpty);
    final kept = queue.messages.first.attachments.single;
    expect(kept.fileName, 'keep.txt');

    await service.queue.remove(chat.id, queue.messages.last.id);
    expect(storedFiles(chat), [startsWith(kept.id)]);

    release(chat);
    await waitFinishedTurns(2);
    final detail = await detailOf(chat);
    final sent = detail.blocks.whereType<ChatBlockUserMessage>().last;
    expect(sent.attachmentIds, [kept.id]);
    expect(detail.attachments.single.blockId, sent.id);
    // It left the queue, so removing it now must not touch the sent file.
    expect(
      (await service.queue.remove(
        chat.id,
        queue.messages.first.id,
      )).failureOrNull,
      isA<NotFoundFailure>(),
    );
    final file = await service.attachmentFile(chat.id, kept.id);
    expect(
      File(file.valueOrNull!.path).readAsStringSync(),
      'content of keep.txt',
    );

    await waitUntil(() => !sessions.isTurnActive(chat.id));
    expect((await service.delete(chat.id)).isSuccess, isTrue);
    expect(storedFiles(chat), isEmpty);
    expect(await db.select(db.chatAttachments).get(), isEmpty);
  });

  test('a rejected attachment queues nothing and leaves no file', () async {
    final chat = await start([
      [_gate, _done],
    ]);
    await send(chat, 'one');
    final result = await service.queue.add(
      chat.id,
      SendChatMessageRequest(
        attachments: [
          textFile('ok.txt'),
          ChatAttachmentPayload(
            fileName: 'gone.txt',
            path: p.join(tempDir.path, 'gone.txt'),
          ),
        ],
      ),
    );
    expect(result.failureOrNull, isA<ValidationFailure>());
    expect(storedFiles(chat), isEmpty);
    expect((await detailOf(chat)).queue, const ChatQueue());
  });

  test(
    'a message that cannot start stays queued, and resuming says why',
    () async {
      final chat = await start([
        [_gate, _done],
        [_done],
      ]);
      sessions.viewed(chat.id, 'app');
      await send(chat, 'one');
      await add(chat, 'two');
      agents.failure = const NotFoundFailure('Agent not found.');
      await db
          .update(db.chats)
          .write(const ChatsCompanion(agentId: Value('reviewer')));
      release(chat);
      await waitUntil(
        () async =>
            (await detailOf(chat)).queue.pauseReason ==
            ChatQueuePauseReason.notStarted,
      );
      expect(
        (await service.queue.resume(chat.id)).failureOrNull?.message,
        'Agent not found.',
      );
      expect(queuedTexts((await detailOf(chat)).queue), ['two']);

      agents.failure = null;
      expect((await service.queue.resume(chat.id)).isSuccess, isTrue);
      await waitFinishedTurns(2);
      expect(sentTexts(await detailOf(chat)), ['one', 'two']);
    },
  );

  test(
    'turns only take the first message exactly as the queue has it',
    () async {
      final chat = await start([
        [_gate, _done],
      ]);
      await send(chat, 'one');
      await add(chat, 'two');
      final stale = (await add(chat, 'three')).messages.first;
      await service.queue.edit(
        chat.id,
        stale.id,
        const EditQueuedMessageRequest(text: 'two, edited'),
      );
      final before = await detailOf(chat);
      final started = await chatRepo.startTurn(
        chat.id,
        turn: ChatTurn(
          id: 't-stale',
          chatId: chat.id,
          sequence: 2,
          status: ChatTurnStatus.running,
          startedAt: now,
        ),
        userMessage: ChatBlockUserMessage(
          id: 'b-stale',
          sequence: 9,
          turnId: 't-stale',
          createdAt: now,
          text: stale.text,
        ),
        now: now,
        queued: stale,
      );
      expect(started.failureOrNull, isA<ConflictFailure>());
      expect(await detailOf(chat), before);
    },
  );

  test('two clients changing the queue while turns end lose and repeat '
      'nothing', () async {
    const count = 8;
    final chat = await start([
      [_gate, _done],
      for (var i = 0; i < count + 6; i++) [_done],
    ]);
    sessions.viewed(chat.id, 'app');
    await send(chat, 'first');
    for (var i = 0; i < count; i++) {
      await add(chat, 'm$i');
    }
    final removed = <String>{};
    final accepted = <String>[];
    var running = true;

    Future<void> client(int seed) async {
      for (var i = 0; running; i++) {
        // Slower than a start, or the first message would never hold still.
        await Future<void>.delayed(const Duration(milliseconds: 15));
        final messages = (await chatRepo.getQueue(chat.id))
            .valueOrNull!
            .messages;
        if (messages.isEmpty) return;
        final target = messages[(i + seed) % messages.length];
        final name = target.text.split(' ').first;
        switch ((i + seed) % 3) {
          case 0:
            await service.queue.edit(
              chat.id,
              target.id,
              EditQueuedMessageRequest(text: '$name edited$i'),
            );
          case 1:
            await service.queue.reorder(
              chat.id,
              ReorderChatQueueRequest(
                messageIds: [for (final m in messages.reversed) m.id],
              ),
            );
          case 2 when removed.length < 2:
            final result = await service.queue.remove(chat.id, target.id);
            if (result.isSuccess) removed.add(name);
        }
      }
    }

    // Queues and sends at the exact moment each turn ends.
    var extra = 0;
    final pending = <Future<void>>[];
    final sub = sessions.events.listen((event) {
      if (event is! ChatEventTurnFinished || extra >= 6) return;
      final name = 'x${extra++}';
      final request = SendChatMessageRequest(text: name);
      final sent = extra.isEven
          ? service.queue.add(chat.id, request).then((r) => r.isSuccess)
          : service.sendMessage(chat.id, request).then((r) => r.isSuccess);
      pending.add(
        sent.then((ok) {
          if (ok) accepted.add(name);
        }),
      );
    });
    addTearDown(sub.cancel);

    release(chat);
    final clients = Future.wait([client(0), client(1)]);
    await waitUntil(() async {
      await Future.wait(pending.toList());
      final detail = await detailOf(chat);
      return extra == 6 &&
          detail.queue.messages.isEmpty &&
          !sessions.isTurnActive(chat.id);
    });
    running = false;
    await clients;

    final sent = [
      for (final text in sentTexts(await detailOf(chat)).skip(1))
        text.split(' ').first,
    ];
    expect(
      sent,
      unorderedEquals([
        for (var i = 0; i < count; i++)
          if (!removed.contains('m$i')) 'm$i',
        ...accepted,
      ]),
    );
    expect(prompts(chat), hasLength(sent.length + 1));
  });

  test('Stop between two queued turns stops the one that starts', () async {
    final chat = await start([
      [_gate, _done],
      [
        {'hangUntilCancel': true},
      ],
    ]);
    sessions.viewed(chat.id, 'app');
    await send(chat, 'one');
    await add(chat, 'two');
    await add(chat, 'three');
    final stopped = Completer<Result<ChatTurn>>();
    sessions.events
        .firstWhere((e) => e is ChatEventTurnFinished)
        .then((_) => service.stop(chat.id))
        .then(stopped.complete)
        .ignore();
    release(chat);
    await stopped.future;
    await waitUntil(() => !sessions.isTurnActive(chat.id));

    final queue = (await detailOf(chat)).queue;
    expect(queue.pauseReason, ChatQueuePauseReason.stopped);
    expect(queuedTexts(queue), contains('three'));
  });

  test('deleting the chat while the queue advances leaves no process, row or '
      'file', () async {
    final chat = await start([
      [_gate, _done],
      [
        {'hangUntilCancel': true},
      ],
    ]);
    sessions.viewed(chat.id, 'app');
    await send(chat, 'one');
    await add(chat, 'two', attachments: [textFile('two.txt')]);
    final deleted = Completer<Result<void>>();
    sessions.events
        .firstWhere((e) => e is ChatEventTurnFinished)
        .then((_) => service.delete(chat.id))
        .then(deleted.complete)
        .ignore();
    release(chat);
    expect((await deleted.future).isSuccess, isTrue);
    await waitUntil(() => !sessions.isTurnActive(chat.id));

    expect(sessions.isLive(chat.id), isFalse);
    expect((await chatRepo.getById(chat.id)).isFailure, isTrue);
    expect(await db.select(db.chatQueuedMessages).get(), isEmpty);
    expect(await db.select(db.chatAttachments).get(), isEmpty);
    expect(
      Directory(p.dirname(folders.attachmentsDir(chat.id))).existsSync(),
      isFalse,
    );
  });

  /// Texts the harness received through `_session/steering`.
  List<String> steers(Chat chat) {
    final file = File(p.join(chat.targetPath, 'steering.jsonl'));
    if (!file.existsSync()) return const [];
    return [
      for (final line in file.readAsLinesSync())
        (((jsonDecode(line) as Map)['prompt'] as List).first as Map)['text']
            as String,
    ];
  }

  Future<void> waitPrompted(Chat chat) => waitUntil(
    () => File(p.join(chat.targetPath, 'prompts.jsonl')).existsSync(),
  );

  Future<ChatSteerResult> steer(Chat chat, String text) async =>
      (await service.steer(
        chat.id,
        SendChatMessageRequest(text: text),
      )).valueOrNull!;

  test('steers the running turn and marks the message in it', () async {
    final chat = await start([
      [
        {'waitForSteer': true},
        _done,
      ],
    ], steering: true);
    await send(chat, 'one');
    await waitPrompted(chat);
    expect((await detailOf(chat)).steeringSupported, isTrue);

    final result = await steer(chat, 'nudge');
    expect(result.outcome, ChatSteerOutcome.steered);
    await waitFinishedTurns(1);

    final detail = await detailOf(chat);
    final steered = detail.blocks.whereType<ChatBlockUserMessage>().last;
    expect(steered.text, 'nudge');
    expect(steered.steered, isTrue);
    expect(steered.turnId, detail.turns.single.id);
    expect(steers(chat), ['nudge']);
    expect(prompts(chat), ['one']);
  });

  test('queues instead when the harness does not support steering', () async {
    final chat = await start([
      [_gate, _done],
      [_done],
    ]);
    await send(chat, 'one');
    await waitPrompted(chat);
    expect((await detailOf(chat)).steeringSupported, isFalse);

    final result = await steer(chat, 'later');
    expect(result.outcome, ChatSteerOutcome.queued);
    expect(queuedTexts(result.queue!), ['later']);

    release(chat);
    await waitFinishedTurns(2);
    expect(sentTexts(await detailOf(chat)), ['one', 'later']);
    expect(steers(chat), isEmpty);
  });

  test(
    'a steer that arrives after the turn ended is queued, not lost',
    () async {
      final chat = await start([
        [
          {
            'waitForSteer': {'outcome': 'promptRequired'},
          },
          _done,
        ],
        [_done],
      ], steering: true);
      // Keeps the session alive if the turn ends before the message is queued.
      sessions.viewed(chat.id, 'app');
      await send(chat, 'one');
      await waitPrompted(chat);

      final result = await steer(chat, 'late');
      expect(result.outcome, ChatSteerOutcome.queued);
      await waitFinishedTurns(2);

      final detail = await detailOf(chat);
      expect(sentTexts(detail), ['one', 'late']);
      expect(
        detail.blocks.whereType<ChatBlockUserMessage>().any((b) => b.steered),
        isFalse,
      );
      expect(prompts(chat), ['one', 'late']);
    },
  );

  test('a queued message turns into a steer with its files', () async {
    final chat = await start([
      [
        {'waitForSteer': true},
        _done,
      ],
    ], steering: true);
    await send(chat, 'one');
    await waitPrompted(chat);
    final queue = await add(chat, 'two', attachments: [textFile('two.txt')]);

    final result = (await service.queue.steer(
      chat.id,
      queue.messages.single.id,
    )).valueOrNull!;
    expect(result.outcome, ChatSteerOutcome.steered);
    expect(result.queue, const ChatQueue());
    await waitFinishedTurns(1);

    final detail = await detailOf(chat);
    expect(detail.queue, const ChatQueue());
    final steered = detail.blocks.whereType<ChatBlockUserMessage>().last;
    expect(steered.steered, isTrue);
    expect(steered.attachmentIds, hasLength(1));
    expect(detail.attachments.single.blockId, steered.id);
    expect(steers(chat).single, contains('two'));
  });
}

final class _Agents implements AgentPromptResolver {
  Failure? failure;

  @override
  Future<Result<String>> resolvePrompt(
    String agentId, {
    String? workspaceRoot,
  }) async => const Success('Agent prompt.');

  @override
  Future<Result<ResolvedAgent>> resolveAgent(
    String agentId, {
    String? workspaceRoot,
  }) async => switch (failure) {
    final failure? => FailureResult(failure),
    null => const Success(ResolvedAgent(prompt: 'Agent prompt.')),
  };
}

final class _FakeHarnessService implements HarnessService {
  new(this.harnesses);

  final List<HarnessInfo> harnesses;

  @override
  Future<Result<List<HarnessInfo>>> listHarnesses() async => Success(harnesses);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeExecutionSettingsService implements ExecutionSettingsService {
  @override
  Future<Result<ExecutionSettings>> getGlobal() async =>
      const Success(ExecutionSettings());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _NoActiveRuns implements ActiveRunLookup {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
