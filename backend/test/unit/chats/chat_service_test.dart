import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/agents/layered_agent_repository.dart';
import 'package:agentic_hive_backend/src/data/agents/local_agent_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/drift_chat_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/file_chat_folder_store.dart';
import 'package:agentic_hive_backend/src/data/harnesses/io_process_runner.dart';
import 'package:agentic_hive_backend/src/data/workspace/drift_workspace_repository.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/domain/agents/agent_repository.dart';
import 'package:agentic_hive_backend/src/domain/agents/agent_service.dart';
import 'package:agentic_hive_backend/src/domain/agents/workspace_agent_repositories.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_session_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/settings/execution_settings_service.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';

void main() {
  late Directory tempDir;
  late Directory globalAgentsDir;
  late Directory wsDir;
  late AppDatabase db;
  late DriftChatRepository chatRepo;
  late DriftWorkspaceRepository wsRepo;
  late FileChatFolderStore folderStore;
  late AgentService agentService;
  late _FakeHarnessService harnessService;
  late _FakeExecutionSettingsService executionSettings;
  late ChatService service;
  var nextId = 0;
  var now = DateTime.utc(2026, 12, 6, 10);

  Future<void> writeAgent(Directory dir, String id, String name) async {
    await dir.create(recursive: true);
    await File(p.join(dir.path, '$id.md'))
        .writeAsString('---\nname: $name\n---\nPrompt for $name');
  }

  HarnessInfo harness(
    HarnessId id, {
    HarnessAdapterStatus? adapterStatus = HarnessAdapterStatus.acpInUse,
  }) => HarnessInfo(
    id: id,
    displayName: id.displayName,
    status: HarnessStatus.ready,
    adapterStatus: adapterStatus,
    checkedAt: now,
  );

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('chat_service_test_');
    addTearDown(() => tempDir.delete(recursive: true));
    globalAgentsDir = Directory(p.join(tempDir.path, 'global_agents'));
    wsDir = Directory(p.join(tempDir.path, 'ws-1'))..createSync();

    db = AppDatabase(NativeDatabase.memory());
    chatRepo = DriftChatRepository(db);
    wsRepo = DriftWorkspaceRepository(db);
    folderStore = FileChatFolderStore(chatsDir: p.join(tempDir.path, 'chats'));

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

    agentService = AgentService(
      LocalAgentRepository(agentsDir: globalAgentsDir.path),
      workspaces: _TestWorkspaceAgentRepositories(wsRepo),
      layer: ({required global, required workspace}) =>
          LayeredAgentRepository(global: global, workspace: workspace),
    );

    harnessService = _FakeHarnessService([
      harness(HarnessId.claudeCode),
      harness(HarnessId.codex),
      harness(HarnessId.geminiCli, adapterStatus: null),
    ]);

    executionSettings = _FakeExecutionSettingsService();

    final worktreeService = WorktreeService(
      git: const GitClient(IoProcessRunner()),
      activeRuns: _NoActiveRuns(),
      worktreesDir: p.join(tempDir.path, 'worktrees'),
    );

    nextId = 0;
    service = ChatService(
      chats: chatRepo,
      folders: folderStore,
      workspaces: wsRepo,
      worktrees: worktreeService,
      agents: agentService,
      harnesses: harnessService,
      executionSettings: executionSettings,
      sessions: ChatSessionManager(
        chats: chatRepo,
        folders: folderStore,
        profiles: const [],
      ),
      agentPrompts: const ToolAgentResolver(),
      generateId: () => 'chat-${++nextId}',
      now: () => now,
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('preset with no chats picks first acpInUse harness and nulls '
      'model/effort/agent', () async {
    harnessService.harnesses = [
      harness(HarnessId.geminiCli, adapterStatus: null),
      harness(
        HarnessId.claudeCode,
        adapterStatus: HarnessAdapterStatus.notInstalled,
      ),
      harness(HarnessId.codex, adapterStatus: HarnessAdapterStatus.outdated),
      harness(HarnessId.antigravity),
    ];

    final preset = (await service.preset()).valueOrNull!;
    expect(preset.harnessId, HarnessId.antigravity);
    expect(preset.model, isNull);
    expect(preset.effort, isNull);
    expect(preset.agentId, isNull);
    expect(preset.fullPermissions, isFalse);
  });

  test('preset returns null harnessId when none are acpInUse, and create '
      'without harness fails ValidationFailure', () async {
    harnessService.harnesses = [
      harness(HarnessId.geminiCli, adapterStatus: null),
      harness(
        HarnessId.claudeCode,
        adapterStatus: HarnessAdapterStatus.notInstalled,
      ),
    ];

    final preset = (await service.preset()).valueOrNull!;
    expect(preset.harnessId, isNull);

    final created = await service.create(const CreateChatRequest());
    expect(created.failureOrNull, isA<ValidationFailure>());
  });

  test('preset follows lastUsedAt (not rename updatedAt) and falls back when '
      'last harness becomes unavailable', () async {
    await writeAgent(globalAgentsDir, 'reviewer', 'Reviewer');

    final c1 = (await service.create(
      const CreateChatRequest(
        harnessId: HarnessId.claudeCode,
        model: 'opus',
        effort: 'high',
        agentId: 'reviewer',
      ),
    )).valueOrNull!;

    now = now.add(const Duration(minutes: 5));
    final c2 = (await service.create(
      const CreateChatRequest(
        harnessId: HarnessId.codex,
        model: 'gpt-5',
        effort: 'low',
      ),
    )).valueOrNull!;

    // Rename c1 later; c2 must still be the most recently used.
    now = now.add(const Duration(minutes: 5));
    await service.rename(c1.id, const RenameChatRequest(title: 'Old renamed'));

    final preset1 = (await service.preset()).valueOrNull!;
    expect(preset1.harnessId, HarnessId.codex);
    expect(preset1.model, 'gpt-5');
    expect(preset1.effort, 'low');
    expect(preset1.agentId, 'reviewer');

    // Make codex unavailable -> falls back to first available, nulls model/effort.
    harnessService.harnesses = [
      harness(
        HarnessId.codex,
        adapterStatus: HarnessAdapterStatus.notInstalled,
      ),
      harness(HarnessId.claudeCode),
    ];
    final preset2 = (await service.preset()).valueOrNull!;
    expect(preset2.harnessId, HarnessId.claudeCode);
    expect(preset2.model, isNull);
    expect(preset2.effort, isNull);
    expect(c2.id, isNot(c1.id));
  });

  test('agent scoping in preset and create (global vs workspace)', () async {
    final wsAgentsDir = Directory(p.join(wsDir.path, '.agents', 'agents'));
    await writeAgent(globalAgentsDir, 'shared', 'Global Shared');
    await writeAgent(wsAgentsDir, 'shared', 'Workspace Shared');
    await writeAgent(wsAgentsDir, 'ws-only', 'WS Only');

    // Create a workspace chat using ws-only agent.
    final wsChat = (await service.create(
      const CreateChatRequest(workspaceId: 'ws-1', agentId: 'ws-only'),
    )).valueOrNull!;
    expect(wsChat.agentId, 'ws-only');

    // Preset for a no-workspace chat drops ws-only agentId.
    final globalPreset = (await service.preset()).valueOrNull!;
    expect(globalPreset.agentId, isNull);

    // Preset for the workspace keeps ws-only agentId.
    final wsPreset = (await service.preset(workspaceId: 'ws-1')).valueOrNull!;
    expect(wsPreset.agentId, 'ws-only');

    // No-workspace create with ws-only agent fails ValidationFailure.
    final badCreate = await service.create(
      const CreateChatRequest(agentId: 'ws-only'),
    );
    expect(badCreate.failureOrNull, isA<ValidationFailure>());

    // Name clash: workspace chat accepts 'shared' and AgentService resolves
    // the workspace version.
    final clashChat = (await service.create(
      const CreateChatRequest(workspaceId: 'ws-1', agentId: 'shared'),
    )).valueOrNull!;
    expect(clashChat.agentId, 'shared');
    final resolved = (await agentService.getById(
      'shared',
      scope: const WorkspaceScope('ws-1'),
    )).valueOrNull!;
    expect(resolved.name, 'Workspace Shared');
  });

  test('fullPermissions preset follows workspace vs global setting', () async {
    executionSettings.globalFullPermissions = false;
    executionSettings.workspaceFullPermissions['ws-1'] = true;

    expect((await service.preset()).valueOrNull!.fullPermissions, isFalse);
    expect(
      (await service.preset(workspaceId: 'ws-1')).valueOrNull!.fullPermissions,
      isTrue,
    );
  });

  test('folder missing sets folderMissing on read, fails updateSettings '
      'without recreating, and allows rename/delete', () async {
    final chat = (await service.create(const CreateChatRequest())).valueOrNull!;
    final scratchDir = Directory(chat.targetPath);
    expect(scratchDir.existsSync(), isTrue);

    scratchDir.deleteSync(recursive: true);

    final loaded = (await service.get(chat.id)).valueOrNull!;
    expect(loaded.chat.folderMissing, isTrue);
    expect(scratchDir.existsSync(), isFalse);

    final listed = (await service.list()).valueOrNull!;
    expect(listed.single.folderMissing, isTrue);

    final updateResult = await service.updateSettings(
      chat.id,
      const UpdateChatSettingsRequest(
        harnessId: HarnessId.codex,
        fullPermissions: true,
      ),
    );
    expect(updateResult.failureOrNull, isA<ChatFolderMissingFailure>());
    expect(scratchDir.existsSync(), isFalse);

    final renamed = await service.rename(
      chat.id,
      const RenameChatRequest(title: 'Still renames'),
    );
    expect(renamed.valueOrNull?.title, 'Still renames');

    final deleted = await service.delete(chat.id);
    expect(deleted.isSuccess, isTrue);
  });

  test('updateSettings fails ConflictFailure while a turn is active', () async {
    final chat = (await service.create(const CreateChatRequest())).valueOrNull!;
    await chatRepo.startTurn(
      chat.id,
      turn: ChatTurn(
        id: 't-1',
        chatId: chat.id,
        sequence: 1,
        status: ChatTurnStatus.running,
        startedAt: now,
      ),
      userMessage: ChatBlockUserMessage(
        id: 'b-1',
        sequence: 1,
        turnId: 't-1',
        createdAt: now,
        text: 'hello',
      ),
      now: now,
    );

    final res = await service.updateSettings(
      chat.id,
      const UpdateChatSettingsRequest(
        harnessId: HarnessId.codex,
        fullPermissions: false,
      ),
    );
    expect(res.failureOrNull, isA<ConflictFailure>());
  });

  test(
    'rename blank title and no-workspace with target fail ValidationFailure',
    () async {
      final chat = (await service.create(const CreateChatRequest()))
          .valueOrNull!;
      final blank = await service.rename(
        chat.id,
        const RenameChatRequest(title: '   '),
      );
      expect(blank.failureOrNull, isA<ValidationFailure>());

      final badTarget = await service.create(
        const CreateChatRequest(target: RunTarget.primary()),
      );
      expect(badTarget.failureOrNull, isA<ValidationFailure>());
    },
  );

  test('sendMessage with blank text fails ValidationFailure', () async {
    final chat = (await service.create(const CreateChatRequest())).valueOrNull!;
    final res = await service.sendMessage(
      chat.id,
      const SendChatMessageRequest(text: '   '),
    );
    expect(res.failureOrNull, isA<ValidationFailure>());
  });

  test('review comments are kept with the chat until deleted', () async {
    final chat = (await service.create(const CreateChatRequest())).valueOrNull!;
    final blank = await service.addReviewComment(
      chat.id,
      const CreateChatReviewCommentRequest(path: 'a.txt', body: ' '),
    );
    expect(blank.failureOrNull, isA<ValidationFailure>());

    final added = await service.addReviewComment(
      chat.id,
      const CreateChatReviewCommentRequest(
        path: 'a.txt',
        body: 'fix',
        startLine: 3,
      ),
    );
    var detail = (await service.get(chat.id)).valueOrNull!;
    expect(detail.reviewComments.single.startLine, 3);

    await service.deleteReviewComment(chat.id, added.valueOrNull!.id);
    detail = (await service.get(chat.id)).valueOrNull!;
    expect(detail.reviewComments, isEmpty);
  });

  test('sendMessage while a turn is active fails ConflictFailure', () async {
    final chat = (await service.create(const CreateChatRequest())).valueOrNull!;
    await chatRepo.startTurn(
      chat.id,
      turn: ChatTurn(
        id: 't-active',
        chatId: chat.id,
        sequence: 1,
        status: ChatTurnStatus.running,
        startedAt: now,
      ),
      userMessage: ChatBlockUserMessage(
        id: 'b-1',
        sequence: 1,
        turnId: 't-active',
        createdAt: now,
        text: 'Running',
      ),
      now: now,
    );
    final res = await service.sendMessage(
      chat.id,
      const SendChatMessageRequest(text: 'Second'),
    );
    expect(res.failureOrNull, isA<ConflictFailure>());
  });

  test(
    'sendMessage with invalid attachment batch leaves no attachments dir',
    () async {
      final chat = (await service.create(const CreateChatRequest()))
          .valueOrNull!;
      final pngBase64 = base64Encode([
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
      ]);
      final res = await service.sendMessage(
        chat.id,
        SendChatMessageRequest(
          text: 'Check',
          attachments: [
            ChatAttachmentPayload(
              fileName: 'good.png',
              mimeType: 'image/png',
              data: pngBase64,
            ),
            const ChatAttachmentPayload(
              fileName: 'bad.txt',
              mimeType: 'text/plain',
              data: 'not-base64!!!',
            ),
          ],
        ),
      );
      expect(res.failureOrNull, isA<ValidationFailure>());
      expect(
        Directory(folderStore.attachmentsDir(chat.id)).existsSync(),
        isFalse,
      );
    },
  );
}

final class _FakeHarnessService implements HarnessService {
  new(this.harnesses);

  List<HarnessInfo> harnesses;

  @override
  Future<Result<List<HarnessInfo>>> listHarnesses() async => Success(harnesses);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeExecutionSettingsService implements ExecutionSettingsService {
  bool? globalFullPermissions;
  final Map<String, bool> workspaceFullPermissions = {};

  @override
  Future<Result<ExecutionSettings>> getGlobal() async =>
      Success(ExecutionSettings(fullPermissions: globalFullPermissions));

  @override
  Future<Result<EffectiveExecutionSettings>> effectiveFor(
    String workspaceId,
  ) async => Success(
    EffectiveExecutionSettings(
      defaultIsolationMode: WorkspaceIsolationMode.direct,
      ignorePatterns: const [],
      defaultShell: '/bin/sh',
      fullPermissions:
          workspaceFullPermissions[workspaceId] ??
          globalFullPermissions ??
          false,
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _TestWorkspaceAgentRepositories
    implements WorkspaceAgentRepositories {
  new(this._workspaces);

  final WorkspaceRepository _workspaces;

  @override
  AgentRepository forRoot(
    String workspaceRoot, {
    required String workspaceId,
  }) => LocalAgentRepository(
    agentsDir: p.join(workspaceRoot, '.agents', 'agents'),
    scope: WorkspaceScope(workspaceId),
  );

  @override
  Future<Result<AgentRepository>> forWorkspaceId(String workspaceId) async {
    final ws = await _workspaces.getById(workspaceId);
    return ws.map((w) => forRoot(w.rootPath, workspaceId: w.id));
  }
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
