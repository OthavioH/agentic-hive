@Timeout(Duration(seconds: 60))
library;

import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/api/chats/chats_handler.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/agents/local_agent_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/drift_chat_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/file_chat_folder_store.dart';
import 'package:agentic_hive_backend/src/data/chats/fs_chat_mention_search.dart';
import 'package:agentic_hive_backend/src/data/harnesses/io_process_runner.dart';
import 'package:agentic_hive_backend/src/data/workspace/drift_workspace_repository.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/domain/agents/agent_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_session_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_backend/src/domain/settings/execution_settings_service.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';

Future<void> _runGit(String dir, List<String> args) async {
  final result = await Process.run('git', ['-C', dir, ...args]);
  if (result.exitCode != 0) {
    fail('git ${args.join(' ')} failed: ${result.stderr}');
  }
}

void _writeFile(String root, String rel, String content) {
  final file = File(p.joinAll([root, ...rel.split('/')]));
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(content);
}

bool _tryCreateSymlink(String linkPath, String targetPath) {
  try {
    Link(linkPath).createSync(targetPath, recursive: true);
    return true;
  } on FileSystemException {
    // Windows without Developer Mode / admin privileges cannot create symlinks.
    return false;
  }
}

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DriftChatRepository chatRepo;
  late DriftWorkspaceRepository workspaceRepo;
  late FileChatFolderStore folderStore;
  late FsChatMentionSearch mentionSearch;
  late ChatService chatService;
  late ChatsHandler handler;
  final now = DateTime.utc(2026, 12, 27, 12);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('chat_mentions_');
    db = AppDatabase.open(File(p.join(tempDir.path, 'app.db')));
    chatRepo = DriftChatRepository(db);
    workspaceRepo = DriftWorkspaceRepository(db);
    folderStore = FileChatFolderStore(chatsDir: p.join(tempDir.path, 'chats'));
    const runner = IoProcessRunner();
    mentionSearch = FsChatMentionSearch(processRunner: runner);

    const git = GitClient(runner);
    final worktrees = WorktreeService(
      git: git,
      activeRuns: const _NoActiveRuns(),
      worktreesDir: p.join(tempDir.path, 'worktrees'),
    );
    final agents = AgentService(
      LocalAgentRepository(agentsDir: p.join(tempDir.path, 'agents')),
    );
    final sessions = ChatSessionManager(
      chats: chatRepo,
      folders: folderStore,
      profiles: const [],
    );
    chatService = ChatService(
      chats: chatRepo,
      folders: folderStore,
      workspaces: workspaceRepo,
      worktrees: worktrees,
      agents: agents,
      harnesses: _StubHarnessService(),
      executionSettings: _StubExecutionSettingsService(),
      sessions: sessions,
      agentPrompts: const ToolAgentResolver(),
      mentionSearch: mentionSearch,
    );
    handler = ChatsHandler(service: chatService);
  });

  tearDown(() async {
    await db.close();
    await deleteFolder(tempDir);
  });

  Future<Directory> initGitRepo(String name) async {
    final repo = Directory(p.join(tempDir.path, name))..createSync();
    await _runGit(repo.path, ['init', '-b', 'main']);
    await _runGit(repo.path, ['config', 'user.email', 'test@example.com']);
    await _runGit(repo.path, ['config', 'user.name', 'Test']);
    return repo;
  }

  test(
    'searches git repo files and folders, excluding gitignored paths',
    () async {
      final repo = await initGitRepo('git_ws');
      _writeFile(repo.path, '.gitignore', 'ignored.txt\nbuild/\n*.log\n');
      _writeFile(repo.path, 'README.md', '# Hello');
      _writeFile(repo.path, 'lib/main.dart', 'void main() {}');
      _writeFile(repo.path, 'lib/src/helper.dart', 'int x = 1;');
      _writeFile(repo.path, 'ignored.txt', 'secret');
      _writeFile(repo.path, 'build/output.js', 'compiled');
      _writeFile(repo.path, 'debug.log', 'noise');
      await _runGit(repo.path, ['add', '.gitignore', 'README.md', 'lib']);
      await _runGit(repo.path, ['commit', '-m', 'init']);
      // Untracked non-ignored file should also appear.
      _writeFile(repo.path, 'lib/src/new_file.dart', 'int y = 2;');

      final res = await mentionSearch.searchFolder(repo.path);
      expect(res.isSuccess, isTrue);
      final items = res.valueOrNull!.items;
      final paths = items.map((e) => e.path).toSet();

      expect(
        paths,
        containsAll(<String>[
          'README.md',
          'lib/',
          'lib/main.dart',
          'lib/src/',
          'lib/src/helper.dart',
          'lib/src/new_file.dart',
        ]),
      );
      expect(paths, isNot(contains('ignored.txt')));
      expect(paths, isNot(contains('build/')));
      expect(paths, isNot(contains('build/output.js')));
      expect(paths, isNot(contains('debug.log')));
      expect(paths.any((p) => p == '.git' || p.startsWith('.git/')), isFalse);

      final folders = items
          .where((e) => e.kind == ChatMentionKind.folder)
          .map((e) => e.path);
      expect(folders, containsAll(<String>['lib/', 'lib/src/']));

      // Filtered query ranks matching file first.
      final filtered = await mentionSearch.searchFolder(
        repo.path,
        query: 'helper',
      );
      expect(filtered.valueOrNull!.items.first.path, 'lib/src/helper.dart');
      expect(filtered.valueOrNull!.items.first.label, 'helper.dart');
    },
  );

  test('never returns symlinks pointing outside the chat folder', () async {
    final outside = Directory(p.join(tempDir.path, 'outside'))..createSync();
    _writeFile(outside.path, 'secret.txt', 'do not leak');
    final outsideSub = Directory(p.join(outside.path, 'secret_dir'))
      ..createSync();
    _writeFile(outsideSub.path, 'nested.txt', 'also secret');

    // Test both non-git folder and git repo.
    final plain = Directory(p.join(tempDir.path, 'plain_ws'))..createSync();
    _writeFile(plain.path, 'inside.txt', 'ok');
    final createdFileLink = _tryCreateSymlink(
      p.join(plain.path, 'escape_file.txt'),
      p.join(outside.path, 'secret.txt'),
    );
    final createdDirLink = _tryCreateSymlink(
      p.join(plain.path, 'escape_dir'),
      outsideSub.path,
    );

    final plainRes = await mentionSearch.searchFolder(plain.path);
    expect(plainRes.isSuccess, isTrue);
    final plainPaths = plainRes.valueOrNull!.items.map((e) => e.path).toSet();
    expect(plainPaths, contains('inside.txt'));
    if (createdFileLink) {
      expect(plainPaths, isNot(contains('escape_file.txt')));
    }
    if (createdDirLink) {
      expect(plainPaths, isNot(contains('escape_dir/')));
      expect(plainPaths, isNot(contains('escape_dir/nested.txt')));
    }

    final repo = await initGitRepo('git_symlink_ws');
    _writeFile(repo.path, 'safe.dart', 'void main() {}');
    final gitLink = _tryCreateSymlink(
      p.join(repo.path, 'leak.txt'),
      p.join(outside.path, 'secret.txt'),
    );
    final gitRes = await mentionSearch.searchFolder(repo.path);
    expect(gitRes.isSuccess, isTrue);
    final gitPaths = gitRes.valueOrNull!.items.map((e) => e.path).toSet();
    expect(gitPaths, contains('safe.dart'));
    if (gitLink) {
      expect(gitPaths, isNot(contains('leak.txt')));
    }
  });

  test('respects limit and sets truncated in large folders', () async {
    final repo = await initGitRepo('large_ws');
    for (var i = 0; i < 60; i++) {
      _writeFile(
        repo.path,
        'src/file_${i.toString().padLeft(3, '0')}.dart',
        '',
      );
    }
    final res = await mentionSearch.searchFolder(repo.path, limit: 15);
    expect(res.isSuccess, isTrue);
    expect(res.valueOrNull!.items, hasLength(15));
    expect(res.valueOrNull!.truncated, isTrue);
  });

  test('never lists git-ignored paths when git cannot list the repo', () async {
    final repo = await initGitRepo('git_timeout_ws');
    _writeFile(repo.path, '.gitignore', 'node_modules/\n');
    _writeFile(repo.path, 'app.dart', 'void main() {}');
    _writeFile(repo.path, 'node_modules/pkg/index.js', 'module.exports = 1;');

    final search = FsChatMentionSearch(processRunner: const _TimingOutGit());
    final res = await search.searchFolder(repo.path);
    expect(res.isSuccess, isTrue);
    final paths = res.valueOrNull!.items.map((e) => e.path).toSet();
    expect(paths, isNot(contains('node_modules/')));
    expect(paths, isNot(contains('node_modules/pkg/index.js')));
  });

  test(
    "scratch chat without workspace offers only that chat's attachments",
    () async {
      final scratch1 = (await folderStore.createScratch('chat-1')).valueOrNull!;
      // Put a file in scratch1 — it must NOT be offered because chat-1 has no
      // workspace.
      _writeFile(scratch1, 'scratch_only.txt', 'should not be offered');

      final chat1 = Chat(
        id: 'chat-1',
        title: 'No workspace 1',
        targetKind: ChatTargetKind.scratch,
        targetPath: scratch1,
        harnessId: HarnessId.claudeCode,
        fullPermissions: false,
        createdAt: now,
        updatedAt: now,
        lastUsedAt: now,
      );
      await chatRepo.create(chat1);

      final scratch2 = (await folderStore.createScratch('chat-2')).valueOrNull!;
      final chat2 = Chat(
        id: 'chat-2',
        title: 'No workspace 2',
        targetKind: ChatTargetKind.scratch,
        targetPath: scratch2,
        harnessId: HarnessId.claudeCode,
        fullPermissions: false,
        createdAt: now,
        updatedAt: now,
        lastUsedAt: now,
      );
      await chatRepo.create(chat2);

      // Persist an attachment for chat-1 and another for chat-2.
      await folderStore.writeAttachments('chat-1', [
        ('att-1.txt', utf8.encode('hello from chat 1')),
      ]);
      await folderStore.writeAttachments('chat-2', [
        ('att-2.txt', utf8.encode('hello from chat 2')),
      ]);
      final turn1 = ChatTurn(
        id: 't1',
        chatId: 'chat-1',
        sequence: 1,
        status: ChatTurnStatus.completed,
        startedAt: now,
      );
      final block1 = ChatBlock.userMessage(
        id: 'b1',
        sequence: 1,
        createdAt: now,
        turnId: 't1',
        text: 'hi',
        attachmentIds: const ['att-1'],
      ) as ChatBlockUserMessage;
      await chatRepo.startTurn(
        'chat-1',
        turn: turn1,
        userMessage: block1,
        attachments: [
          (
            ChatAttachment(
              id: 'att-1',
              chatId: 'chat-1',
              blockId: 'b1',
              fileName: 'design-notes.txt',
              mimeType: 'text/plain',
              sizeBytes: 17,
              kind: ChatAttachmentKind.file,
              createdAt: now,
            ),
            'att-1.txt',
          ),
        ],
        now: now,
      );

      final turn2 = ChatTurn(
        id: 't2',
        chatId: 'chat-2',
        sequence: 1,
        status: ChatTurnStatus.completed,
        startedAt: now,
      );
      final block2 = ChatBlock.userMessage(
        id: 'b2',
        sequence: 1,
        createdAt: now,
        turnId: 't2',
        text: 'hi',
        attachmentIds: const ['att-2'],
      ) as ChatBlockUserMessage;
      await chatRepo.startTurn(
        'chat-2',
        turn: turn2,
        userMessage: block2,
        attachments: [
          (
            ChatAttachment(
              id: 'att-2',
              chatId: 'chat-2',
              blockId: 'b2',
              fileName: 'other-chat-secret.txt',
              mimeType: 'text/plain',
              sizeBytes: 17,
              kind: ChatAttachmentKind.file,
              createdAt: now,
            ),
            'att-2.txt',
          ),
        ],
        now: now,
      );

      final response = await handler(
        Request('GET', Uri.parse('http://localhost/chat-1/mentions')),
      );
      expect(response.statusCode, 200);
      final body = ChatMentionsResponse.fromJson(
        jsonDecode(await response.readAsString()) as Map<String, Object?>,
      );
      expect(body.items, hasLength(1));
      expect(body.items.first.kind, ChatMentionKind.attachment);
      expect(body.items.first.label, 'design-notes.txt');
      expect(body.items.first.path, endsWith('att-1.txt'));

      // Query filter works on attachment names.
      final miss = await handler(
        Request('GET', Uri.parse('http://localhost/chat-1/mentions?q=other')),
      );
      expect(miss.statusCode, 200);
      final missBody = ChatMentionsResponse.fromJson(
        jsonDecode(await miss.readAsString()) as Map<String, Object?>,
      );
      expect(missBody.items, isEmpty);
    },
  );

  test('HTTP routes validate limit and serve workspace mentions', () async {
    final repo = await initGitRepo('http_ws');
    _writeFile(repo.path, 'app.dart', 'void main() {}');
    await workspaceRepo.create(
      Workspace(
        id: 'ws-1',
        name: 'http_ws',
        rootPath: repo.path,
        isGit: true,
        createdAt: now,
        updatedAt: now,
      ),
    );

    final ok = await handler(
      Request(
        'GET',
        Uri.parse('http://localhost/mentions?workspaceId=ws-1&q=app'),
      ),
    );
    expect(ok.statusCode, 200);
    final parsed = ChatMentionsResponse.fromJson(
      jsonDecode(await ok.readAsString()) as Map<String, Object?>,
    );
    expect(parsed.items.map((e) => e.path), ['app.dart']);

    final badLimit = await handler(
      Request('GET', Uri.parse('http://localhost/mentions?limit=0')),
    );
    expect(badLimit.statusCode, 400);

    final missingChat = await handler(
      Request('GET', Uri.parse('http://localhost/does-not-exist/mentions')),
    );
    expect(missingChat.statusCode, 404);
  });
}

final class _NoActiveRuns implements ActiveRunLookup {
  const new();

  @override
  Future<Result<Set<String>>> activeTargetFolders(String workspaceId) async =>
      const Success(<String>{});

  @override
  Future<Result<List<({String path, String? branch})>>> preparingWorktrees(
    String workspaceId,
  ) async => const Success([]);
}

final class _StubHarnessService implements HarnessService {
  @override
  HarnessInfo? cachedInfo(HarnessId id) => null;

  @override
  Future<Result<List<HarnessInfo>>> listHarnesses() async => const Success([]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _StubExecutionSettingsService implements ExecutionSettingsService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Simulates git ls-files exceeding its timeout in a large repository.
final class _TimingOutGit implements ProcessRunner {
  const new();

  @override
  Future<ProcessRunResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
    String? workingDirectory,
    Map<String, String>? environment,
  }) async => const ProcessRunResult(
    exitCode: -1,
    stdout: '',
    stderr: '',
    timedOut: true,
  );
}
