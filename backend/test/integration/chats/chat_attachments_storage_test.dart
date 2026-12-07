import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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
  late AppDatabase db;
  late DriftChatRepository chatRepo;
  late FileChatFolderStore folderStore;
  late ChatService service;
  var nextId = 0;
  final now = DateTime.utc(2026, 12, 7, 12);

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('hive_chat_att_storage_');
    db = AppDatabase(NativeDatabase.memory());
    chatRepo = DriftChatRepository(db);
    folderStore = FileChatFolderStore(chatsDir: p.join(tempDir.path, 'chats'));
    final wsRepo = DriftWorkspaceRepository(db);
    service = ChatService(
      chats: chatRepo,
      folders: folderStore,
      workspaces: wsRepo,
      worktrees: WorktreeService(
        git: const GitClient(IoProcessRunner()),
        activeRuns: _NoActiveRuns(),
        worktreesDir: p.join(tempDir.path, 'worktrees'),
      ),
      agents: AgentService(
        LocalAgentRepository(agentsDir: p.join(tempDir.path, 'global_agents')),
        workspaces: _TestWorkspaceAgentRepositories(wsRepo),
        layer: ({required global, required workspace}) =>
            LayeredAgentRepository(global: global, workspace: workspace),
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
      sessions: ChatSessionManager(
        chats: chatRepo,
        folders: folderStore,
        profiles: const [],
      ),
      agentPrompts: const ToolAgentResolver(),
      generateId: () => 'id-${++nextId}',
      now: () => now,
    );
  });

  tearDown(() async {
    await db.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('writeAttachments, deleteChat, and sweepOrphanFolders', () async {
    await service.sweepOrphanFolders();

    final chat = (await service.create(const CreateChatRequest())).valueOrNull!;
    final bytes = Uint8List.fromList(utf8.encode('hello'));

    final writeRes = await folderStore.writeAttachments(chat.id, [
      ('att-1.txt', bytes),
    ]);
    expect(writeRes.isSuccess, isTrue);
    final filePath = p.join(folderStore.attachmentsDir(chat.id), 'att-1.txt');
    expect(File(filePath).existsSync(), isTrue);

    final orphanDir = Directory(p.join(tempDir.path, 'chats', 'orphan-chat'))
      ..createSync(recursive: true);
    File(p.join(orphanDir.path, 'stale.txt')).writeAsStringSync('stale');

    await service.sweepOrphanFolders();
    expect(orphanDir.existsSync(), isFalse);
    expect(File(filePath).existsSync(), isTrue);

    final deleted = await service.delete(chat.id);
    expect(deleted.isSuccess, isTrue);
    expect(
      Directory(p.join(tempDir.path, 'chats', chat.id)).existsSync(),
      isFalse,
    );
  });

  test('writeAttachments failure deletes only that call files', () async {
    final chat = (await service.create(const CreateChatRequest())).valueOrNull!;
    final existing = p.join(folderStore.attachmentsDir(chat.id), 'keep.txt');
    Directory(folderStore.attachmentsDir(chat.id)).createSync(recursive: true);
    File(existing).writeAsStringSync('keep');

    final badName = 'missing_sub${Platform.pathSeparator}bad.txt';
    final res = await folderStore.writeAttachments(chat.id, [
      ('temp-1.txt', Uint8List.fromList(utf8.encode('temp'))),
      (badName, Uint8List.fromList(utf8.encode('bad'))),
    ]);
    expect(res.isFailure, isTrue);
    expect(
      File(p.join(folderStore.attachmentsDir(chat.id), 'temp-1.txt'))
          .existsSync(),
      isFalse,
    );
    expect(File(existing).existsSync(), isTrue);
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
