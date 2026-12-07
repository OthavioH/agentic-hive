@Timeout(Duration(seconds: 60))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
import 'package:agentic_hive_backend/src/domain/settings/execution_settings_service.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_capabilities_service.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_service.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';

void main() {
  late Directory tempDir;
  late Directory scenarioDir;
  late Directory chatsDir;
  late AppDatabase db;
  late DriftChatRepository chatRepo;
  late DriftWorkspaceRepository wsRepo;
  late FileChatFolderStore folderStore;
  final now = DateTime.utc(2026, 12, 6, 12);
  var nextId = 0;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('chat_session_mgr_');
    scenarioDir = Directory(p.join(tempDir.path, 'scenario'))..createSync();
    chatsDir = Directory(p.join(tempDir.path, 'chats'));
    db = AppDatabase.open(File(p.join(tempDir.path, 'app.db')));
    chatRepo = DriftChatRepository(db);
    wsRepo = DriftWorkspaceRepository(db);
    folderStore = FileChatFolderStore(chatsDir: chatsDir.path);
    nextId = 0;
  });

  tearDown(() async {
    await db.close();
    await deleteFolder(tempDir);
  });

  ChatSessionManager makeManager(
    RedirectingDuplexLauncher launcher, {
    Duration idleTimeout = const Duration(minutes: 30),
    Duration cancelGrace = const Duration(seconds: 10),
  }) => ChatSessionManager(
    chats: chatRepo,
    folders: folderStore,
    profiles: [
      ClaudeCodeAcpNode(
        processLauncher: launcher,
        resultContract: const FileResultContract(),
        agentPromptResolver: const ToolAgentResolver(),
      ),
    ],
    idleTimeout: idleTimeout,
    cancelGrace: cancelGrace,
    generateId: () => 'id-${++nextId}',
    now: () => now,
  );

  ChatService makeChatService(ChatSessionManager manager) {
    const git = GitClient(IoProcessRunner());
    return ChatService(
      chats: chatRepo,
      folders: folderStore,
      workspaces: wsRepo,
      worktrees: WorktreeService(
        git: git,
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
      sessions: manager,
      agentPrompts: const ToolAgentResolver(),
      generateId: () => 'id-${++nextId}',
      now: () => now,
    );
  }

  Future<Chat> insertChat({String? workspaceId, Directory? targetDir}) async {
    final target =
        targetDir?.path ??
        (await folderStore.createScratch('c-1')).valueOrNull!;
    final chat = Chat(
      id: 'c-1',
      title: '',
      workspaceId: workspaceId,
      targetKind: workspaceId == null
          ? ChatTargetKind.scratch
          : ChatTargetKind.primaryCheckout,
      targetPath: target,
      harnessId: HarnessId.claudeCode,
      fullPermissions: false,
      createdAt: now,
      updatedAt: now,
      lastUsedAt: now,
    );
    await chatRepo.create(chat);
    return chat;
  }

  Future<ChatTurn> waitTurnFinished(
    Stream<ChatEventPayload> events,
    String chatId,
  ) async {
    final event = await events.firstWhere(
      (e) => e is ChatEventTurnFinished && e.chatId == chatId,
    );
    return (event as ChatEventTurnFinished).turn;
  }

  List<Object?> readJsonl(String targetPath, String fileName) {
    final file = File(p.join(targetPath, fileName));
    if (!file.existsSync()) return const [];
    return [
      for (final line in file.readAsLinesSync())
        if (line.trim().isNotEmpty) jsonDecode(line),
    ];
  }

  int readPid(String targetPath) =>
      jsonDecode(File(p.join(targetPath, 'agent.pid')).readAsStringSync())
          as int;

  Future<void> waitUntilDead(int pid) async {
    for (var i = 0; i < 50; i++) {
      if (!isProcessAlive(pid)) return;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    fail('Process $pid did not exit in time');
  }

  test('1. lazy spawn + reuse across turns', () async {
    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, {
        'turns': [
          [
            {
              'respond': {'stopReason': 'end_turn'},
            },
          ],
          [
            {
              'respond': {'stopReason': 'end_turn'},
            },
          ],
        ],
      }),
    );
    final manager = makeManager(launcher);
    addTearDown(manager.dispose);

    final chat = await insertChat();
    expect(launcher.invocations, isEmpty);

    manager.viewed(chat.id, 'c1');
    final f1 = waitTurnFinished(manager.events, chat.id);
    final r1 = await manager.send(chat, 'First message');
    expect(r1.isSuccess, isTrue);
    final t1 = await f1;
    expect(t1.status, ChatTurnStatus.completed);
    expect(launcher.invocations, hasLength(1));

    final f2 = waitTurnFinished(manager.events, chat.id);
    final r2 = await manager.send(chat, 'Second message');
    expect(r2.isSuccess, isTrue);
    final t2 = await f2;
    expect(t2.status, ChatTurnStatus.completed);

    expect(launcher.invocations, hasLength(1));
    expect(readJsonl(chat.targetPath, 'initialize.jsonl'), hasLength(1));
    final prompts = readJsonl(chat.targetPath, 'prompts.jsonl');
    expect(prompts, hasLength(2));
    final secondPrompt = prompts[1]! as Map<String, Object?>;
    final blocks = secondPrompt['prompt']! as List<Object?>;
    expect((blocks.first! as Map<String, Object?>)['text'], 'Second message');
  });

  test('2. streaming order and persistence', () async {
    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, {
        'steps': [
          {
            'update': {
              'sessionUpdate': 'agent_message_chunk',
              'content': {'type': 'text', 'text': 'Hello '},
            },
          },
          {
            'update': {
              'sessionUpdate': 'agent_message_chunk',
              'content': {'type': 'text', 'text': 'world'},
            },
          },
          {
            'update': {
              'sessionUpdate': 'agent_thought_chunk',
              'content': {'type': 'text', 'text': 'Thinking'},
            },
          },
          {
            'update': {
              'sessionUpdate': 'tool_call',
              'toolCallId': 'tc-1',
              'title': 'Edit file',
              'kind': 'edit',
              'status': 'in_progress',
              'locations': [
                {'path': 'lib/a.dart'},
              ],
              'content': [
                {
                  'type': 'diff',
                  'path': 'lib/b.dart',
                  'oldText': 'a',
                  'newText': 'b',
                },
              ],
            },
          },
          {
            'update': {
              'sessionUpdate': 'tool_call_update',
              'toolCallId': 'tc-1',
              'status': 'completed',
            },
          },
          {
            'update': {
              'sessionUpdate': 'plan',
              'entries': [
                {'content': 'Step 1', 'status': 'in_progress'},
                {'content': 'Step 2', 'status': 'completed'},
                {'content': 'Step 3', 'status': 'other'},
              ],
            },
          },
          {
            'respond': {'stopReason': 'end_turn'},
          },
        ],
      }),
    );
    final manager = makeManager(launcher);
    addTearDown(manager.dispose);

    final chat = await insertChat();
    final collected = <ChatEventPayload>[];
    final sub = manager.events.listen(collected.add);
    addTearDown(sub.cancel);

    final done = waitTurnFinished(manager.events, chat.id);
    await manager.send(chat, 'Do work');
    final turn = await done;
    expect(turn.status, ChatTurnStatus.completed);

    expect(collected, [
      isA<ChatEventTurnStarted>(),
      isA<ChatEventBlockUpserted>().having(
        (e) => e.block,
        'block',
        isA<ChatBlockUserMessage>(),
      ),
      isA<ChatEventBlockUpserted>().having(
        (e) => e.block,
        'block',
        isA<ChatBlockAgentMessage>(),
      ),
      isA<ChatEventMarkdownDelta>().having((e) => e.text, 'text', 'world'),
      isA<ChatEventBlockUpserted>().having(
        (e) => e.block,
        'block',
        isA<ChatBlockThought>(),
      ),
      isA<ChatEventBlockUpserted>().having(
        (e) => e.block,
        'block',
        isA<ChatBlockToolCall>()
            .having((b) => b.status, 'status', 'in_progress')
            .having((b) => b.paths, 'paths', ['lib/a.dart', 'lib/b.dart']),
      ),
      isA<ChatEventBlockUpserted>().having(
        (e) => e.block,
        'block',
        isA<ChatBlockToolCall>()
            .having((b) => b.title, 'title', 'Edit file')
            .having((b) => b.status, 'status', 'completed'),
      ),
      isA<ChatEventBlockUpserted>().having(
        (e) => e.block,
        'block',
        isA<ChatBlockPlan>(),
      ),
      isA<ChatEventBlockUpserted>().having(
        (e) => e.block,
        'block',
        isA<ChatBlockEditedFiles>().having((b) => b.paths, 'paths', [
          'lib/b.dart',
        ]),
      ),
      isA<ChatEventTurnFinished>().having(
        (e) => e.turn.status,
        'status',
        ChatTurnStatus.completed,
      ),
    ]);

    final detail = (await chatRepo.getDetail(chat.id)).valueOrNull!;
    final blocks = detail.blocks;
    expect(blocks, hasLength(6));
    for (var i = 1; i < blocks.length; i++) {
      expect(blocks[i].sequence, greaterThan(blocks[i - 1].sequence));
    }
    expect((blocks[1] as ChatBlockAgentMessage).markdown, 'Hello world');
    expect((blocks[3] as ChatBlockToolCall).status, 'completed');
    expect((blocks[4] as ChatBlockPlan).items.map((e) => e.status), [
      ChatPlanItemStatus.inProgress,
      ChatPlanItemStatus.completed,
      ChatPlanItemStatus.pending,
    ]);
    expect((blocks[5] as ChatBlockEditedFiles).paths, ['lib/b.dart']);
  });

  test('3. idle off-screen exit kills process when no viewers', () async {
    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, {
        'steps': [
          {
            'respond': {'stopReason': 'end_turn'},
          },
        ],
      }),
    );
    final manager = makeManager(launcher);
    addTearDown(manager.dispose);

    final chat = await insertChat();
    final done = waitTurnFinished(manager.events, chat.id);
    await manager.send(chat, 'Hi');
    await done;

    // Allow post-turn idle cleanup to complete.
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(manager.isLive(chat.id), isFalse);
    await waitUntilDead(readPid(chat.targetPath));
  });

  test('4. idle on-screen timeout ends session after idleTimeout', () async {
    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, {
        'steps': [
          {
            'respond': {'stopReason': 'end_turn'},
          },
        ],
      }),
    );
    final manager = makeManager(
      launcher,
      idleTimeout: const Duration(milliseconds: 300),
    );
    addTearDown(manager.dispose);

    final chat = await insertChat();
    manager.viewed(chat.id, 'c1');

    final done = waitTurnFinished(manager.events, chat.id);
    await manager.send(chat, 'Hi');
    await done;

    expect(manager.isLive(chat.id), isTrue);
    final pid = readPid(chat.targetPath);

    await Future<void>.delayed(const Duration(seconds: 1));
    expect(manager.isLive(chat.id), isFalse);
    await waitUntilDead(pid);
  });

  test('5. active turn survives viewerGone then ends after turn', () async {
    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, {
        'steps': [
          {'sleep': 500},
          {
            'respond': {'stopReason': 'end_turn'},
          },
        ],
      }),
    );
    final manager = makeManager(launcher);
    addTearDown(manager.dispose);

    final chat = await insertChat();
    manager.viewed(chat.id, 'c1');

    final done = waitTurnFinished(manager.events, chat.id);
    await manager.send(chat, 'Slow turn');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    manager.viewerGone('c1');

    final turn = await done;
    expect(turn.status, ChatTurnStatus.completed);

    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(manager.isLive(chat.id), isFalse);
    await waitUntilDead(readPid(chat.targetPath));
  });

  test(
    '6. clean cancel keeps session alive and persists partial block',
    () async {
      final launcher = RedirectingDuplexLauncher(
        writeScenario(scenarioDir, {
          'steps': [
            {
              'update': {
                'sessionUpdate': 'agent_message_chunk',
                'content': {'type': 'text', 'text': 'Partial'},
              },
            },
            {'hangUntilCancel': true},
          ],
        }),
      );
      final manager = makeManager(launcher);
      addTearDown(manager.dispose);

      final chat = await insertChat();
      manager.viewed(chat.id, 'c1');

      final started = manager.events.firstWhere(
        (e) => e is ChatEventBlockUpserted && e.block is ChatBlockAgentMessage,
      );
      await manager.send(chat, 'Cancel me');
      await started;

      final stopped = await manager.stop(chat.id);
      expect(stopped.valueOrNull?.status, ChatTurnStatus.cancelled);
      expect(File(p.join(chat.targetPath, 'cancel.json')).existsSync(), isTrue);
      expect(manager.isLive(chat.id), isTrue);

      final detail = (await chatRepo.getDetail(chat.id)).valueOrNull!;
      expect(
        detail.blocks.whereType<ChatBlockAgentMessage>().single.markdown,
        'Partial',
      );
    },
  );

  test('7. cancel escalation kills tree after cancelGrace', () async {
    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, {
        'steps': [
          {
            'update': {
              'sessionUpdate': 'agent_message_chunk',
              'content': {'type': 'text', 'text': 'Before hang'},
            },
          },
          {'ignoreCancel': true},
        ],
      }),
    );
    final manager = makeManager(
      launcher,
      cancelGrace: const Duration(milliseconds: 500),
    );
    addTearDown(manager.dispose);

    final chat = await insertChat();
    manager.viewed(chat.id, 'c1');

    final chunkArrived = manager.events.firstWhere(
      (e) => e is ChatEventBlockUpserted && e.block is ChatBlockAgentMessage,
    );
    await manager.send(chat, 'Stubborn');
    await chunkArrived;

    final finishedEvents = <ChatTurn>[];
    final sub = manager.events.listen((e) {
      if (e is ChatEventTurnFinished) finishedEvents.add(e.turn);
    });
    addTearDown(sub.cancel);

    final stopped = await manager.stop(chat.id);
    expect(stopped.valueOrNull?.status, ChatTurnStatus.cancelled);
    expect(manager.isLive(chat.id), isFalse);
    await waitUntilDead(readPid(chat.targetPath));
    expect(finishedEvents, hasLength(1));

    final detail = (await chatRepo.getDetail(chat.id)).valueOrNull!;
    expect(
      detail.blocks.whereType<ChatBlockAgentMessage>().single.markdown,
      'Before hang',
    );
  });

  test('8. harness error + retry, and crash uses stderr', () async {
    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, {
        'turns': [
          [
            {
              'errorResponse': {
                'code': -32000,
                'message': 'Not signed in to agy',
              },
            },
          ],
          [
            {
              'respond': {'stopReason': 'end_turn'},
            },
          ],
        ],
      }),
    );
    final manager = makeManager(launcher);
    addTearDown(manager.dispose);
    final service = makeChatService(manager);

    final chat = await insertChat();
    manager.viewed(chat.id, 'c1');

    final f1 = waitTurnFinished(manager.events, chat.id);
    await service.sendMessage(
      chat.id,
      const SendChatMessageRequest(text: 'Retryable prompt'),
    );
    final t1 = await f1;
    expect(t1.status, ChatTurnStatus.failed);
    expect(t1.errorMessage, contains('Not signed in to agy'));

    final f2 = waitTurnFinished(manager.events, chat.id);
    final retried = await service.retry(chat.id);
    expect(retried.isSuccess, isTrue);
    final t2 = await f2;
    expect(t2.status, ChatTurnStatus.completed);

    final detail = (await chatRepo.getDetail(chat.id)).valueOrNull!;
    final userMessages = detail.blocks
        .whereType<ChatBlockUserMessage>()
        .toList();
    expect(userMessages, hasLength(2));
    expect(userMessages[1].text, 'Retryable prompt');

    // Crash case
    final crashLauncher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, {
        'steps': [
          {'stderr': 'fatal boom line'},
          {'crash': true},
        ],
      }),
    );
    final crashMgr = makeManager(crashLauncher);
    addTearDown(crashMgr.dispose);

    final crashDir = Directory(p.join(tempDir.path, 'crash_chat'))
      ..createSync();
    final crashChat = Chat(
      id: 'c-crash',
      title: '',
      targetKind: ChatTargetKind.scratch,
      targetPath: crashDir.path,
      harnessId: HarnessId.claudeCode,
      fullPermissions: false,
      createdAt: now,
      updatedAt: now,
      lastUsedAt: now,
    );
    await chatRepo.create(crashChat);

    final crashDone = waitTurnFinished(crashMgr.events, crashChat.id);
    await crashMgr.send(crashChat, 'Boom');
    final crashTurn = await crashDone;
    expect(crashTurn.status, ChatTurnStatus.failed);
    expect(crashTurn.errorMessage, 'fatal boom line');
    expect(crashMgr.isLive(crashChat.id), isFalse);
  });

  test(
    '9. delete while running kills process and removes rows + folder',
    () async {
      final launcher = RedirectingDuplexLauncher(
        writeScenario(scenarioDir, {
          'steps': [
            {'ignoreCancel': true},
          ],
        }),
      );
      final manager = makeManager(
        launcher,
        cancelGrace: const Duration(milliseconds: 200),
      );
      addTearDown(manager.dispose);
      final service = makeChatService(manager);

      final chat = await insertChat();
      await service.sendMessage(
        chat.id,
        const SendChatMessageRequest(text: 'Running'),
      );
      while (!File(p.join(chat.targetPath, 'agent.pid')).existsSync()) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final pid = readPid(chat.targetPath);

      final deleted = await service.delete(chat.id);
      expect(deleted.isSuccess, isTrue);
      await waitUntilDead(pid);
      expect((await chatRepo.getById(chat.id)).isFailure, isTrue);
      expect(Directory(chat.targetPath).existsSync(), isFalse);
    },
  );

  test(
    '10. workspace unregister while running kills process and removes rows',
    () async {
      final launcher = RedirectingDuplexLauncher(
        writeScenario(scenarioDir, {
          'steps': [
            {'ignoreCancel': true},
          ],
        }),
      );
      final manager = makeManager(
        launcher,
        cancelGrace: const Duration(milliseconds: 200),
      );
      addTearDown(manager.dispose);
      final service = makeChatService(manager);

      final wsDir = Directory(p.join(tempDir.path, 'ws_dir'))..createSync();
      const git = GitClient(IoProcessRunner());
      final wsService = WorkspaceService(
        workspaces: wsRepo,
        capabilities: const WorkspaceCapabilitiesService(git),
        chats: chatRepo,
        chatFolders: folderStore,
        chatSessions: manager,
      );
      await wsRepo.create(
        Workspace(
          id: 'ws-1',
          name: 'WS 1',
          rootPath: wsDir.path,
          isGit: false,
          createdAt: now,
          updatedAt: now,
        ),
      );

      final chat = await insertChat(workspaceId: 'ws-1', targetDir: wsDir);
      await service.sendMessage(
        chat.id,
        const SendChatMessageRequest(text: 'Running in ws'),
      );
      while (!File(p.join(chat.targetPath, 'agent.pid')).existsSync()) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final pid = readPid(chat.targetPath);

      final unreg = await wsService.unregister('ws-1');
      expect(unreg.isSuccess, isTrue);
      await waitUntilDead(pid);
      expect((await chatRepo.getById(chat.id)).isFailure, isTrue);
    },
  );

  test(
    '11. end waits for confirmed process exit even after a clean cancel',
    () async {
      final launcher = RedirectingDuplexLauncher(
        writeScenario(scenarioDir, {
          'steps': [
            {'hangUntilCancel': true},
          ],
        }),
      );
      final manager = makeManager(launcher);
      addTearDown(manager.dispose);

      final chat = await insertChat();
      await manager.send(chat, 'Cancelable');
      while (!File(p.join(chat.targetPath, 'prompt.json')).existsSync()) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final pid = readPid(chat.targetPath);

      final ended = await manager.end(chat.id);
      expect(ended.isSuccess, isTrue);
      expect(isProcessAlive(pid), isFalse);
    },
  );

  test('12. attachments use native ACP blocks when supported and fallback '
      'otherwise', () async {
    final pngBytes = <int>[
      0x89,
      0x50,
      0x4E,
      0x47,
      0x0D,
      0x0A,
      0x1A,
      0x0A,
      0x00,
      0x00,
      0x00,
      0x0D,
    ];
    final pdfBytes = utf8.encode('%PDF-1.7\nhello');
    final txtBytes = utf8.encode('plain text');

    // Case A: full capabilities (image + embeddedContext), empty text.
    final launcherFull = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, {
        'agentCapabilities': {
          'promptCapabilities': {'image': true, 'embeddedContext': true},
        },
        'steps': <Object?>[
          {
            'respond': {'stopReason': 'end_turn'},
          },
        ],
      }),
    );
    final mgrFull = makeManager(launcherFull);
    addTearDown(mgrFull.dispose);

    final chatA = await insertChat();
    final attDirA = folderStore.attachmentsDir(chatA.id);
    Directory(attDirA).createSync(recursive: true);
    final pngPathA = p.join(attDirA, 'a1.png');
    final pdfPathA = p.join(attDirA, 'a2.pdf');
    final txtPathA = p.join(attDirA, 'a3.txt');
    File(pngPathA).writeAsBytesSync(pngBytes);
    File(pdfPathA).writeAsBytesSync(pdfBytes);
    File(txtPathA).writeAsBytesSync(txtBytes);

    final attPng = ChatAttachment(
      id: 'a1',
      chatId: chatA.id,
      fileName: 'shot.png',
      mimeType: 'image/png',
      sizeBytes: pngBytes.length,
      kind: ChatAttachmentKind.image,
      createdAt: now,
    );
    final attPdf = ChatAttachment(
      id: 'a2',
      chatId: chatA.id,
      fileName: 'doc.pdf',
      mimeType: 'application/pdf',
      sizeBytes: pdfBytes.length,
      kind: ChatAttachmentKind.document,
      createdAt: now,
    );
    final attTxt = ChatAttachment(
      id: 'a3',
      chatId: chatA.id,
      fileName: 'note.txt',
      mimeType: 'text/plain',
      sizeBytes: txtBytes.length,
      kind: ChatAttachmentKind.document,
      createdAt: now,
    );

    final doneFull = mgrFull.events.firstWhere(
      (e) => e is ChatEventTurnFinished && e.chatId == chatA.id,
    );
    await mgrFull.send(
      chatA,
      '',
      attachments: [(attPng, pngPathA), (attPdf, pdfPathA), (attTxt, txtPathA)],
      newAttachmentRows: [
        (attPng, 'a1.png'),
        (attPdf, 'a2.pdf'),
        (attTxt, 'a3.txt'),
      ],
    );
    await doneFull;

    final promptFull = jsonDecode(
      File(p.join(chatA.targetPath, 'prompt.json')).readAsStringSync(),
    ) as Map<String, Object?>;
    final blocksFull = promptFull['prompt']! as List<Object?>;
    // Empty text + all native blocks => no text block.
    expect(blocksFull, hasLength(3));
    expect((blocksFull[0]! as Map)['type'], 'image');
    expect((blocksFull[0]! as Map)['data'], base64Encode(pngBytes));
    expect((blocksFull[0]! as Map)['mimeType'], 'image/png');
    expect((blocksFull[1]! as Map)['type'], 'resource');
    expect(
      ((blocksFull[1]! as Map)['resource']! as Map)['blob'],
      base64Encode(pdfBytes),
    );
    expect((blocksFull[2]! as Map)['type'], 'resource');
    expect(((blocksFull[2]! as Map)['resource']! as Map)['text'], 'plain text');
    await mgrFull.end(chatA.id);

    // Case B: empty capabilities => fallback text + additionalDirectories.
    final launcherNone = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, {
        'steps': <Object?>[
          {
            'respond': {'stopReason': 'end_turn'},
          },
        ],
      }),
    );
    final mgrNone = makeManager(launcherNone);
    addTearDown(mgrNone.dispose);
    final targetB = (await folderStore.createScratch('c-2')).valueOrNull!;
    final chatB = Chat(
      id: 'c-2',
      title: '',
      targetKind: ChatTargetKind.scratch,
      targetPath: targetB,
      harnessId: HarnessId.claudeCode,
      fullPermissions: false,
      createdAt: now,
      updatedAt: now,
      lastUsedAt: now,
    );
    await chatRepo.create(chatB);
    final attDirB = folderStore.attachmentsDir(chatB.id);
    Directory(attDirB).createSync(recursive: true);
    final pdfPathB = p.join(attDirB, 'b1.pdf');
    File(pdfPathB).writeAsBytesSync(pdfBytes);
    final attPdfB = ChatAttachment(
      id: 'b1',
      chatId: chatB.id,
      fileName: 'spec.pdf',
      mimeType: 'application/pdf',
      sizeBytes: pdfBytes.length,
      kind: ChatAttachmentKind.document,
      createdAt: now,
    );
    final doneNone = mgrNone.events.firstWhere(
      (e) => e is ChatEventTurnFinished && e.chatId == chatB.id,
    );
    await mgrNone.send(
      chatB,
      'Read this',
      attachments: [(attPdfB, pdfPathB)],
      newAttachmentRows: [(attPdfB, 'b1.pdf')],
    );
    await doneNone;

    final sessionNew = jsonDecode(
      File(p.join(chatB.targetPath, 'session_new.json')).readAsStringSync(),
    ) as Map<String, Object?>;
    expect(
      sessionNew['additionalDirectories'],
      contains(folderStore.attachmentsDir(chatB.id)),
    );
    final promptNone = jsonDecode(
      File(p.join(chatB.targetPath, 'prompt.json')).readAsStringSync(),
    ) as Map<String, Object?>;
    final textBlock = ((promptNone['prompt']! as List).single as Map)['text'];
    expect(textBlock, contains('Read this'));
    expect(textBlock, contains('## Chat attachments'));
    expect(textBlock, contains('- $pdfPathB (spec.pdf)'));
    await mgrNone.end(chatB.id);

    // Case C: mixed capabilities (image only) => image block + pdf fallback.
    final launcherMixed = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, {
        'agentCapabilities': {
          'promptCapabilities': {'image': true, 'embeddedContext': false},
        },
        'steps': <Object?>[
          {
            'respond': {'stopReason': 'end_turn'},
          },
        ],
      }),
    );
    final mgrMixed = makeManager(launcherMixed);
    addTearDown(mgrMixed.dispose);
    final targetC = (await folderStore.createScratch('c-3')).valueOrNull!;
    final chatC = Chat(
      id: 'c-3',
      title: '',
      targetKind: ChatTargetKind.scratch,
      targetPath: targetC,
      harnessId: HarnessId.claudeCode,
      fullPermissions: false,
      createdAt: now,
      updatedAt: now,
      lastUsedAt: now,
    );
    await chatRepo.create(chatC);
    final attDirC = folderStore.attachmentsDir(chatC.id);
    Directory(attDirC).createSync(recursive: true);
    final pngPathC = p.join(attDirC, 'c1.png');
    final pdfPathC = p.join(attDirC, 'c2.pdf');
    File(pngPathC).writeAsBytesSync(pngBytes);
    File(pdfPathC).writeAsBytesSync(pdfBytes);
    final attPngC = attPng.copyWith(id: 'c1', chatId: chatC.id);
    final attPdfC = attPdf.copyWith(id: 'c2', chatId: chatC.id);

    final doneMixed = mgrMixed.events.firstWhere(
      (e) => e is ChatEventTurnFinished && e.chatId == chatC.id,
    );
    await mgrMixed.send(
      chatC,
      'Mixed',
      attachments: [(attPngC, pngPathC), (attPdfC, pdfPathC)],
      newAttachmentRows: [(attPngC, 'c1.png'), (attPdfC, 'c2.pdf')],
    );
    await doneMixed;

    final promptMixed = jsonDecode(
      File(p.join(chatC.targetPath, 'prompt.json')).readAsStringSync(),
    ) as Map<String, Object?>;
    final blocksMixed = promptMixed['prompt']! as List<Object?>;
    expect(blocksMixed, hasLength(2));
    expect((blocksMixed[0]! as Map)['type'], 'text');
    expect((blocksMixed[0]! as Map)['text'], contains('## Chat attachments'));
    expect((blocksMixed[1]! as Map)['type'], 'image');

    // Retry re-sends the same attachments without duplicating DB rows.
    await chatRepo.finishTurn(
      (await chatRepo.getDetail(chatC.id)).valueOrNull!.turns.last.id,
      ChatTurnStatus.failed,
      finishedAt: now,
      errorMessage: 'boom',
    );
    final retryDone = mgrMixed.events.firstWhere(
      (e) => e is ChatEventTurnFinished && e.chatId == chatC.id,
    );
    // Test retry via mgrMixed with newAttachmentRows: const [] (matching
    // ChatService.retry).
    await mgrMixed.send(
      chatC,
      'Mixed',
      attachments: [(attPngC, pngPathC), (attPdfC, pdfPathC)],
    );
    await retryDone;
    final detailAfterRetry = (await chatRepo.getDetail(chatC.id)).valueOrNull!;
    expect(detailAfterRetry.attachments, hasLength(2));
    await mgrMixed.end(chatC.id);
  });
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
  Future<Result<EffectiveExecutionSettings>> effectiveFor(
    String workspaceId,
  ) async => const Success(
    EffectiveExecutionSettings(
      defaultIsolationMode: WorkspaceIsolationMode.direct,
      ignorePatterns: [],
      defaultShell: '/bin/sh',
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _NoActiveRuns implements ActiveRunLookup {
  @override
  Future<Result<Set<String>>> activeTargetFolders(String workspaceId) async =>
      const Success(<String>{});

  @override
  Future<Result<List<({String path, String? branch})>>> preparingWorktrees(
    String workspaceId,
  ) async => const Success([]);
}
