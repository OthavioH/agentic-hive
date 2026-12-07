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
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_backend/src/util/canonical_folder.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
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
  late Directory nonGitDir;
  late Directory chatsDir;
  late AppDatabase db;
  late DriftChatRepository chatRepo;
  late DriftWorkspaceRepository wsRepo;
  late FileChatFolderStore folderStore;
  late WorktreeService worktrees;
  late ChatService service;
  final now = DateTime.utc(2026, 12, 6, 12);
  var nextId = 0;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('chat_targets_test_');
    addTearDown(() => tempDir.delete(recursive: true));

    gitRepo = Directory(p.join(tempDir.path, 'git_repo'))..createSync();
    await _git(gitRepo.path, ['init', '-b', 'main']);
    await File(p.join(gitRepo.path, 'README.md')).writeAsString('hello');
    await _git(gitRepo.path, ['add', '.']);
    await _git(gitRepo.path, ['commit', '-m', 'init']);

    nonGitDir = Directory(p.join(tempDir.path, 'non_git'))..createSync();
    chatsDir = Directory(p.join(tempDir.path, 'chats'));

    db = AppDatabase(NativeDatabase.memory());
    chatRepo = DriftChatRepository(db);
    wsRepo = DriftWorkspaceRepository(db);
    folderStore = FileChatFolderStore(chatsDir: chatsDir.path);
    worktrees = WorktreeService(
      git: const GitClient(IoProcessRunner()),
      activeRuns: _NoActiveRuns(),
      worktreesDir: p.join(tempDir.path, 'worktrees'),
    );

    await wsRepo.create(
      Workspace(
        id: 'ws-git',
        name: 'Git WS',
        rootPath: gitRepo.path,
        isGit: true,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await wsRepo.create(
      Workspace(
        id: 'ws-plain',
        name: 'Plain WS',
        rootPath: nonGitDir.path,
        isGit: false,
        createdAt: now,
        updatedAt: now,
      ),
    );

    nextId = 0;
    service = ChatService(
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
      generateId: () => 'chat-${++nextId}',
      now: () => now,
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('scratch chat creates folder and delete removes rows and folder '
      '(even if folder already gone)', () async {
    final chat = (await service.create(const CreateChatRequest())).valueOrNull!;
    expect(chat.targetKind, ChatTargetKind.scratch);
    expect(
      canonicalFolder(chat.targetPath, p.context),
      canonicalFolder(p.join(chatsDir.path, chat.id, 'scratch'), p.context),
    );
    expect(Directory(chat.targetPath).existsSync(), isTrue);

    await chatRepo.startTurn(
      chat.id,
      turn: ChatTurn(
        id: 't-1',
        chatId: chat.id,
        sequence: 1,
        status: ChatTurnStatus.completed,
        startedAt: now,
        finishedAt: now,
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
    await chatRepo.addAttachments([
      (
        ChatAttachment(
          id: 'att-1',
          chatId: chat.id,
          blockId: 'b-1',
          fileName: 'a.txt',
          mimeType: 'text/plain',
          sizeBytes: 3,
          kind: ChatAttachmentKind.document,
          createdAt: now,
        ),
        'stored.txt',
      ),
    ]);
    final attDir = Directory(p.join(chatsDir.path, chat.id, 'attachments'))
      ..createSync(recursive: true);
    File(p.join(attDir.path, 'stored.txt')).writeAsStringSync('abc');

    final deleted = await service.delete(chat.id);
    expect(deleted.isSuccess, isTrue);
    expect(
      (await chatRepo.getById(chat.id)).failureOrNull,
      isA<NotFoundFailure>(),
    );
    expect(Directory(p.join(chatsDir.path, chat.id)).existsSync(), isFalse);
    expect(await db.select(db.chatTurns).get(), isEmpty);
    expect(await db.select(db.chatBlocks).get(), isEmpty);
    expect(await db.select(db.chatAttachments).get(), isEmpty);

    // Deleting a scratch chat whose folder is already missing still succeeds.
    final chat2 = (await service.create(const CreateChatRequest()))
        .valueOrNull!;
    Directory(p.join(chatsDir.path, chat2.id)).deleteSync(recursive: true);
    expect((await service.delete(chat2.id)).isSuccess, isTrue);
  });

  test('git workspace targets: primary, existing worktree, newWorktree, and '
      'delete preserves worktree', () async {
    final primary = (await service.create(
      const CreateChatRequest(
        workspaceId: 'ws-git',
        target: RunTarget.primary(),
      ),
    )).valueOrNull!;
    expect(primary.targetKind, ChatTargetKind.primaryCheckout);
    expect(
      canonicalFolder(primary.targetPath, p.context),
      canonicalFolder(gitRepo.path, p.context),
    );

    final ws = (await wsRepo.getById('ws-git')).valueOrNull!;
    final wt = (await worktrees.create(
      ws,
      const CreateWorktreeRequest(name: 'existing-wt'),
    )).valueOrNull!;

    final onExisting = (await service.create(
      CreateChatRequest(
        workspaceId: 'ws-git',
        target: RunTarget.worktree(worktreeId: wt.id),
      ),
    )).valueOrNull!;
    expect(onExisting.targetKind, ChatTargetKind.worktree);
    expect(onExisting.worktreeId, wt.id);
    expect(
      canonicalFolder(onExisting.targetPath, p.context),
      canonicalFolder(wt.path, p.context),
    );

    final onNew = (await service.create(
      const CreateChatRequest(
        workspaceId: 'ws-git',
        target: RunTarget.newWorktree(name: 'w1'),
      ),
    )).valueOrNull!;
    expect(onNew.targetKind, ChatTargetKind.worktree);
    expect(onNew.worktreeId, 'w1');
    expect(Directory(onNew.targetPath).existsSync(), isTrue);

    final gitList = await Process.run('git', [
      'worktree',
      'list',
    ], workingDirectory: gitRepo.path);
    expect(gitList.stdout.toString(), contains('w1'));

    // Deleting chats keeps worktree directories and branches intact.
    expect((await service.delete(onExisting.id)).isSuccess, isTrue);
    expect((await service.delete(onNew.id)).isSuccess, isTrue);
    expect(Directory(wt.path).existsSync(), isTrue);
    expect(Directory(onNew.targetPath).existsSync(), isTrue);
    expect(Directory(gitRepo.path).existsSync(), isTrue);

    // Duplicate newWorktree name fails and inserts no chat row.
    final beforeCount = (await chatRepo.list()).valueOrNull!.length;
    final dup = await service.create(
      const CreateChatRequest(
        workspaceId: 'ws-git',
        target: RunTarget.newWorktree(name: 'w1'),
      ),
    );
    expect(dup.isFailure, isTrue);
    expect((await chatRepo.list()).valueOrNull!.length, beforeCount);

    // Unknown worktree -> NotFoundFailure;
    // unknown workspace -> NotFoundFailure.
    expect(
      (await service.create(
        const CreateChatRequest(
          workspaceId: 'ws-git',
          target: RunTarget.worktree(worktreeId: 'nope'),
        ),
      )).failureOrNull,
      isA<NotFoundFailure>(),
    );
    expect(
      (await service.create(const CreateChatRequest(workspaceId: 'missing-ws')))
          .failureOrNull,
      isA<NotFoundFailure>(),
    );
  });

  test(
    'non-git workspace allows primary and rejects worktree targets',
    () async {
      final primary = (await service.create(
        const CreateChatRequest(workspaceId: 'ws-plain'),
      )).valueOrNull!;
      expect(primary.targetKind, ChatTargetKind.primaryCheckout);
      expect(
        canonicalFolder(primary.targetPath, p.context),
        canonicalFolder(nonGitDir.path, p.context),
      );

      expect(
        (await service.create(
          const CreateChatRequest(
            workspaceId: 'ws-plain',
            target: RunTarget.worktree(worktreeId: 'wt-1'),
          ),
        )).failureOrNull,
        isA<ValidationFailure>(),
      );
      expect(
        (await service.create(
          const CreateChatRequest(
            workspaceId: 'ws-plain',
            target: RunTarget.newWorktree(name: 'w1'),
          ),
        )).failureOrNull,
        isA<ValidationFailure>(),
      );
    },
  );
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
