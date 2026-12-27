@Timeout(Duration(seconds: 60))
library;

import 'dart:async';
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
import 'package:agentic_hive_backend/src/domain/nodes/antigravity_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/claude_code_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/codex_node.dart';
import 'package:agentic_hive_backend/src/domain/settings/execution_settings_service.dart';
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
  late File dbFile;
  late AppDatabase db;
  late DriftChatRepository chatRepo;
  late DriftWorkspaceRepository wsRepo;
  late FileChatFolderStore folderStore;
  final now = DateTime.utc(2026, 12, 27, 12);
  var nextId = 0;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('chat_ctx_usage_');
    scenarioDir = Directory(p.join(tempDir.path, 'scenario'))..createSync();
    chatsDir = Directory(p.join(tempDir.path, 'chats'));
    dbFile = File(p.join(tempDir.path, 'app.db'));
    db = AppDatabase.open(dbFile);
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
    DriftChatRepository? repository,
  }) => ChatSessionManager(
    chats: repository ?? chatRepo,
    folders: folderStore,
    profiles: [
      AntigravityNode(
        processLauncher: launcher,
        resultContract: const FileResultContract(),
        agentPromptResolver: const ToolAgentResolver(),
      ),
      ClaudeCodeAcpNode(
        processLauncher: launcher,
        resultContract: const FileResultContract(),
        agentPromptResolver: const ToolAgentResolver(),
      ),
      CodexAcpNode(
        processLauncher: launcher,
        resultContract: const FileResultContract(),
        agentPromptResolver: const ToolAgentResolver(),
      ),
    ],
    generateId: () => 'id-${++nextId}',
    now: () => now,
  );

  ChatService makeService(
    ChatSessionManager manager, {
    DriftChatRepository? repository,
  }) => ChatService(
    chats: repository ?? chatRepo,
    folders: folderStore,
    workspaces: wsRepo,
    worktrees: WorktreeService(
      git: const GitClient(IoProcessRunner()),
      activeRuns: _NoActiveRuns(),
      worktreesDir: p.join(tempDir.path, 'worktrees'),
    ),
    agents: AgentService(
      LocalAgentRepository(agentsDir: p.join(tempDir.path, 'agents')),
    ),
    harnesses: _FakeHarnessService(<HarnessInfo>[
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
      HarnessInfo(
        id: HarnessId.antigravity,
        displayName: 'Antigravity',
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

  Future<Chat> insertChat(String id, HarnessId harnessId) async {
    final target = (await folderStore.createScratch(id)).valueOrNull!;
    final chat = Chat(
      id: id,
      title: 'Test',
      targetKind: ChatTargetKind.scratch,
      targetPath: target,
      harnessId: harnessId,
      fullPermissions: false,
      createdAt: now,
      updatedAt: now,
      lastUsedAt: now,
    );
    await chatRepo.create(chat);
    return chat;
  }

  Future<ChatTurn> waitFinished(
    Stream<ChatEventPayload> events,
    String chatId,
  ) async {
    final event = await events.firstWhere(
      (e) => e is ChatEventTurnFinished && e.chatId == chatId,
    );
    return (event as ChatEventTurnFinished).turn;
  }

  test('persists Claude usage_update + prompt usage across DB reopen and '
      'omits unreported thoughtTokens', () async {
    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, <String, Object?>{
        'steps': <Object?>[
          <String, Object?>{
            'update': <String, Object?>{
              'sessionUpdate': 'usage_update',
              'used': 41928,
              'size': 1000000,
              '_meta': <String, Object?>{'_claude/model': 'claude-haiku-5-5'},
            },
          },
          <String, Object?>{
            'respond': <String, Object?>{
              'stopReason': 'end_turn',
              'usage': <String, Object?>{
                'inputTokens': 4,
                'outputTokens': 192,
                'cachedReadTokens': 56957,
                'cachedWriteTokens': 24519,
                'totalTokens': 81672,
              },
            },
          },
        ],
      }),
    );
    final manager = makeManager(launcher);
    final service = makeService(manager);
    final chat = await insertChat('c-claude', HarnessId.claudeCode);

    final updates = <ChatContextUsage?>[];
    final sub = manager.events.listen((event) {
      if (event is ChatEventContextUsageUpdated && event.chatId == chat.id) {
        updates.add(event.contextUsage);
      }
    });
    addTearDown(sub.cancel);

    final done = waitFinished(manager.events, chat.id);
    await service.sendMessage(
      chat.id,
      const SendChatMessageRequest(text: 'Hello'),
    );
    expect((await done).status, ChatTurnStatus.completed);

    expect(updates, hasLength(2));
    expect(updates.first!.usedTokens, 41928);
    expect(updates.first!.limitTokens, 1000000);
    expect(updates.first!.model, 'claude-haiku-5-5');
    expect(updates.first!.inputTokens, isNull);

    final finalUsage = updates.last!;
    expect(finalUsage.usedTokens, 41928);
    expect(finalUsage.limitTokens, 1000000);
    expect(finalUsage.inputTokens, 4);
    expect(finalUsage.outputTokens, 192);
    expect(finalUsage.cachedReadTokens, 56957);
    expect(finalUsage.cachedWriteTokens, 24519);
    expect(finalUsage.thoughtTokens, isNull);
    expect(finalUsage.totalTokens, 81672);
    expect(finalUsage.model, 'claude-haiku-5-5');

    // Simulate backend restart by disposing manager + closing/reopening SQLite.
    await manager.dispose();
    await db.close();

    db = AppDatabase.open(dbFile);
    final reopenedRepo = DriftChatRepository(db);
    final reopenedManager = makeManager(launcher, repository: reopenedRepo);
    addTearDown(reopenedManager.dispose);
    final reopenedService = makeService(
      reopenedManager,
      repository: reopenedRepo,
    );

    final detail = (await reopenedService.get(chat.id)).valueOrNull!;
    expect(detail.chat.contextUsage, finalUsage);
    final listed = (await reopenedService.list()).valueOrNull!.single;
    expect(listed.contextUsage, finalUsage);

    // Switching harness clears persisted contextUsage and emits null event.
    final clearedEvents = <ChatContextUsage?>[];
    final sub2 = reopenedManager.events.listen((event) {
      if (event is ChatEventContextUsageUpdated && event.chatId == chat.id) {
        clearedEvents.add(event.contextUsage);
      }
    });
    addTearDown(sub2.cancel);
    final switched = (await reopenedService.updateSettings(
      chat.id,
      const UpdateChatSettingsRequest(
        harnessId: HarnessId.codex,
        fullPermissions: false,
      ),
    )).valueOrNull!;
    expect(switched.contextUsage, isNull);
    expect(clearedEvents, <ChatContextUsage?>[null]);
    expect(
      (await reopenedRepo.getById(chat.id)).valueOrNull!.contextUsage,
      isNull,
    );
  });

  test('records partial usage without estimating missing fields and keeps '
      'prior context window when prompt usage is null', () async {
    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, <String, Object?>{
        'configOptions': <Object?>[
          <String, Object?>{
            'id': 'model',
            'name': 'Model',
            'category': 'model',
            'currentValue': 'gpt-6-luna',
            'options': <Object?>[],
          },
        ],
        'turns': <Object?>[
          <Object?>[
            <String, Object?>{
              'update': <String, Object?>{
                'sessionUpdate': 'usage_update',
                'used': 16728,
              },
            },
            <String, Object?>{
              'respond': <String, Object?>{
                'stopReason': 'end_turn',
                'usage': <String, Object?>{
                  'inputTokens': 17824,
                  'outputTokens': 37,
                },
              },
            },
          ],
          <Object?>[
            <String, Object?>{
              'respond': <String, Object?>{
                'stopReason': 'end_turn',
                'usage': null,
              },
            },
          ],
        ],
      }),
    );
    final manager = makeManager(launcher);
    addTearDown(manager.dispose);
    final chat = await insertChat('c-partial', HarnessId.codex);
    manager.viewed(chat.id, 'viewer');

    final f1 = waitFinished(manager.events, chat.id);
    await manager.send(chat, 'First');
    expect((await f1).status, ChatTurnStatus.completed);

    final afterFirst = (await chatRepo.getById(chat.id)).valueOrNull!;
    expect(afterFirst.contextUsage!.usedTokens, 16728);
    expect(afterFirst.contextUsage!.limitTokens, isNull);
    expect(afterFirst.contextUsage!.usedFraction, isNull);
    expect(afterFirst.contextUsage!.inputTokens, 17824);
    expect(afterFirst.contextUsage!.outputTokens, 37);
    expect(afterFirst.contextUsage!.totalTokens, isNull);
    expect(afterFirst.contextUsage!.cachedReadTokens, isNull);
    expect(afterFirst.contextUsage!.cachedWriteTokens, isNull);
    expect(afterFirst.contextUsage!.thoughtTokens, isNull);
    expect(afterFirst.contextUsage!.model, 'gpt-6-luna');

    final f2 = waitFinished(manager.events, chat.id);
    await manager.send(afterFirst, 'Command with null usage');
    expect((await f2).status, ChatTurnStatus.completed);

    final afterSecond = (await chatRepo.getById(chat.id)).valueOrNull!;
    expect(afterSecond.contextUsage, afterFirst.contextUsage);
  });

  test('leaves contextUsage null when harness reports no usage', () async {
    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, <String, Object?>{
        'steps': <Object?>[
          <String, Object?>{
            'respond': <String, Object?>{'stopReason': 'end_turn'},
          },
        ],
      }),
    );
    final manager = makeManager(launcher);
    addTearDown(manager.dispose);
    final chat = await insertChat('c-none', HarnessId.antigravity);

    final done = waitFinished(manager.events, chat.id);
    await manager.send(chat, 'Hi');
    expect((await done).status, ChatTurnStatus.completed);
    expect((await chatRepo.getById(chat.id)).valueOrNull!.contextUsage, isNull);
  });
}

final class _FakeHarnessService implements HarnessService {
  new(this._items);
  final List<HarnessInfo> _items;

  @override
  Future<Result<List<HarnessInfo>>> listHarnesses() async =>
      Success<List<HarnessInfo>>(_items);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeExecutionSettingsService implements ExecutionSettingsService {
  @override
  Future<Result<ExecutionSettings>> getGlobal() async =>
      const Success<ExecutionSettings>(ExecutionSettings());

  @override
  Future<Result<EffectiveExecutionSettings>> effectiveFor(
    String workspaceId,
  ) async => const Success<EffectiveExecutionSettings>(
    EffectiveExecutionSettings(
      defaultIsolationMode: WorkspaceIsolationMode.direct,
      ignorePatterns: <String>[],
      defaultShell: '/bin/sh',
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _NoActiveRuns implements ActiveRunLookup {
  @override
  Future<Result<Set<String>>> activeTargetFolders(String workspaceId) async =>
      const Success<Set<String>>(<String>{});

  @override
  Future<Result<List<({String path, String? branch})>>> preparingWorktrees(
    String workspaceId,
  ) async => const Success<List<({String path, String? branch})>>([]);
}
