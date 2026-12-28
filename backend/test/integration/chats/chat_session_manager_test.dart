@Timeout(Duration(seconds: 60))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:acp_client/acp_client.dart';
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
import 'package:agentic_hive_backend/src/domain/nodes/antigravity_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/claude_code_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/codex_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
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
    AcpStdioMcpServer? Function(String chatId)? hiveMcpServer,
    void Function(ModelCatalog)? onSessionCatalog,
    DateTime Function()? clock,
  }) => ChatSessionManager(
    chats: chatRepo,
    folders: folderStore,
    profiles: [
      AntigravityNode(
        processLauncher: launcher,
        resultContract: const FileResultContract(),
        agentPromptResolver: const ToolAgentResolver(),
        onSessionCatalog: onSessionCatalog,
      ),
      ClaudeCodeAcpNode(
        processLauncher: launcher,
        resultContract: const FileResultContract(),
        agentPromptResolver: const ToolAgentResolver(),
        onSessionCatalog: onSessionCatalog,
      ),
      CodexAcpNode(
        processLauncher: launcher,
        resultContract: const FileResultContract(),
        agentPromptResolver: const ToolAgentResolver(),
        onSessionCatalog: onSessionCatalog,
      ),
    ],
    idleTimeout: idleTimeout,
    cancelGrace: cancelGrace,
    hiveMcpServer: hiveMcpServer,
    generateId: () => 'id-${++nextId}',
    now: clock ?? () => now,
  );

  ChatService makeChatService(
    ChatSessionManager manager, {
    AgentPromptResolver? agentPrompts,
  }) {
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
        HarnessInfo(
          id: HarnessId.codex,
          displayName: 'Codex',
          status: HarnessStatus.ready,
          adapterStatus: HarnessAdapterStatus.acpInUse,
          checkedAt: now,
        ),
      ]),
      executionSettings: _FakeExecutionSettingsService(),
      sessions: manager,
      agentPrompts: agentPrompts ?? const ToolAgentResolver(),
      generateId: () => 'id-${++nextId}',
      now: () => now,
    );
  }

  Future<Chat> insertChat({
    String? workspaceId,
    Directory? targetDir,
    bool fullPermissions = false,
    HarnessId harnessId = HarnessId.claudeCode,
  }) async {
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
      harnessId: harnessId,
      fullPermissions: fullPermissions,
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
        isA<ChatBlockThought>().having((b) => b.endedAt, 'endedAt', isNull),
      ),
      isA<ChatEventBlockUpserted>().having(
        (e) => e.block,
        'block',
        isA<ChatBlockThought>().having((b) => b.endedAt, 'endedAt', now),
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

  group('the end of a thought is recorded', () {
    Map<String, Object?> update(String kind, String text) => {
      'update': {
        'sessionUpdate': kind,
        'content': {'type': 'text', 'text': text},
      },
    };
    final thought = update('agent_thought_chunk', 'Hmm');
    const toolCall = {
      'update': {
        'sessionUpdate': 'tool_call',
        'toolCallId': 'tc-1',
        'title': 'Read',
      },
    };
    const plan = {
      'update': {
        'sessionUpdate': 'plan',
        'entries': [
          {'content': 'Step 1', 'status': 'in_progress'},
        ],
      },
    };
    const endTurn = {
      'respond': {'stopReason': 'end_turn'},
    };

    // One second passes at every reading, so an end differs from its start.
    DateTime Function() ticking() {
      var time = now;
      return () => time = time.add(const Duration(seconds: 1));
    }

    Future<List<ChatBlock>> storedBlocks(String chatId) async =>
        (await chatRepo.getDetail(chatId)).valueOrNull!.blocks;

    for (final (name, next) in [
      ('a message', update('agent_message_chunk', 'Answer')),
      ('a tool call', toolCall),
      ('a plan', plan),
    ]) {
      test('by $name', () async {
        final launcher = RedirectingDuplexLauncher(
          writeScenario(scenarioDir, {
            'steps': [thought, thought, next, endTurn],
          }),
        );
        final manager = makeManager(launcher, clock: ticking());
        addTearDown(manager.dispose);
        final chat = await insertChat();
        final upserts = <ChatBlock>[];
        final sub = manager.events.listen((event) {
          if (event is ChatEventBlockUpserted) upserts.add(event.block);
        });
        addTearDown(sub.cancel);

        final done = waitTurnFinished(manager.events, chat.id);
        await manager.send(chat, 'Go');
        await done;

        final blocks = await storedBlocks(chat.id);
        final stored = blocks.whereType<ChatBlockThought>().single;
        expect(stored.text, 'HmmHmm');
        expect(stored.endedAt!.isAfter(stored.createdAt), isTrue);
        expect(stored.endedAt!.isAfter(blocks.last.createdAt), isFalse);
        expect(upserts, contains(stored));
      });
    }

    for (final (name, last, status) in [
      ('the end of the turn', endTurn, ChatTurnStatus.completed),
      ('a failure', {'crash': true}, ChatTurnStatus.failed),
    ]) {
      test('by $name', () async {
        final launcher = RedirectingDuplexLauncher(
          writeScenario(scenarioDir, {
            'steps': [thought, last],
          }),
        );
        final manager = makeManager(launcher, clock: ticking());
        addTearDown(manager.dispose);
        final chat = await insertChat();

        final done = waitTurnFinished(manager.events, chat.id);
        await manager.send(chat, 'Go');
        expect((await done).status, status);

        final blocks = await storedBlocks(chat.id);
        expect(blocks.whereType<ChatBlockThought>().single.endedAt, isNotNull);
      });
    }

    for (final (name, end)
        in <(String, Future<void> Function(ChatSessionManager, String))>[
          ('a stop', (manager, chatId) => manager.stop(chatId)),
          ('a backend shutdown', (manager, _) => manager.dispose()),
        ]) {
      test('by $name', () async {
        final launcher = RedirectingDuplexLauncher(
          writeScenario(scenarioDir, {
            'steps': [
              thought,
              {'hangUntilCancel': true},
            ],
          }),
        );
        final manager = makeManager(launcher, clock: ticking());
        addTearDown(manager.dispose);
        final chat = await insertChat();

        final thinking = manager.events.firstWhere(
          (e) => e is ChatEventBlockUpserted && e.block is ChatBlockThought,
        );
        await manager.send(chat, 'Go');
        await thinking;
        await end(manager, chat.id);

        final blocks = await storedBlocks(chat.id);
        expect(blocks.whereType<ChatBlockThought>().single.endedAt, isNotNull);
      });
    }
  });

  group('context compaction', () {
    Map<String, Object?> report(String status, [Map<String, Object?>? more]) =>
        {
          'update': {
            'sessionUpdate': 'compaction_update',
            'compactionId': 'c-1',
            'status': status,
            ...?more,
          },
        };
    Map<String, Object?> chunk(String text) => {
      'update': {
        'sessionUpdate': 'compaction_summary_chunk',
        'compactionId': 'c-1',
        'content': {'type': 'text', 'text': text},
      },
    };
    const endTurn = {
      'respond': {'stopReason': 'end_turn'},
    };

    Future<List<ChatBlockCompaction>> stored() async =>
        (await chatRepo.getDetail('c-1')).valueOrNull!.blocks
            .whereType<ChatBlockCompaction>()
            .toList();

    /// Plays [steps] as one turn. Returns every version of the compaction
    /// block that was broadcast.
    Future<List<ChatBlockCompaction>> play(List<Object?> steps) async {
      final manager = makeManager(
        RedirectingDuplexLauncher(writeScenario(scenarioDir, {'steps': steps})),
      );
      addTearDown(manager.dispose);
      final chat = await insertChat();
      final sent = <ChatBlockCompaction>[];
      final sub = manager.events.listen((event) {
        if (event case ChatEventBlockUpserted(
          :final ChatBlockCompaction block,
        )) {
          sent.add(block);
        }
      });
      addTearDown(sub.cancel);
      final done = waitTurnFinished(manager.events, chat.id);
      await manager.send(chat, '/compact');
      await done;
      return sent;
    }

    test('starts, then ends with the summary the harness sent', () async {
      final sent = await play([
        report('in_progress'),
        chunk('raw '),
        chunk('text'),
        report('completed', {
          'summary': [
            {'type': 'text', 'text': 'Clean summary'},
          ],
        }),
        // Claude Code can repeat the end without the summary.
        report('completed'),
        endTurn,
      ]);

      expect(
        [for (final block in sent) (block.status, block.summary)],
        [
          (ChatCompactionStatus.inProgress, null),
          (ChatCompactionStatus.completed, 'Clean summary'),
        ],
      );
      expect(await stored(), [sent.last]);
    });

    test('uses the streamed summary when the end has none', () async {
      await play([
        report('in_progress'),
        chunk('Streamed '),
        chunk('summary'),
        report('completed'),
        endTurn,
      ]);
      expect((await stored()).single.summary, 'Streamed summary');
    });

    test('has no summary when the harness gives none', () async {
      await play([report('in_progress'), report('completed'), endTurn]);
      final block = (await stored()).single;
      expect(block.status, ChatCompactionStatus.completed);
      expect(block.summary, isNull);
    });

    test('keeps why it failed, without secrets', () async {
      await play([
        report('in_progress'),
        report('failed', {'error': 'Too long, api_key=abc123'}),
        endTurn,
      ]);
      final block = (await stored()).single;
      expect(block.status, ChatCompactionStatus.failed);
      expect(block.error, 'Too long, api_key=[REDACTED]');
    });

    test('a turn that ends or crashes first leaves it cancelled', () async {
      await play([
        report('in_progress'),
        {'crash': true},
      ]);
      expect((await stored()).single.status, ChatCompactionStatus.cancelled);
    });

    test('a harness that reports nothing records nothing', () async {
      await play([endTurn]);
      expect(await stored(), isEmpty);
    });
  });

  group('retry', () {
    const fail = [
      {
        'errorResponse': {'code': -32000, 'message': 'Overloaded'},
      },
    ];

    Future<({ChatSessionManager manager, ChatService service, ChatTurn failed})>
    failedChat(List<Object?> laterTurns, {bool attach = false}) async {
      final manager = makeManager(
        RedirectingDuplexLauncher(
          writeScenario(scenarioDir, {
            'turns': [fail, ...laterTurns],
          }),
        ),
      );
      addTearDown(manager.dispose);
      final service = makeChatService(manager);
      final chat = await insertChat();
      manager.viewed(chat.id, 'v');
      final done = waitTurnFinished(manager.events, chat.id);
      await service.sendMessage(
        chat.id,
        SendChatMessageRequest(
          text: 'Do it',
          attachments: [
            if (attach)
              ChatAttachmentPayload(
                fileName: 'notes.txt',
                mimeType: 'text/plain',
                data: base64Encode(utf8.encode('note')),
              ),
          ],
        ),
      );
      return (manager: manager, service: service, failed: await done);
    }

    test('two requests at once start one turn', () async {
      final (:manager, :service, :failed) = await failedChat([
        [
          {'hangUntilCancel': true},
        ],
      ]);

      final results = await Future.wait([
        service.retry('c-1', failed.id),
        service.retry('c-1', failed.id),
      ]);

      expect(results.where((r) => r.isSuccess), hasLength(1));
      expect(
        results.whereType<FailureResult<ChatTurn>>().single.failure,
        isA<ConflictFailure>(),
      );
      final detail = (await chatRepo.getDetail('c-1')).valueOrNull!;
      expect(detail.turns, hasLength(2));
      await manager.stop('c-1');
    });

    test('a late request for a turn retried since is rejected', () async {
      final (:manager, :service, :failed) = await failedChat([fail]);

      final done = waitTurnFinished(manager.events, 'c-1');
      await service.retry('c-1', failed.id);
      final second = await done;
      expect(second.status, ChatTurnStatus.failed);

      final late = await service.retry('c-1', failed.id);
      expect((late as FailureResult<ChatTurn>).failure, isA<ConflictFailure>());
    });

    test('a retry of a retry sends the message and its attachments, and '
        'stores both once', () async {
      final (:manager, :service, :failed) = await failedChat([
        fail,
        [
          {
            'respond': {'stopReason': 'end_turn'},
          },
        ],
      ], attach: true);

      var last = failed;
      for (var i = 0; i < 2; i++) {
        final done = waitTurnFinished(manager.events, 'c-1');
        expect((await service.retry('c-1', last.id)).isSuccess, isTrue);
        last = await done;
      }
      expect(last.status, ChatTurnStatus.completed);

      final detail = (await chatRepo.getDetail('c-1')).valueOrNull!;
      expect(detail.blocks.whereType<ChatBlockUserMessage>(), hasLength(1));
      expect(detail.attachments, hasLength(1));
      final prompts = readJsonl(detail.chat.targetPath, 'prompts.jsonl');
      expect(prompts, hasLength(3));
      expect(jsonEncode(prompts.last), contains('Do it'));
      expect(jsonEncode(prompts.last), contains('notes.txt'));
    });

    test('a new session does not replay the retried message', () async {
      final (:manager, :service, :failed) = await failedChat([
        [
          {
            'respond': {'stopReason': 'end_turn'},
          },
        ],
      ]);
      await manager.endSession('c-1');
      // The scenario restarts with the process, so its first turn is a failure.
      final done = waitTurnFinished(manager.events, 'c-1');
      await service.retry('c-1', failed.id);
      await done;

      final path = (await chatRepo.getDetail('c-1')).valueOrNull!.chat;
      final prompt = jsonEncode(
        readJsonl(path.targetPath, 'prompts.jsonl').last,
      );
      expect('Do it'.allMatches(prompt), hasLength(1));
    });

    test('the error keeps no secrets', () async {
      final manager = makeManager(
        RedirectingDuplexLauncher(
          writeScenario(scenarioDir, {
            'steps': [
              {
                'errorResponse': {
                  'code': -32000,
                  'message': 'Denied for sk-test-abcdefghijklmnop',
                  'data': {'access_token': 'abc', 'status': 401},
                },
              },
            ],
          }),
        ),
      );
      addTearDown(manager.dispose);
      final chat = await insertChat();
      final done = waitTurnFinished(manager.events, chat.id);
      await manager.send(chat, 'Go');
      expect(
        (await done).errorMessage,
        'Denied for [REDACTED] '
        '{"access_token":"[REDACTED]","status":401}',
      );
    });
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
    final retried = await service.retry(chat.id, t1.id);
    expect(retried.isSuccess, isTrue);
    final t2 = await f2;
    expect(t2.status, ChatTurnStatus.completed);

    final detail = (await chatRepo.getDetail(chat.id)).valueOrNull!;
    final userMessages = detail.blocks
        .whereType<ChatBlockUserMessage>()
        .toList();
    expect(userMessages.single.text, 'Retryable prompt');
    expect(userMessages.single.turnId, t1.id);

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
    final finishedFull = (await doneFull) as ChatEventTurnFinished;
    expect(
      finishedFull.turn.status,
      ChatTurnStatus.completed,
      reason: finishedFull.turn.errorMessage,
    );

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

  test('13a: reopen chain uses session/resume when advertised without replay '
      'or Session restored divider', () async {
    final chat = await insertChat();
    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, {
        'sessionId': 'sess-abc',
        'agentCapabilities': {
          'sessionCapabilities': {'resume': <String, Object?>{}},
        },
        'turns': [
          [
            {
              'update': {
                'sessionUpdate': 'agent_message_chunk',
                'content': {'type': 'text', 'text': 'Hello 1'},
              },
            },
            {
              'respond': {'stopReason': 'end_turn'},
            },
          ],
          [
            {
              'update': {
                'sessionUpdate': 'agent_message_chunk',
                'content': {'type': 'text', 'text': 'Hello 2'},
              },
            },
            {
              'respond': {'stopReason': 'end_turn'},
            },
          ],
        ],
      }),
    );
    final mgr = makeManager(launcher);
    addTearDown(mgr.dispose);

    mgr.viewed(chat.id, 'v1');
    final t1Done = mgr.events.firstWhere(
      (e) => e is ChatEventTurnFinished && e.chatId == chat.id,
    );
    await mgr.send(chat, 'First');
    await t1Done;

    expect(
      (await chatRepo.getExternalSessionId(chat.id)).valueOrNull,
      'sess-abc',
    );

    // Close viewer to kill the first process; clear session_new.json so we can
    // verify the second process does not call session/new.
    mgr.closed(chat.id, 'v1');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final sessionNewFile = File(p.join(chat.targetPath, 'session_new.json'));
    if (sessionNewFile.existsSync()) sessionNewFile.deleteSync();

    // Update scenario turns for the fresh process (promptIndex resets to 0).
    File(p.join(scenarioDir.path, 'scenario.json')).writeAsStringSync(
      jsonEncode({
        'sessionId': 'sess-abc',
        'agentCapabilities': {
          'sessionCapabilities': {'resume': <String, Object?>{}},
        },
        'turns': [
          [
            {
              'update': {
                'sessionUpdate': 'agent_message_chunk',
                'content': {'type': 'text', 'text': 'Hello 2'},
              },
            },
            {
              'respond': {'stopReason': 'end_turn'},
            },
          ],
        ],
      }),
    );

    mgr.viewed(chat.id, 'v1');
    final t2Done = mgr.events.firstWhere(
      (e) => e is ChatEventTurnFinished && e.chatId == chat.id,
    );
    await mgr.send(chat, 'Second');
    await t2Done;

    expect(sessionNewFile.existsSync(), isFalse);
    final resumeLog = File(p.join(chat.targetPath, 'session_resume.jsonl'));
    expect(resumeLog.existsSync(), isTrue);
    expect(resumeLog.readAsStringSync(), contains('sess-abc'));

    final prompt2 = jsonDecode(
      File(p.join(chat.targetPath, 'prompt.json')).readAsStringSync(),
    ) as Map<String, Object?>;
    final prompt2Text =
        ((prompt2['prompt']! as List).first as Map)['text'] as String;
    expect(prompt2Text, isNot(contains('# Conversation so far')));

    final detail = (await chatRepo.getDetail(chat.id)).valueOrNull!;
    expect(detail.blocks.whereType<ChatBlockDivider>(), isEmpty);
    await mgr.end(chat.id);
  });

  test('13b: reopen falls back from resume error to load and discards '
      'loadHistory updates', () async {
    final chat = await insertChat();
    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, {
        'sessionId': 'sess-load-1',
        'agentCapabilities': {
          'loadSession': true,
          'sessionCapabilities': {'resume': <String, Object?>{}},
        },
        'turns': [
          [
            {
              'update': {
                'sessionUpdate': 'agent_message_chunk',
                'content': {'type': 'text', 'text': 'Turn 1 reply'},
              },
            },
            {
              'respond': {'stopReason': 'end_turn'},
            },
          ],
        ],
      }),
    );
    final mgr = makeManager(launcher);
    addTearDown(mgr.dispose);

    mgr.viewed(chat.id, 'v1');
    final t1Done = mgr.events.firstWhere(
      (e) => e is ChatEventTurnFinished && e.chatId == chat.id,
    );
    await mgr.send(chat, 'Turn 1');
    await t1Done;
    mgr.closed(chat.id, 'v1');
    await Future<void>.delayed(const Duration(milliseconds: 200));

    File(p.join(scenarioDir.path, 'scenario.json')).writeAsStringSync(
      jsonEncode({
        'sessionId': 'sess-load-1',
        'agentCapabilities': {
          'loadSession': true,
          'sessionCapabilities': {'resume': <String, Object?>{}},
        },
        'resumeError': {'code': -32000, 'message': 'resume unsupported'},
        'loadHistory': [
          {
            'sessionUpdate': 'agent_message_chunk',
            'content': {'type': 'text', 'text': 'STALE HISTORY'},
          },
          {
            'sessionUpdate': 'tool_call',
            'toolCallId': 'stale-tc',
            'title': 'Stale tool',
            'status': 'completed',
          },
        ],
        'turns': [
          [
            {
              'update': {
                'sessionUpdate': 'agent_message_chunk',
                'content': {'type': 'text', 'text': 'Turn 2 reply'},
              },
            },
            {
              'respond': {'stopReason': 'end_turn'},
            },
          ],
        ],
      }),
    );

    mgr.viewed(chat.id, 'v1');
    final t2Done = mgr.events.firstWhere(
      (e) => e is ChatEventTurnFinished && e.chatId == chat.id,
    );
    await mgr.send(chat, 'Turn 2');
    await t2Done;

    expect(
      File(p.join(chat.targetPath, 'session_load.jsonl')).existsSync(),
      isTrue,
    );
    final detail = (await chatRepo.getDetail(chat.id)).valueOrNull!;
    // Only Turn 1 (user + agent) and Turn 2 (user + agent) blocks exist.
    expect(detail.blocks, hasLength(4));
    expect(detail.blocks.whereType<ChatBlockToolCall>(), isEmpty);
    expect(
      detail.blocks.whereType<ChatBlockAgentMessage>().map((b) => b.markdown),
      ['Turn 1 reply', 'Turn 2 reply'],
    );
    final prompt2 = jsonDecode(
      File(p.join(chat.targetPath, 'prompt.json')).readAsStringSync(),
    ) as Map<String, Object?>;
    expect(
      ((prompt2['prompt']! as List).first as Map)['text'] as String,
      isNot(contains('# Conversation so far')),
    );
    await mgr.end(chat.id);
  });

  test('13c & 13d: first turn has no replay/divider; reopen with neither '
      'resume nor load uses session/new with replay and Session restored '
      'divider before user message', () async {
    final chat = await insertChat();
    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, {
        'sessionId': 'sess-new-1',
        'turns': [
          [
            {
              'update': {
                'sessionUpdate': 'agent_message_chunk',
                'content': {'type': 'text', 'text': 'First reply'},
              },
            },
            {
              'respond': {'stopReason': 'end_turn'},
            },
          ],
        ],
      }),
    );
    final mgr = makeManager(launcher);
    addTearDown(mgr.dispose);

    mgr.viewed(chat.id, 'v1');
    final t1Done = mgr.events.firstWhere(
      (e) => e is ChatEventTurnFinished && e.chatId == chat.id,
    );
    await mgr.send(chat, 'First question');
    await t1Done;

    // 13d: first turn has no replay and no divider, externalSessionId stored.
    final prompt1 = jsonDecode(
      File(p.join(chat.targetPath, 'prompt.json')).readAsStringSync(),
    ) as Map<String, Object?>;
    expect(
      ((prompt1['prompt']! as List).first as Map)['text'] as String,
      'First question',
    );
    expect(
      (await chatRepo.getDetail(chat.id)).valueOrNull!.blocks
          .whereType<ChatBlockDivider>(),
      isEmpty,
    );
    expect(
      (await chatRepo.getExternalSessionId(chat.id)).valueOrNull,
      'sess-new-1',
    );

    mgr.closed(chat.id, 'v1');
    await Future<void>.delayed(const Duration(milliseconds: 200));

    File(p.join(scenarioDir.path, 'scenario.json')).writeAsStringSync(
      jsonEncode({
        'sessionId': 'sess-new-2',
        'turns': [
          [
            {
              'update': {
                'sessionUpdate': 'agent_message_chunk',
                'content': {'type': 'text', 'text': 'Second reply'},
              },
            },
            {
              'respond': {'stopReason': 'end_turn'},
            },
          ],
        ],
      }),
    );

    final emitted = <ChatEventPayload>[];
    final sub = mgr.events.listen(emitted.add);
    addTearDown(sub.cancel);

    mgr.viewed(chat.id, 'v1');
    final t2Done = mgr.events.firstWhere(
      (e) => e is ChatEventTurnFinished && e.chatId == chat.id,
    );
    await mgr.send(chat, 'Follow up');
    await t2Done;

    final prompt2 = jsonDecode(
      File(p.join(chat.targetPath, 'prompt.json')).readAsStringSync(),
    ) as Map<String, Object?>;
    final prompt2Text =
        ((prompt2['prompt']! as List).first as Map)['text'] as String;
    expect(prompt2Text, contains('# Conversation so far'));
    expect(prompt2Text, contains('First question'));
    expect(prompt2Text, contains('First reply'));
    expect(prompt2Text, endsWith('Follow up'));

    final detail = (await chatRepo.getDetail(chat.id)).valueOrNull!;
    final dividers = detail.blocks.whereType<ChatBlockDivider>().toList();
    expect(dividers, hasLength(1));
    final restored = dividers.single;
    expect(restored.kind, ChatDividerKind.sessionRestored);
    expect(restored.turnId, isNull);
    expect(restored.label, isNull);
    final turn2User = detail.blocks.whereType<ChatBlockUserMessage>().last;
    expect(restored.sequence, lessThan(turn2User.sequence));

    expect(
      emitted.whereType<ChatEventBlockUpserted>().any(
        (e) => e.block == restored,
      ),
      isTrue,
    );
    expect(
      (await chatRepo.getExternalSessionId(chat.id)).valueOrNull,
      'sess-new-2',
    );
    await mgr.end(chat.id);
  });

  test('14: model/effort change applies live via set_config_option without '
      'reset/divider; null ends session; error ends session but returns '
      'success', () async {
    final chat = await insertChat();
    final configOptions = [
      {
        'id': 'model',
        'name': 'Model',
        'category': 'model',
        'type': 'select',
        'currentValue': 'sonnet',
        'options': [
          {'value': 'sonnet', 'name': 'Sonnet'},
          {'value': 'opus', 'name': 'Opus'},
        ],
      },
      {
        'id': 'reasoning',
        'name': 'Reasoning',
        'category': 'thought_level',
        'type': 'select',
        'currentValue': 'medium',
        'options': [
          {'value': 'medium', 'name': 'Medium'},
          {'value': 'high', 'name': 'High'},
        ],
      },
    ];
    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, {
        'sessionId': 'sess-live',
        'agentCapabilities': {
          'sessionCapabilities': {'resume': <String, Object?>{}},
        },
        'configOptions': configOptions,
        'setConfigErrors': {
          'bad-model': {'code': -32000, 'message': 'rejected'},
        },
        'steps': [
          {
            'respond': {'stopReason': 'end_turn'},
          },
        ],
      }),
    );
    final mgr = makeManager(launcher);
    addTearDown(mgr.dispose);
    final service = makeChatService(mgr, agentPrompts: _IdAgentResolver());

    mgr.viewed(chat.id, 'v1');
    final t1Done = waitTurnFinished(mgr.events, chat.id);
    await mgr.send(chat, 'Hi');
    await t1Done;

    final pid1 = readPid(chat.targetPath);
    final sessionNewFile = File(p.join(chat.targetPath, 'session_new.json'))
      ..deleteSync();

    final updated = await service.updateSettings(
      chat.id,
      const UpdateChatSettingsRequest(
        harnessId: HarnessId.claudeCode,
        model: 'opus',
        effort: 'high',
        fullPermissions: false,
      ),
    );
    expect(updated.isSuccess, isTrue);
    expect(updated.valueOrNull!.model, 'opus');
    expect(updated.valueOrNull!.effort, 'high');
    expect(isProcessAlive(pid1), isTrue);
    expect(sessionNewFile.existsSync(), isFalse);

    final setConfigs = readJsonl(
      chat.targetPath,
      'set_config.jsonl',
    ).cast<Map<String, Object?>>();
    expect(setConfigs.map((m) => m['value']), containsAll(['opus', 'high']));
    expect(
      (await chatRepo.getDetail(chat.id)).valueOrNull!.blocks
          .whereType<ChatBlockDivider>(),
      isEmpty,
    );

    // Rejected live model -> ends session, still returns Success.
    final rejectedRes = await service.updateSettings(
      chat.id,
      const UpdateChatSettingsRequest(
        harnessId: HarnessId.claudeCode,
        model: 'bad-model',
        effort: 'high',
        fullPermissions: false,
      ),
    );
    expect(rejectedRes.isSuccess, isTrue);
    await waitUntilDead(pid1);
    expect(mgr.isLive(chat.id), isFalse);

    // Start another live session, then set model to null ("Harness default").
    final t2Done = waitTurnFinished(mgr.events, chat.id);
    await service.sendMessage(
      chat.id,
      const SendChatMessageRequest(text: 'Next'),
    );
    final t2 = await t2Done;
    final pid2 = readPid(chat.targetPath);
    expect(
      mgr.isLive(chat.id),
      isTrue,
      reason: 't2 status=${t2.status}, error=${t2.errorMessage}',
    );

    final clearedModel = await service.updateSettings(
      chat.id,
      const UpdateChatSettingsRequest(
        harnessId: HarnessId.claudeCode,
        effort: 'high',
        fullPermissions: false,
      ),
    );
    expect(clearedModel.isSuccess, isTrue);
    await waitUntilDead(pid2);
    expect(mgr.isLive(chat.id), isFalse);
    // externalSessionId is preserved so the next turn resumes.
    expect(
      (await chatRepo.getExternalSessionId(chat.id)).valueOrNull,
      'sess-live',
    );
    await mgr.end(chat.id);
  });

  test('15: harness/agent switch ends session, clears externalSessionId, adds '
      'divider, and replays with new agent prompt', () async {
    final agentsDir = Directory(p.join(tempDir.path, 'agents'))..createSync();
    File(p.join(agentsDir.path, 'agent-a.md')).writeAsStringSync(
      '---\nname: Agent A\ndescription: First\n---\nPROMPT_A_SECRET\n',
    );
    File(p.join(agentsDir.path, 'agent-b.md')).writeAsStringSync(
      '---\nname: Agent B\ndescription: Second\n---\nPROMPT_B_SECRET\n',
    );

    final target = (await folderStore.createScratch('c-switch')).valueOrNull!;
    final chat = Chat(
      id: 'c-switch',
      title: '',
      targetKind: ChatTargetKind.scratch,
      targetPath: target,
      harnessId: HarnessId.claudeCode,
      agentId: 'agent-a',
      fullPermissions: false,
      createdAt: now,
      updatedAt: now,
      lastUsedAt: now,
    );
    await chatRepo.create(chat);

    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, {
        'sessionId': 'sess-a',
        'agentCapabilities': {
          'sessionCapabilities': {'resume': <String, Object?>{}},
        },
        'steps': [
          {
            'update': {
              'sessionUpdate': 'agent_message_chunk',
              'content': {'type': 'text', 'text': 'Reply A'},
            },
          },
          {
            'respond': {'stopReason': 'end_turn'},
          },
        ],
      }),
    );
    final mgr = makeManager(launcher);
    addTearDown(mgr.dispose);
    final service = makeChatService(mgr, agentPrompts: _IdAgentResolver());

    mgr.viewed(chat.id, 'v1');
    final t1Done = waitTurnFinished(mgr.events, chat.id);
    await service.sendMessage(
      chat.id,
      const SendChatMessageRequest(text: 'Hello A'),
    );
    await t1Done;
    final pidA = readPid(chat.targetPath);

    final emitted = <ChatEventPayload>[];
    final sub = mgr.events.listen(emitted.add);
    addTearDown(sub.cancel);

    final switched = await service.updateSettings(
      chat.id,
      const UpdateChatSettingsRequest(
        harnessId: HarnessId.claudeCode,
        agentId: 'agent-b',
        fullPermissions: false,
      ),
    );
    expect(switched.isSuccess, isTrue);
    await waitUntilDead(pidA);
    expect(mgr.isLive(chat.id), isFalse);
    expect((await chatRepo.getExternalSessionId(chat.id)).valueOrNull, isNull);

    final afterSwitchDetail = (await chatRepo.getDetail(chat.id)).valueOrNull!;
    final agentDivider = afterSwitchDetail.blocks
        .whereType<ChatBlockDivider>()
        .single;
    expect(agentDivider.kind, ChatDividerKind.agentChanged);
    expect(agentDivider.label, 'Agent B');
    expect(
      emitted.whereType<ChatEventBlockUpserted>().any(
        (e) => e.block == agentDivider,
      ),
      isTrue,
    );

    // Next message must call session/new (not session/resume) with B prompt +
    // replay + text, without A's prompt or a Session restored divider.
    final t2Done = waitTurnFinished(mgr.events, chat.id);
    await service.sendMessage(
      chat.id,
      const SendChatMessageRequest(text: 'Hello B'),
    );
    await t2Done;

    expect(
      File(p.join(chat.targetPath, 'session_resume.jsonl')).existsSync(),
      isFalse,
    );
    final promptB = jsonDecode(
      File(p.join(chat.targetPath, 'prompt.json')).readAsStringSync(),
    ) as Map<String, Object?>;
    final promptBText =
        ((promptB['prompt']! as List).first as Map)['text'] as String;
    expect(promptBText, contains('PROMPT_agent-b'));
    expect(promptBText, isNot(contains('PROMPT_agent-a')));
    expect(promptBText, contains('# Conversation so far'));
    expect(promptBText, contains('Hello A'));
    expect(promptBText, endsWith('Hello B'));

    // Viewers were kept across switch, so session stays alive.
    expect(mgr.isLive(chat.id), isTrue);
    final detail2 = (await chatRepo.getDetail(chat.id)).valueOrNull!;
    expect(
      detail2.blocks.whereType<ChatBlockDivider>().where(
        (d) => d.kind == ChatDividerKind.sessionRestored,
      ),
      isEmpty,
    );

    // Clear agent -> divider label is null, prompt has no agent prompt.
    final clearedAgent = await service.updateSettings(
      chat.id,
      const UpdateChatSettingsRequest(
        harnessId: HarnessId.claudeCode,
        fullPermissions: false,
      ),
    );
    expect(clearedAgent.isSuccess, isTrue);
    final clearedDivider = (await chatRepo.getDetail(chat.id))
        .valueOrNull!
        .blocks
        .whereType<ChatBlockDivider>()
        .last;
    expect(clearedDivider.kind, ChatDividerKind.agentChanged);
    expect(clearedDivider.label, isNull);

    // Harness switch -> harnessChanged divider with displayName.
    final switchedHarness = await service.updateSettings(
      chat.id,
      const UpdateChatSettingsRequest(
        harnessId: HarnessId.codex,
        fullPermissions: false,
      ),
    );
    expect(switchedHarness.isSuccess, isTrue);
    final harnessDivider = (await chatRepo.getDetail(chat.id))
        .valueOrNull!
        .blocks
        .whereType<ChatBlockDivider>()
        .last;
    expect(harnessDivider.kind, ChatDividerKind.harnessChanged);
    expect(harnessDivider.label, 'Codex');

    await mgr.end(chat.id);
  });

  test('16: updateSettings is rejected with ConflictFailure during running '
      'turn', () async {
    final chat = await insertChat();
    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, {
        'steps': [
          {'hang': true},
        ],
      }),
    );
    final mgr = makeManager(launcher, cancelGrace: const Duration(seconds: 1));
    addTearDown(mgr.dispose);
    final service = makeChatService(mgr);

    await service.sendMessage(
      chat.id,
      const SendChatMessageRequest(text: 'Hanging turn'),
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));

    final rejected = await service.updateSettings(
      chat.id,
      const UpdateChatSettingsRequest(
        harnessId: HarnessId.codex,
        model: 'gpt-5',
        effort: 'high',
        fullPermissions: true,
      ),
    );
    expect(rejected.failureOrNull, isA<ConflictFailure>());

    final stored = (await chatRepo.getById(chat.id)).valueOrNull!;
    expect(stored.harnessId, HarnessId.claudeCode);
    expect(
      (await chatRepo.getDetail(chat.id)).valueOrNull!.blocks
          .whereType<ChatBlockDivider>(),
      isEmpty,
    );

    await mgr.end(chat.id);
  });

  group('permissions and ask_human', () {
    Map<String, Object?> permRequest({
      String title = 'Edit file',
      String kind = 'edit',
      Map<String, Object?>? rawInput,
    }) => <String, Object?>{
      'method': 'session/request_permission',
      'params': <String, Object?>{
        'sessionId': 'sess-1',
        'toolCall': <String, Object?>{
          'title': title,
          'kind': kind,
          'rawInput': ?rawInput,
        },
        'options': const [
          {
            'optionId': 'opt-allow-once',
            'name': 'Allow once',
            'kind': 'allow_once',
          },
          {
            'optionId': 'opt-reject-once',
            'name': 'Reject once',
            'kind': 'reject_once',
          },
        ],
      },
    };

    List<Map<String, Object?>> readReplies(String cwd) {
      final file = File(p.join(cwd, 'replies.jsonl'));
      if (!file.existsSync()) return const [];
      return [
        for (final line in file.readAsLinesSync())
          if (line.trim().isNotEmpty) jsonDecode(line) as Map<String, Object?>,
      ];
    }

    test('1: full off unknown tool emits permissionRequested and '
        'answerPermission completes it', () async {
      final chat = await insertChat();
      final launcher = RedirectingDuplexLauncher(
        writeScenario(scenarioDir, {
          'steps': [
            {
              'request': permRequest(
                title: 'Write main.dart',
                rawInput: const {'path': 'main.dart'},
              ),
            },
            {
              'update': {
                'sessionUpdate': 'agent_message_chunk',
                'content': {'type': 'text', 'text': 'Done'},
              },
            },
            {
              'respond': {'stopReason': 'end_turn'},
            },
          ],
        }),
      );
      final mgr = makeManager(launcher)..viewed(chat.id, 'v-1');

      final requested = Completer<ChatEventPermissionRequested>();
      final resolved = Completer<ChatEventPermissionResolved>();
      final finished = Completer<ChatEventTurnFinished>();
      final sub = mgr.events.listen((event) {
        switch (event) {
          case ChatEventPermissionRequested():
            if (!requested.isCompleted) requested.complete(event);
          case ChatEventPermissionResolved():
            if (!resolved.isCompleted) resolved.complete(event);
          case ChatEventTurnFinished():
            if (!finished.isCompleted) finished.complete(event);
          default:
            break;
        }
      });
      addTearDown(sub.cancel);

      await mgr.send(chat, 'Edit please');
      final reqEvent = await requested.future;
      expect(reqEvent.toolTitle, 'Write main.dart');
      expect(reqEvent.toolKind, 'edit');
      expect(reqEvent.details, contains('main.dart'));
      expect(reqEvent.options.map((o) => o.name), [
        'Allow once',
        'Reject once',
      ]);
      expect(mgr.pendingRequests(chat.id), [reqEvent]);

      final ans = mgr.answerPermission(
        chat.id,
        reqEvent.requestId,
        'opt-allow-once',
      );
      expect(ans.isSuccess, isTrue);

      final resEvent = await resolved.future;
      expect(resEvent.requestId, reqEvent.requestId);
      expect(resEvent.optionId, 'opt-allow-once');

      final finEvent = await finished.future;
      expect(finEvent.turn.status, ChatTurnStatus.completed);

      final replies = readReplies(chat.targetPath);
      expect(replies, hasLength(1));
      expect(replies.first['result'], {
        'outcome': {'outcome': 'selected', 'optionId': 'opt-allow-once'},
      });

      await mgr.end(chat.id);
    });

    test('a form request waits for the answer and records it with '
        'sensitive values hidden', () async {
      final chat = await insertChat();
      final launcher = RedirectingDuplexLauncher(
        writeScenario(scenarioDir, {
          'steps': [
            {
              'request': {
                'method': 'elicitation/create',
                'params': {
                  'sessionId': 'sess-1',
                  'mode': 'form',
                  'message': 'Sign in',
                  'requestedSchema': {
                    'type': 'object',
                    'properties': {
                      'user': {'type': 'string', 'title': 'User'},
                      'password': {'type': 'string', 'title': 'Password'},
                    },
                    'required': ['user'],
                  },
                },
              },
            },
            {
              'respond': {'stopReason': 'end_turn'},
            },
          ],
        }),
      );
      final mgr = makeManager(launcher)..viewed(chat.id, 'v-1');

      final requested = Completer<ChatEventFormRequested>();
      final finished = Completer<ChatEventTurnFinished>();
      final sub = mgr.events.listen((event) {
        if (event is ChatEventFormRequested && !requested.isCompleted) {
          requested.complete(event);
        } else if (event is ChatEventTurnFinished && !finished.isCompleted) {
          finished.complete(event);
        }
      });
      addTearDown(sub.cancel);

      await mgr.send(chat, 'Log in');
      final form = await requested.future;
      expect(form.fields.map((f) => f.name), ['user', 'password']);
      expect(mgr.pendingRequests(chat.id), [form]);

      final missing = await mgr.answerForm(
        chat.id,
        form.formId,
        const AnswerChatFormRequest(action: ChatFormAction.submitted),
      );
      expect(missing.failureOrNull, isA<ValidationFailure>());

      final answered = await mgr.answerForm(
        chat.id,
        form.formId,
        const AnswerChatFormRequest(
          action: ChatFormAction.submitted,
          values: {'user': 'ana', 'password': 'hunter2'},
        ),
      );
      expect(answered.isSuccess, isTrue);
      await finished.future;

      expect(readReplies(chat.targetPath).single['result'], {
        'action': 'accept',
        'content': {'user': 'ana', 'password': 'hunter2'},
      });
      final record = (await chatRepo.getDetail(chat.id)).valueOrNull!.blocks
          .whereType<ChatBlockFormResponse>()
          .single;
      expect(record.action, ChatFormAction.submitted);
      expect(record.entries.last.sensitive, isTrue);
      expect(record.entries.last.value, isEmpty);
      expect(jsonEncode(record.toJson()), isNot(contains('hunter2')));

      await mgr.end(chat.id);
    });

    test('a native harness question waits on the question route and records '
        'the answer', () async {
      final chat = await insertChat();
      final launcher = RedirectingDuplexLauncher(
        writeScenario(scenarioDir, {
          'steps': [
            {
              'request': {
                'method': 'elicitation/create',
                'params': {
                  'sessionId': 'sess-1',
                  'mode': 'form',
                  'message': 'Please answer.',
                  'requestedSchema': {
                    'type': 'object',
                    'properties': {
                      'question_0': {
                        'type': 'string',
                        'title': 'Color',
                        'description': 'Which color?',
                        'oneOf': [
                          {'const': 'red', 'title': 'red'},
                          {'const': 'blue', 'title': 'blue'},
                        ],
                      },
                    },
                  },
                },
              },
            },
            {
              'respond': {'stopReason': 'end_turn'},
            },
          ],
        }),
      );
      final mgr = makeManager(launcher)..viewed(chat.id, 'v-1');

      final requested = Completer<ChatEventQuestionRequested>();
      final finished = Completer<ChatEventTurnFinished>();
      final sub = mgr.events.listen((event) {
        if (event is ChatEventQuestionRequested && !requested.isCompleted) {
          requested.complete(event);
        } else if (event is ChatEventTurnFinished && !finished.isCompleted) {
          finished.complete(event);
        }
      });
      addTearDown(sub.cancel);

      await mgr.send(chat, 'Pick one');
      final question = await requested.future;
      expect(question.questions.single.question, 'Which color?');
      expect(mgr.pendingRequests(chat.id), [question]);

      final answered = await mgr.answerQuestion(chat.id, question.questionId, [
        'red',
      ]);
      expect(answered.isSuccess, isTrue);
      await finished.future;

      expect(readReplies(chat.targetPath).single['result'], {
        'action': 'accept',
        'content': {'question_0': 'red'},
      });
      final record = (await chatRepo.getDetail(chat.id)).valueOrNull!.blocks
          .whereType<ChatBlockFormResponse>()
          .single;
      expect(record.entries.single.value, 'red');
      expect(mgr.pendingRequests(chat.id), isEmpty);

      await mgr.end(chat.id);
    });

    test('2: agent deniedTools rejects and allowedTools allows without '
        'emitting event', () async {
      final chat = await insertChat();
      final launcher = RedirectingDuplexLauncher(
        writeScenario(scenarioDir, {
          'steps': [
            {'request': permRequest(title: 'bash', kind: 'execute')},
            {'request': permRequest(title: 'Read', kind: 'read')},
            {
              'respond': {'stopReason': 'end_turn'},
            },
          ],
        }),
      );
      final mgr = makeManager(launcher)..viewed(chat.id, 'v-1');

      final permEvents = <ChatEventPayload>[];
      final finished = Completer<ChatEventTurnFinished>();
      final sub = mgr.events.listen((event) {
        if (event is ChatEventPermissionRequested) {
          permEvents.add(event);
        } else if (event is ChatEventTurnFinished && !finished.isCompleted) {
          finished.complete(event);
        }
      });
      addTearDown(sub.cancel);

      await mgr.send(
        chat,
        'Run tools',
        agent: const ResolvedAgent(
          prompt: 'Agent',
          allowedTools: ['Read'],
          deniedTools: ['bash'],
        ),
      );
      await finished.future;

      expect(permEvents, isEmpty);
      final replies = readReplies(chat.targetPath);
      expect(replies, hasLength(2));
      expect(replies[0]['result'], {
        'outcome': {'outcome': 'selected', 'optionId': 'opt-reject-once'},
      });
      expect(replies[1]['result'], {
        'outcome': {'outcome': 'selected', 'optionId': 'opt-allow-once'},
      });

      await mgr.end(chat.id);
    });

    test(
      '3: setFullPermissions(true) during a turn auto-allows the next request',
      () async {
        final chat = await insertChat();
        final launcher = RedirectingDuplexLauncher(
          writeScenario(scenarioDir, {
            'steps': [
              {'request': permRequest(title: 'First tool')},
              {'request': permRequest(title: 'Second tool')},
              {
                'respond': {'stopReason': 'end_turn'},
              },
            ],
          }),
        );
        final mgr = makeManager(launcher)..viewed(chat.id, 'v-1');

        final permEvents = <ChatEventPermissionRequested>[];
        final firstReq = Completer<ChatEventPermissionRequested>();
        final finished = Completer<ChatEventTurnFinished>();
        final sub = mgr.events.listen((event) {
          if (event is ChatEventPermissionRequested) {
            permEvents.add(event);
            if (!firstReq.isCompleted) firstReq.complete(event);
          } else if (event is ChatEventTurnFinished && !finished.isCompleted) {
            finished.complete(event);
          }
        });
        addTearDown(sub.cancel);

        await mgr.send(chat, 'Two tools');
        final req1 = await firstReq.future;
        mgr.setFullPermissions(chat.id, true);
        expect(
          mgr
              .answerPermission(chat.id, req1.requestId, 'opt-allow-once')
              .isSuccess,
          isTrue,
        );

        await finished.future;
        expect(permEvents, hasLength(1));
        final replies = readReplies(chat.targetPath);
        expect(replies, hasLength(2));
        expect(replies[1]['result'], {
          'outcome': {'outcome': 'selected', 'optionId': 'opt-allow-once'},
        });

        await mgr.end(chat.id);
      },
    );

    test('4: stop while permission pending sends cancelled and finishes within '
        'grace period', () async {
      final chat = await insertChat();
      final launcher = RedirectingDuplexLauncher(
        writeScenario(scenarioDir, {
          'steps': [
            {
              'requests': [permRequest(title: 'Slow tool')],
            },
            {
              'respond': {'stopReason': 'cancelled'},
            },
          ],
        }),
      );
      final mgr = makeManager(launcher)..viewed(chat.id, 'v-1');

      final requested = Completer<ChatEventPermissionRequested>();
      final resolved = Completer<ChatEventPermissionResolved>();
      final sub = mgr.events.listen((event) {
        if (event is ChatEventPermissionRequested && !requested.isCompleted) {
          requested.complete(event);
        } else if (event is ChatEventPermissionResolved &&
            !resolved.isCompleted) {
          resolved.complete(event);
        }
      });
      addTearDown(sub.cancel);

      await mgr.send(chat, 'Wait for perm');
      await requested.future;

      final sw = Stopwatch()..start();
      final stopped = await mgr.stop(chat.id);
      sw.stop();

      expect(stopped.valueOrNull?.status, ChatTurnStatus.cancelled);
      expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
      final resEvent = await resolved.future;
      expect(resEvent.optionId, isNull);
      final replies = readReplies(chat.targetPath);
      expect(replies, hasLength(1));
      expect(replies.first['result'], {
        'outcome': {'outcome': 'cancelled'},
      });

      await mgr.end(chat.id);
    });

    test(
      '5: askHuman round-trip, no-turn conflict, and stop cancellation',
      () async {
        final chat = await insertChat();
        final launcher = RedirectingDuplexLauncher(
          writeScenario(scenarioDir, {
            'steps': [
              {'hangUntilCancel': true},
            ],
          }),
        );
        final mgr = makeManager(launcher)..viewed(chat.id, 'v-1');

        final noTurn = await mgr.askHuman(chat.id, const [
          Question(question: 'No turn?'),
        ]);
        expect(noTurn.failureOrNull, isA<ConflictFailure>());

        final qRequested = Completer<ChatEventQuestionRequested>();
        final qResolved = Completer<ChatEventQuestionResolved>();
        final sub = mgr.events.listen((event) {
          if (event is ChatEventQuestionRequested && !qRequested.isCompleted) {
            qRequested.complete(event);
          } else if (event is ChatEventQuestionResolved &&
              !qResolved.isCompleted) {
            qResolved.complete(event);
          }
        });
        addTearDown(sub.cancel);

        await mgr.send(chat, 'Ask me');
        final askFuture = mgr.askHuman(chat.id, const [
          Question(question: 'Color?', suggestions: ['Red', 'Blue']),
        ]);
        final qEvent = await qRequested.future;
        expect(mgr.pendingRequests(chat.id), [qEvent]);

        final ansRes = await mgr.answerQuestion(chat.id, qEvent.questionId, [
          'Blue',
        ]);
        expect(ansRes.isSuccess, isTrue);
        final askResult = await askFuture;
        expect(askResult.valueOrNull, contains('Blue'));
        await qResolved.future;

        // Now ask again and stop the turn mid-question.
        final qRequested2 = Completer<ChatEventQuestionRequested>();
        final sub2 = mgr.events.listen((event) {
          if (event is ChatEventQuestionRequested && !qRequested2.isCompleted) {
            qRequested2.complete(event);
          }
        });
        addTearDown(sub2.cancel);
        final askFuture2 = mgr.askHuman(chat.id, const [
          Question(question: 'Second?'),
        ]);
        await qRequested2.future;
        await mgr.stop(chat.id);
        final stoppedAsk = await askFuture2;
        expect(stoppedAsk.failureOrNull, isA<ConflictFailure>());

        await mgr.end(chat.id);
      },
    );

    test(
      '6: session_new receives hive mcpServer with HIVE_CHAT_ID and --chat-id',
      () async {
        final chat = await insertChat();
        final launcher = RedirectingDuplexLauncher(
          writeScenario(scenarioDir, {
            'steps': <Object?>[
              {
                'respond': {'stopReason': 'end_turn'},
              },
            ],
          }),
        );
        final mgr = makeManager(
          launcher,
          hiveMcpServer: (chatId) => AcpStdioMcpServer(
            name: 'hive',
            command: 'dart',
            args: [
              'run',
              'bin/hive_mcp.dart',
              '--socket',
              '/tmp/s.sock',
              '--chat-id',
              chatId,
            ],
            env: {'HIVE_SOCKET_PATH': '/tmp/s.sock', 'HIVE_CHAT_ID': chatId},
          ),
        )..viewed(chat.id, 'v-1');

        final finished = Completer<ChatEventTurnFinished>();
        final sub = mgr.events.listen((event) {
          if (event is ChatEventTurnFinished && !finished.isCompleted) {
            finished.complete(event);
          }
        });
        addTearDown(sub.cancel);

        await mgr.send(chat, 'Hello');
        await finished.future;

        final sessionNew = jsonDecode(
          File(p.join(chat.targetPath, 'session_new.json')).readAsStringSync(),
        ) as Map<String, Object?>;
        final servers = sessionNew['mcpServers']! as List<Object?>;
        expect(servers, hasLength(1));
        final hive = servers.first! as Map<String, Object?>;
        expect(hive['name'], 'hive');
        expect(hive['args'], containsAll(['--chat-id', chat.id]));
        final envList = hive['env']! as List<Object?>;
        expect(
          envList,
          containsAll([
            {'name': 'HIVE_CHAT_ID', 'value': chat.id},
          ]),
        );
        expect(
          envList.where((e) => (e! as Map)['name'] == 'HIVE_RUN_ID'),
          isEmpty,
        );
        expect(
          launcher.invocations.single.environment,
          containsPair('CLAUDE_CODE_MCP_TOOL_IDLE_TIMEOUT', '0'),
        );

        await mgr.end(chat.id);
      },
    );

    test('6b: an Antigravity chat reads its hive server from the chat folder '
        'and is told its name', () async {
      final chat = await insertChat(harnessId: HarnessId.antigravity);
      final launcher = RedirectingDuplexLauncher(
        writeScenario(scenarioDir, {
          'steps': <Object?>[
            {
              'respond': {'stopReason': 'end_turn'},
            },
          ],
        }),
      );
      final mgr = makeManager(
        launcher,
        hiveMcpServer: (chatId) => AcpStdioMcpServer(
          name: 'hive',
          command: 'hive-mcp',
          args: ['--chat-id', chatId],
        ),
      )..viewed(chat.id, 'v-1');
      final finished = mgr.events.firstWhere(
        (event) => event is ChatEventTurnFinished,
      );

      await mgr.send(chat, 'Hello');
      await finished;

      final mcpDir = p.join(chatsDir.path, chat.id, 'mcp');
      expect(
        launcher.invocations.single.arguments,
        containsAllInOrder(['--add-dir', mcpDir]),
      );
      final config = jsonDecode(
        File(p.join(mcpDir, '.agents', 'mcp_config.json')).readAsStringSync(),
      ) as Map<String, Object?>;
      final server =
          (config['mcpServers']! as Map<String, Object?>)['hive_session']!
              as Map<String, Object?>;
      expect(server['args'], ['--chat-id', chat.id]);
      expect(server['timeoutSeconds'], -1);
      expect(
        File(p.join(chat.targetPath, 'prompt.json')).readAsStringSync(),
        contains('`hive_session`'),
      );
      await mgr.end(chat.id);
    });

    test(
      '7: bypass session respawns when fullPermissions is turned off',
      () async {
        final chat = await insertChat(fullPermissions: true);
        final launcher = RedirectingDuplexLauncher(
          writeScenario(scenarioDir, {
            'turns': [
              <Object?>[
                {
                  'respond': {'stopReason': 'end_turn'},
                },
              ],
              <Object?>[
                {
                  'respond': {'stopReason': 'end_turn'},
                },
              ],
            ],
          }),
        );
        final mgr = makeManager(launcher)..viewed(chat.id, 'v-1');

        var finishedCount = 0;
        final turn1Done = Completer<void>();
        final turn2Done = Completer<void>();
        final sub = mgr.events.listen((event) {
          if (event is ChatEventTurnFinished) {
            finishedCount++;
            if (finishedCount == 1 && !turn1Done.isCompleted) {
              turn1Done.complete();
            } else if (finishedCount == 2 && !turn2Done.isCompleted) {
              turn2Done.complete();
            }
          }
        });
        addTearDown(sub.cancel);

        await mgr.send(chat, 'Turn 1');
        await turn1Done.future;
        final pid1 = File(p.join(chat.targetPath, 'agent.pid'))
            .readAsStringSync()
            .trim();

        mgr.setFullPermissions(chat.id, false);
        await mgr.send(chat.copyWith(fullPermissions: false), 'Turn 2');
        await turn2Done.future;
        final pid2 = File(p.join(chat.targetPath, 'agent.pid'))
            .readAsStringSync()
            .trim();

        expect(pid2, isNot(pid1));
        await mgr.end(chat.id);
      },
    );

    test(
      '8: failed turn matching rateLimitPattern sets usageLimitReached true',
      () async {
        final chat = await insertChat();
        final launcher = RedirectingDuplexLauncher(
          writeScenario(scenarioDir, {
            'steps': [
              {
                'errorResponse': {'code': -32000, 'message': 'hit rate limit'},
              },
            ],
          }),
        );
        final mgr = makeManager(launcher)..viewed(chat.id, 'v-1');

        final finished = Completer<ChatEventTurnFinished>();
        final sub = mgr.events.listen((event) {
          if (event is ChatEventTurnFinished && !finished.isCompleted) {
            finished.complete(event);
          }
        });
        addTearDown(sub.cancel);

        await mgr.send(chat, 'Fail with rate limit');
        final fin = await finished.future;
        expect(fin.turn.status, ChatTurnStatus.failed);
        expect(fin.usageLimitReached, isTrue);

        await mgr.end(chat.id);
      },
    );
  });

  test('17: send captures chat settings per turn and keeps prior turns '
      'unchanged after updateSettings', () async {
    final chat = await insertChat();
    final configOptions = [
      {
        'id': 'model',
        'name': 'Model',
        'category': 'model',
        'type': 'select',
        'currentValue': 'sonnet',
        'options': [
          {'value': 'sonnet', 'name': 'Sonnet'},
          {'value': 'opus', 'name': 'Opus'},
        ],
      },
      {
        'id': 'reasoning',
        'name': 'Reasoning',
        'category': 'thought_level',
        'type': 'select',
        'currentValue': 'medium',
        'options': [
          {'value': 'medium', 'name': 'Medium'},
          {'value': 'high', 'name': 'High'},
        ],
      },
    ];
    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, {
        'sessionId': 'sess-turns',
        'configOptions': configOptions,
        'steps': [
          {
            'respond': {'stopReason': 'end_turn'},
          },
          {
            'respond': {'stopReason': 'end_turn'},
          },
        ],
      }),
    );
    final mgr = makeManager(launcher);
    addTearDown(mgr.dispose);
    final service = makeChatService(mgr, agentPrompts: _IdAgentResolver());

    await chatRepo.updateSettings(
      chat.id,
      harnessId: HarnessId.claudeCode,
      model: 'sonnet',
      effort: 'medium',
      agentId: 'agent-1',
      fullPermissions: false,
      now: now,
    );

    final started = <ChatTurn>[];
    final sub = mgr.events.listen((event) {
      if (event is ChatEventTurnStarted && event.chatId == chat.id) {
        started.add(event.turn);
      }
    });
    addTearDown(sub.cancel);

    mgr.viewed(chat.id, 'v1');
    final t1Done = waitTurnFinished(mgr.events, chat.id);
    final send1 = await service.sendMessage(
      chat.id,
      const SendChatMessageRequest(text: 'First'),
    );
    final turn1 = send1.valueOrNull!;
    await t1Done;

    expect(turn1.harnessId, HarnessId.claudeCode);
    expect(turn1.model, 'sonnet');
    expect(turn1.effort, 'medium');
    expect(turn1.agentId, 'agent-1');
    expect(started, hasLength(1));
    expect(started.first, turn1);

    final midUpdate = await service.updateSettings(
      chat.id,
      const UpdateChatSettingsRequest(
        harnessId: HarnessId.claudeCode,
        model: 'opus',
        effort: 'high',
        fullPermissions: false,
      ),
    );
    expect(midUpdate.isSuccess, isTrue);

    final t2Done = waitTurnFinished(mgr.events, chat.id);
    final send2 = await service.sendMessage(
      chat.id,
      const SendChatMessageRequest(text: 'Second'),
    );
    final turn2 = send2.valueOrNull!;
    await t2Done;

    expect(turn2.harnessId, HarnessId.claudeCode);
    expect(turn2.model, 'opus');
    expect(turn2.effort, 'high');
    expect(turn2.agentId, isNull);
    expect(started, hasLength(2));
    expect(started[1], turn2);

    final detail = (await chatRepo.getDetail(chat.id)).valueOrNull!;
    expect(detail.turns, hasLength(2));
    expect(detail.turns[0].harnessId, HarnessId.claudeCode);
    expect(detail.turns[0].model, 'sonnet');
    expect(detail.turns[0].effort, 'medium');
    expect(detail.turns[0].agentId, 'agent-1');
    expect(detail.turns[1].harnessId, HarnessId.claudeCode);
    expect(detail.turns[1].model, 'opus');
    expect(detail.turns[1].effort, 'high');
    expect(detail.turns[1].agentId, isNull);

    await mgr.end(chat.id);
  });

  test('offers session catalog on session/new, and does not offer on session/resume', () async {
    final chat = await insertChat();
    final configOptions = [
      {
        'id': 'model',
        'name': 'Model',
        'category': 'model',
        'type': 'select',
        'currentValue': 'sonnet',
        'options': [
          {'value': 'sonnet', 'name': 'Sonnet'},
          {'value': 'opus', 'name': 'Opus'},
        ],
      },
      {
        'id': 'reasoning',
        'name': 'Reasoning',
        'category': 'thought_level',
        'type': 'select',
        'currentValue': 'medium',
        'options': [
          {'value': 'medium', 'name': 'Medium'},
          {'value': 'high', 'name': 'High'},
        ],
      },
    ];
    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, {
        'sessionId': 'sess-offer',
        'agentCapabilities': {
          'sessionCapabilities': {'resume': <String, Object?>{}},
        },
        'configOptions': configOptions,
        'steps': [
          {
            'respond': {'stopReason': 'end_turn'},
          },
        ],
      }),
    );
    final captured = <ModelCatalog>[];
    final mgr = makeManager(launcher, onSessionCatalog: captured.add);
    addTearDown(mgr.dispose);

    mgr.viewed(chat.id, 'v1');
    final t1Done = waitTurnFinished(mgr.events, chat.id);
    await mgr.send(chat, 'First');
    await t1Done;

    expect(captured, hasLength(1));
    expect(captured.single.nodeType, NodeTypeId.claudeCode);
    expect(captured.single.defaultModelId, 'sonnet');

    captured.clear();
    mgr.closed(chat.id, 'v1');
    await Future<void>.delayed(const Duration(milliseconds: 200));

    mgr.viewed(chat.id, 'v1');
    final t2Done = waitTurnFinished(mgr.events, chat.id);
    await mgr.send(chat, 'Second');
    await t2Done;

    expect(captured, isEmpty);
    await mgr.end(chat.id);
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

final class _IdAgentResolver implements AgentPromptResolver {
  @override
  Future<Result<String>> resolvePrompt(
    String agentId, {
    String? workspaceRoot,
  }) async => Success('PROMPT_$agentId');

  @override
  Future<Result<ResolvedAgent>> resolveAgent(
    String agentId, {
    String? workspaceRoot,
  }) async => Success(ResolvedAgent(prompt: 'PROMPT_$agentId'));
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
