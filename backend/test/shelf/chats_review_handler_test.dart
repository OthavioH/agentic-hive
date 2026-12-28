import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/api/chats/chats_handler.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/agents/local_agent_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/drift_chat_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/file_chat_folder_store.dart';
import 'package:agentic_hive_backend/src/data/chats/fs_chat_review_watcher.dart';
import 'package:agentic_hive_backend/src/data/chats/git_chat_review_reader.dart';
import 'package:agentic_hive_backend/src/data/harnesses/io_process_runner.dart';
import 'package:agentic_hive_backend/src/data/watching/folder_tree_watcher.dart';
import 'package:agentic_hive_backend/src/data/workspace/drift_workspace_repository.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/db/database_health_check.dart';
import 'package:agentic_hive_backend/src/domain/agents/agent_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_review_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_session_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/acp_harness_profile.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/settings/execution_settings_service.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_backend/src/http/api_handler.dart';
import 'package:agentic_hive_backend/src/http/handlers/shutdown_handler.dart';
import 'package:agentic_hive_backend/src/http/handlers/status_handler.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  late Directory tempDir;
  late Directory repoDir;
  late AppDatabase db;
  late FsChatReviewWatcher watcher;
  late ChatSessionManager sessions;
  late Handler api;
  final now = DateTime.utc(2026, 12, 27, 12);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('chats_review_shelf_');
    repoDir = Directory(p.join(tempDir.path, 'repo'))..createSync();
    await Process.run('git', const <String>[
      'init',
      '-b',
      'main',
    ], workingDirectory: repoDir.path);
    await Process.run('git', const <String>[
      'config',
      'user.name',
      'Test',
    ], workingDirectory: repoDir.path);
    await Process.run('git', const <String>[
      'config',
      'user.email',
      't@e.com',
    ], workingDirectory: repoDir.path);
    File(p.join(repoDir.path, 'a.txt')).writeAsStringSync('hello\n');
    await Process.run('git', const <String>[
      'add',
      'a.txt',
    ], workingDirectory: repoDir.path);
    await Process.run('git', const <String>[
      'commit',
      '-m',
      'init',
    ], workingDirectory: repoDir.path);
    File(p.join(repoDir.path, 'a.txt')).writeAsStringSync('hello world\n');

    db = AppDatabase.open(File(p.join(tempDir.path, 'app.db')));
    final chatRepo = DriftChatRepository(db);
    await chatRepo.create(
      Chat(
        id: 'c1',
        title: 'Test',
        targetKind: ChatTargetKind.scratch,
        targetPath: repoDir.path,
        harnessId: HarnessId.claudeCode,
        fullPermissions: false,
        createdAt: now,
        updatedAt: now,
        lastUsedAt: now,
      ),
    );

    const runner = IoProcessRunner();
    final folders = FileChatFolderStore(
      chatsDir: p.join(tempDir.path, 'chats'),
    );
    sessions = ChatSessionManager(
      chats: chatRepo,
      folders: folders,
      profiles: const <AcpHarnessProfile>[],
    );
    final service = ChatService(
      chats: chatRepo,
      folders: folders,
      workspaces: DriftWorkspaceRepository(db),
      worktrees: WorktreeService(
        git: const GitClient(runner),
        activeRuns: _NoActiveRuns(),
        worktreesDir: p.join(tempDir.path, 'worktrees'),
      ),
      agents: AgentService(
        LocalAgentRepository(agentsDir: p.join(tempDir.path, 'agents')),
      ),
      harnesses: _StubHarnessService(),
      executionSettings: _StubExecutionSettings(),
      sessions: sessions,
      agentPrompts: const _EmptyAgentResolver(),
      now: () => now,
    );
    watcher = FsChatReviewWatcher(
      tree: currentFolderTreeWatcher(processRunner: runner),
      debounceDuration: const Duration(milliseconds: 50),
    );
    final reviewService = ChatReviewService(
      chats: chatRepo,
      reader: GitChatReviewReader(processRunner: runner),
      watcher: watcher,
    );
    final chatsHandler = ChatsHandler(
      service: service,
      reviewService: reviewService,
    );
    api = buildApiHandler(
      statusHandler: StatusHandler(
        databaseHealthCheck: _HealthyDb(),
        version: '0.1.0',
        dataDir: tempDir.path,
        startedAt: now,
      ),
      shutdownHandler: ShutdownHandler(onShutdown: () async {}),
      webSocketHandler: (_) => Response.notFound('no ws'),
      chatsHandler: chatsHandler,
    );
  });

  tearDown(() async {
    await watcher.close();
    await sessions.dispose();
    await db.close();
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  test('GET review summary and diff succeed', () async {
    final summaryRes = await api(
      Request('GET', Uri.parse('http://localhost/api/v1/chats/c1/review')),
    );
    expect(summaryRes.statusCode, 200);
    final summary = ChatReviewSummary.fromJson(
      jsonDecode(await summaryRes.readAsString()) as Map<String, Object?>,
    );
    expect(summary.isGitRepo, isTrue);
    expect(summary.files.single.path, 'a.txt');

    final diffRes = await api(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/chats/c1/review/diff?path=a.txt'),
      ),
    );
    expect(diffRes.statusCode, 200);
    final diff = ChatReviewFileDiff.fromJson(
      jsonDecode(await diffRes.readAsString()) as Map<String, Object?>,
    );
    expect(diff.unifiedDiff, contains('+hello world'));
  });

  test('rejects Origin header with 403', () async {
    final res = await api(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/chats/c1/review'),
        headers: const <String, String>{'origin': 'https://evil.example'},
      ),
    );
    expect(res.statusCode, 403);
  });

  test('returns 404 for unknown chatId and 400 for invalid queries', () async {
    final notFound = await api(
      Request('GET', Uri.parse('http://localhost/api/v1/chats/nope/review')),
    );
    expect(notFound.statusCode, 404);

    final missingPath = await api(
      Request('GET', Uri.parse('http://localhost/api/v1/chats/c1/review/diff')),
    );
    expect(missingPath.statusCode, 400);

    final traversal = await api(
      Request(
        'GET',
        Uri.parse(
          'http://localhost/api/v1/chats/c1/review/diff?path=../secret.txt',
        ),
      ),
    );
    expect(traversal.statusCode, 400);

    final badSource = await api(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/chats/c1/review?source=bogus'),
      ),
    );
    expect(badSource.statusCode, 400);

    final futureSource = await api(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/chats/c1/review?source=branch'),
      ),
    );
    expect(futureSource.statusCode, 400);
  });

  test(
    'GET review/file serves files inside folder and blocks escapes',
    () async {
      final ok = await api(
        Request(
          'GET',
          Uri.parse('http://localhost/api/v1/chats/c1/review/file?path=a.txt'),
        ),
      );
      expect(ok.statusCode, 200);
      final file = ChatReviewFileContent.fromJson(
        jsonDecode(await ok.readAsString()) as Map<String, Object?>,
      );
      expect(file.path, 'a.txt');
      expect(file.isBinary, isFalse);
      expect(file.content, 'hello world\n');
      expect(file.lineCount, 1);

      final missingParam = await api(
        Request(
          'GET',
          Uri.parse('http://localhost/api/v1/chats/c1/review/file'),
        ),
      );
      expect(missingParam.statusCode, 400);

      final traversal = await api(
        Request(
          'GET',
          Uri.parse(
            'http://localhost/api/v1/chats/c1/review/file?path=../secret.txt',
          ),
        ),
      );
      expect(traversal.statusCode, 400);

      final missingFile = await api(
        Request(
          'GET',
          Uri.parse(
            'http://localhost/api/v1/chats/c1/review/file?path=does_not_exist.txt',
          ),
        ),
      );
      expect(missingFile.statusCode, 404);

      final origin = await api(
        Request(
          'GET',
          Uri.parse('http://localhost/api/v1/chats/c1/review/file?path=a.txt'),
          headers: const <String, String>{'origin': 'https://evil.example'},
        ),
      );
      expect(origin.statusCode, 403);
    },
  );
}

final class _HealthyDb implements DatabaseHealthCheck {
  @override
  Future<DatabaseStatus> check() async =>
      const DatabaseStatus(ok: true, schemaVersion: 1);
}

final class _StubHarnessService implements HarnessService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _StubExecutionSettings implements ExecutionSettingsService {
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
  ) async => const Success<List<({String path, String? branch})>>(
    <({String path, String? branch})>[],
  );
}

final class _EmptyAgentResolver implements AgentPromptResolver {
  const new();

  @override
  Future<Result<String>> resolvePrompt(
    String id, {
    String? workspaceRoot,
  }) async => const FailureResult(NotFoundFailure('No agent'));

  @override
  Future<Result<ResolvedAgent>> resolveAgent(
    String id, {
    String? workspaceRoot,
  }) async => const FailureResult(NotFoundFailure('No agent'));
}
