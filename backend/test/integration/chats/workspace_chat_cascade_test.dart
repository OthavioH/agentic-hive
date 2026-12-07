@Timeout(Duration(seconds: 60))
library;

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
import 'package:agentic_hive_backend/src/domain/settings/execution_settings_service.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_capabilities_service.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_service.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';

Future<void> _git(String dir, List<String> args) async {
  final result = await Process.run('git', [
    '-c',
    'user.name=Test',
    '-c',
    'user.email=test@example.com',
    ...args,
  ], workingDirectory: dir);
  if (result.exitCode != 0) {
    fail('git ${args.join(' ')} failed: ${result.stderr}');
  }
}

void main() {
  late Directory tempDir;
  late Directory gitRepo;
  late Directory chatsDir;
  late AppDatabase db;
  late DriftChatRepository chatRepo;
  late DriftWorkspaceRepository wsRepo;
  late FileChatFolderStore folderStore;
  late WorkspaceService workspaceService;
  late ChatService chatService;
  final now = DateTime.utc(2026, 12, 6, 12);
  var nextId = 0;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ws_chat_cascade_');
    addTearDown(() => tempDir.delete(recursive: true));

    gitRepo = Directory(p.join(tempDir.path, 'repo'))..createSync();
    await _git(gitRepo.path, ['init', '-b', 'main']);
    await File(p.join(gitRepo.path, 'README.md')).writeAsString('hi');
    await _git(gitRepo.path, ['add', '.']);
    await _git(gitRepo.path, ['commit', '-m', 'init']);

    chatsDir = Directory(p.join(tempDir.path, 'chats'));
    db = AppDatabase(NativeDatabase.memory());
    chatRepo = DriftChatRepository(db);
    wsRepo = DriftWorkspaceRepository(db);
    folderStore = FileChatFolderStore(chatsDir: chatsDir.path);
    const git = GitClient(IoProcessRunner());

    workspaceService = WorkspaceService(
      workspaces: wsRepo,
      capabilities: const WorkspaceCapabilitiesService(git),
      chats: chatRepo,
      chatFolders: folderStore,
    );

    final worktrees = WorktreeService(
      git: git,
      activeRuns: _NoActiveRuns(),
      worktreesDir: p.join(tempDir.path, 'worktrees'),
    );

    nextId = 0;
    chatService = ChatService(
      chats: chatRepo,
      folders: folderStore,
      workspaces: wsRepo,
      worktrees: worktrees,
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
  });

  test('unregister deletes workspace chats and their folders while keeping '
      'worktrees and scratch chats', () async {
    final ws = (await workspaceService.create(
      CreateWorkspaceRequest(rootPath: gitRepo.path),
    )).valueOrNull!;

    final wsChatPrimary = (await chatService.create(
      CreateChatRequest(workspaceId: ws.id, target: const RunTarget.primary()),
    )).valueOrNull!;
    final wsChatWt = (await chatService.create(
      CreateChatRequest(
        workspaceId: ws.id,
        target: const RunTarget.newWorktree(name: 'wt-1'),
      ),
    )).valueOrNull!;
    final scratchChat = (await chatService.create(const CreateChatRequest()))
        .valueOrNull!;

    for (final c in [wsChatPrimary, wsChatWt]) {
      final attDir = Directory(p.join(chatsDir.path, c.id, 'attachments'))
        ..createSync(recursive: true);
      File(p.join(attDir.path, 'a.txt')).writeAsStringSync('data');
    }

    final res = await workspaceService.unregister(ws.id);
    expect(res.isSuccess, isTrue);

    expect(
      (await chatRepo.getById(wsChatPrimary.id)).failureOrNull,
      isA<NotFoundFailure>(),
    );
    expect(
      (await chatRepo.getById(wsChatWt.id)).failureOrNull,
      isA<NotFoundFailure>(),
    );
    expect(
      Directory(p.join(chatsDir.path, wsChatPrimary.id)).existsSync(),
      isFalse,
    );
    expect(Directory(p.join(chatsDir.path, wsChatWt.id)).existsSync(), isFalse);

    // Worktree directory and scratch chat remain intact.
    expect(Directory(wsChatWt.targetPath).existsSync(), isTrue);
    expect((await chatRepo.getById(scratchChat.id)).isSuccess, isTrue);
    expect(Directory(scratchChat.targetPath).existsSync(), isTrue);
  });

  test('unregister with active run returns ConflictFailure and keeps chat '
      'folders', () async {
    final ws = (await workspaceService.create(
      CreateWorkspaceRequest(rootPath: gitRepo.path),
    )).valueOrNull!;
    final wsChat = (await chatService.create(
      CreateChatRequest(workspaceId: ws.id),
    )).valueOrNull!;
    final attDir = Directory(p.join(chatsDir.path, wsChat.id, 'attachments'))
      ..createSync(recursive: true);
    File(p.join(attDir.path, 'a.txt')).writeAsStringSync('data');

    await db
        .into(db.runs)
        .insert(
          RunsCompanion.insert(
            id: 'run-active',
            workflowName: 'WF',
            workflowDefinitionJson: '{}',
            workspaceRoot: ws.rootPath,
            workspaceId: Value(ws.id),
            status: 'running',
            startedAt: now.toIso8601String(),
          ),
        );

    final res = await workspaceService.unregister(ws.id);
    expect(res.failureOrNull, isA<ConflictFailure>());
    expect((await chatRepo.getById(wsChat.id)).isSuccess, isTrue);
    expect(Directory(p.join(chatsDir.path, wsChat.id)).existsSync(), isTrue);
  });
}

final class _FakeHarnessService implements HarnessService {
  new(this._harnesses);

  final List<HarnessInfo> _harnesses;

  @override
  Future<Result<List<HarnessInfo>>> listHarnesses() async =>
      Success(_harnesses);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeExecutionSettingsService implements ExecutionSettingsService {
  @override
  Future<Result<ExecutionSettings>> getGlobal() async =>
      const Success(ExecutionSettings(fullPermissions: false));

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
