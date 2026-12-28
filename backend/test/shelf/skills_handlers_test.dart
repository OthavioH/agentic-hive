import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/api/chats/chats_handler.dart';
import 'package:agentic_hive_backend/src/api/harnesses/harnesses_handler.dart';
import 'package:agentic_hive_backend/src/config/platform_paths.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/agents/local_agent_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/drift_chat_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/file_chat_folder_store.dart';
import 'package:agentic_hive_backend/src/data/harnesses/claude_code_skill_manager.dart';
import 'package:agentic_hive_backend/src/data/workspace/drift_workspace_repository.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/db/database_health_check.dart';
import 'package:agentic_hive_backend/src/domain/agents/agent_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_session_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/acp_harness_profile.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_skill_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_skill_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/settings/execution_settings_service.dart';
import 'package:agentic_hive_backend/src/domain/skills/file_system_opener.dart';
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
  late Directory chatFolder;
  late Directory home;
  late AppDatabase db;
  late DriftChatRepository chats;
  late Handler app;
  late _RecordingOpener opener;
  late List<HarnessId> changed;
  final now = DateTime.utc(2026, 12, 27, 12);

  const chatSkills = '/api/v1/chats/c1/skills';
  const harnessSkills = '/api/v1/harnesses/claude_code/skills';

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('skills_http_');
    chatFolder = Directory(p.join(tempDir.path, 'work'))..createSync();
    home = Directory(p.join(tempDir.path, 'home'));
    File(p.join(home.path, '.claude', 'skills', 'review', 'SKILL.md'))
      ..createSync(recursive: true)
      ..writeAsStringSync('---\nname: review\ndescription: Reviews\n---\n');

    db = AppDatabase.open(File(p.join(tempDir.path, 'app.db')));
    chats = DriftChatRepository(db);
    await chats.create(
      Chat(
        id: 'c1',
        title: 'Test',
        targetKind: ChatTargetKind.scratch,
        targetPath: chatFolder.path,
        harnessId: HarnessId.claudeCode,
        fullPermissions: false,
        createdAt: now,
        updatedAt: now,
        lastUsedAt: now,
      ),
    );

    opener = _RecordingOpener();
    changed = <HarnessId>[];
    final harnesses = _StubHarnessService(now);
    final skills = HarnessSkillService(
      managers: HarnessSkillManagerRegistry([
        ClaudeCodeSkillManager(
          platformPaths: platformPathsFor(
            Platform.operatingSystem,
            environment: {'HOME': home.path, 'USERPROFILE': home.path},
          ),
        ),
      ]),
      harnesses: harnesses,
      opener: opener,
      onSkillsChanged: (id) async => changed.add(id),
    );
    final folders = FileChatFolderStore(
      chatsDir: p.join(tempDir.path, 'chats'),
    );
    final sessions = ChatSessionManager(
      chats: chats,
      folders: folders,
      profiles: const <AcpHarnessProfile>[],
    );
    addTearDown(sessions.dispose);
    app = buildApiHandler(
      statusHandler: StatusHandler(
        databaseHealthCheck: _OkDb(),
        version: '0.1.0',
        dataDir: tempDir.path,
        startedAt: now,
      ),
      shutdownHandler: ShutdownHandler(onShutdown: () async {}),
      webSocketHandler: (_) => Response.notFound('ws'),
      harnessesHandler: HarnessesHandler(
        harnessService: harnesses,
        skillService: skills,
      ),
      chatsHandler: ChatsHandler(
        service: ChatService(
          chats: chats,
          folders: folders,
          workspaces: DriftWorkspaceRepository(db),
          worktrees: WorktreeService(
            git: GitClient(_UnusedRunner()),
            activeRuns: _NoActiveRuns(),
            worktreesDir: p.join(tempDir.path, 'worktrees'),
          ),
          agents: AgentService(
            LocalAgentRepository(agentsDir: p.join(tempDir.path, 'agents')),
          ),
          harnesses: harnesses,
          executionSettings: _StubExecutionSettings(),
          sessions: sessions,
          agentPrompts: const _EmptyAgentResolver(),
          skills: skills,
        ),
      ),
    );
  });

  tearDown(() async {
    await db.close();
    await tempDir.delete(recursive: true);
  });

  Future<Response> send(String method, String path, [Object? body]) async =>
      await app(
        Request(
          method,
          Uri.parse('http://localhost$path'),
          body: body == null ? null : jsonEncode(body),
        ),
      );

  Future<SkillInfo> only(Response response) async {
    expect(response.statusCode, 200);
    return HarnessSkillsResponse.fromJson(
      jsonDecode(await response.readAsString()) as Map<String, Object?>,
    ).skills.single;
  }

  test('a chat lists and switches in its own folder', () async {
    final skill = await only(await send('GET', chatSkills));
    expect((skill.name, skill.description), ('review', 'Reviews'));
    expect(skill.reach, McpServerReach.thisFolder);

    final after = await only(
      await send('PUT', '$chatSkills/${skill.id}', {'enabled': false}),
    );
    expect(after.enabled, isFalse);
    expect(changed, [HarnessId.claudeCode]);
    expect((await only(await send('GET', harnessSkills))).enabled, isTrue);
  });

  test('the Harnesses page switches for every folder', () async {
    final skill = await only(await send('GET', harnessSkills));
    expect(skill.reach, McpServerReach.allFolders);
    await only(
      await send('PUT', '$harnessSkills/${skill.id}', {'enabled': false}),
    );
    expect((await only(await send('GET', chatSkills))).enabled, isFalse);
  });

  test('opens a skill by id and never by path', () async {
    final skill = await only(await send('GET', chatSkills));
    for (final base in [chatSkills, harnessSkills]) {
      for (final target in ['folder', 'skill_file']) {
        final response = await send('POST', '$base/${skill.id}/open', {
          'target': target,
        });
        expect(response.statusCode, 200);
      }
      final path = Uri.encodeComponent(skill.skillFilePath);
      final byPath = await send('POST', '$base/$path/open', {
        'target': 'folder',
      });
      expect(byPath.statusCode, 404);
      final badTarget = await send('POST', '$base/${skill.id}/open', {
        'target': skill.skillFilePath,
      });
      expect(badTarget.statusCode, 400);
    }
    expect(opener.opened, [
      for (var i = 0; i < 2; i++) ...[
        'folder:${skill.skillFilePath}',
        'file:${skill.skillFilePath}',
      ],
    ]);
  });

  test('refuses an unknown skill, a bad body and a missing folder', () async {
    final skill = await only(await send('GET', chatSkills));
    const off = {'enabled': false};
    expect((await send('PUT', '$chatSkills/nope', off)).statusCode, 404);
    expect((await send('PUT', '$harnessSkills/nope', off)).statusCode, 404);
    final bad = await send('PUT', '$chatSkills/${skill.id}', {'enabled': 1});
    expect(bad.statusCode, 400);
    chatFolder.deleteSync(recursive: true);
    final missing = await send('PUT', '$chatSkills/${skill.id}', off);
    expect(missing.statusCode, 409);
    expect(changed, isEmpty);
  });

  test('refuses to switch while a turn is running', () async {
    final skill = await only(await send('GET', chatSkills));
    await chats.startTurn(
      'c1',
      turn: ChatTurn(
        id: 't1',
        chatId: 'c1',
        sequence: 1,
        status: ChatTurnStatus.running,
        startedAt: now,
      ),
      userMessage: ChatBlockUserMessage(
        id: 'b1',
        sequence: 1,
        turnId: 't1',
        createdAt: now,
        text: 'Hi',
      ),
      now: now,
    );
    final response = await send('PUT', '$chatSkills/${skill.id}', {
      'enabled': false,
    });
    expect(response.statusCode, 409);
    expect(changed, isEmpty);
  });
}

final class _RecordingOpener implements FileSystemOpener {
  final List<String> opened = [];

  @override
  Future<Result<void>> openContainingFolder(String filePath) async {
    opened.add('folder:$filePath');
    return const Success<void>(null);
  }

  @override
  Future<Result<void>> openTextFile(String filePath) async {
    opened.add('file:$filePath');
    return const Success<void>(null);
  }
}

final class _UnusedRunner implements ProcessRunner {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _StubHarnessService implements HarnessService {
  new(this._now);

  final DateTime _now;

  @override
  HarnessInfo? cachedInfo(HarnessId id) => HarnessInfo(
    id: id,
    displayName: id.displayName,
    status: HarnessStatus.ready,
    executablePath: 'cli',
    checkedAt: _now,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _StubExecutionSettings implements ExecutionSettingsService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _NoActiveRuns implements ActiveRunLookup {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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

final class _OkDb implements DatabaseHealthCheck {
  @override
  Future<DatabaseStatus> check() async =>
      const DatabaseStatus(ok: true, schemaVersion: 1);
}
