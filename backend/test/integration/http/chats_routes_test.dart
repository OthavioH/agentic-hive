@Timeout(Duration(seconds: 60))
library;

import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/agentic_hive_backend.dart';
import 'package:agentic_hive_backend/src/api/chats/chats_handler.dart';
import 'package:agentic_hive_backend/src/api/workspace/workspaces_handler.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/agents/local_agent_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/drift_chat_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/file_chat_folder_store.dart';
import 'package:agentic_hive_backend/src/data/harnesses/io_process_runner.dart';
import 'package:agentic_hive_backend/src/data/workspace/drift_workspace_repository.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/db/database_health_check.dart';
import 'package:agentic_hive_backend/src/domain/agents/agent_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_session_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/settings/execution_settings_service.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_capabilities_service.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_service.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_backend/src/http/api_handler.dart';
import 'package:agentic_hive_backend/src/http/handlers/shutdown_handler.dart';
import 'package:agentic_hive_backend/src/http/handlers/status_handler.dart';
import 'package:agentic_hive_backend/src/server/backend_server.dart';
import 'package:agentic_hive_backend/src/server/local_socket.dart';
import 'package:agentic_hive_backend/src/server/server_info_file.dart';
import 'package:agentic_hive_backend/src/ws/connection_registry.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';
import 'support/harness.dart';

void main() {
  late String dataDir;
  late AppDatabase db;
  late DriftChatRepository chatRepo;
  late BackendServer server;
  late SocketHttpClient http;
  final now = DateTime.utc(2026, 12, 6, 12);

  setUp(() async {
    dataDir = (await createTempDir()).path;
    final config = configFor(dataDir);
    final paths = currentPlatformPaths();
    await LocalSocket(
      config.socketPath,
      maxPathBytes: paths.maxSocketPathBytes,
    ).prepare();

    db = AppDatabase.open(File(config.databasePath));
    chatRepo = DriftChatRepository(db);
    final wsRepo = DriftWorkspaceRepository(db);
    final folderStore = FileChatFolderStore(chatsDir: config.chatsDir);
    const git = GitClient(IoProcessRunner());

    final wsService = WorkspaceService(
      workspaces: wsRepo,
      capabilities: const WorkspaceCapabilitiesService(git),
      chats: chatRepo,
      chatFolders: folderStore,
    );
    final chatService = ChatService(
      chats: chatRepo,
      folders: folderStore,
      workspaces: wsRepo,
      worktrees: WorktreeService(
        git: git,
        activeRuns: _NoActiveRuns(),
        worktreesDir: config.worktreesDir,
      ),
      agents: AgentService(LocalAgentRepository(agentsDir: config.agentsDir)),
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
      sessions: ChatSessionManager(
        chats: chatRepo,
        folders: folderStore,
        profiles: const [],
      ),
      agentPrompts: const ToolAgentResolver(),
    );

    final handler = buildApiHandler(
      statusHandler: StatusHandler(
        databaseHealthCheck: DriftDatabaseHealthCheck(db),
        version: backendVersion,
        dataDir: dataDir,
        startedAt: now,
      ),
      shutdownHandler: ShutdownHandler(onShutdown: () async {}),
      webSocketHandler: (_) => Response.notFound(''),
      workspacesHandler: WorkspacesHandler(service: wsService),
      chatsHandler: ChatsHandler(service: chatService),
    );

    server = BackendServer(
      handler: handler,
      socket: LocalSocket(
        config.socketPath,
        maxPathBytes: paths.maxSocketPathBytes,
      ),
      serverInfo: ServerInfoFile(config.serverInfoPath),
      connections: ConnectionRegistry(),
      version: backendVersion,
    );
    await server.start(startedAt: now);
    addTearDown(() async {
      await server.stop();
      await db.close();
    });
    http = openClient(config.socketPath);
  });

  test(
    'CRUD lifecycle, workspace filter, preset, and DELETE workspace cascade',
    () async {
      final wsDir = await createTempDir();
      final wsRes = await http.post(
        '/api/v1/workspaces',
        body: jsonEncode(CreateWorkspaceRequest(rootPath: wsDir.path).toJson()),
      );
      expect(wsRes.statusCode, 201);
      final ws = Workspace.fromJson(wsRes.json);

      // GET /preset (must not be captured by /<id>).
      final presetRes = await http.get('/api/v1/chats/preset');
      expect(presetRes.statusCode, 200);
      expect(
        ChatPreset.fromJson(presetRes.json).harnessId,
        HarnessId.claudeCode,
      );

      // POST / (scratch) -> 201.
      final createRes = await http.post(
        '/api/v1/chats',
        body: jsonEncode(const CreateChatRequest().toJson()),
      );
      expect(createRes.statusCode, 201);
      final scratch = Chat.fromJson(createRes.json);
      expect(scratch.targetKind, ChatTargetKind.scratch);

      // POST / (workspace) -> 201.
      final createWsRes = await http.post(
        '/api/v1/chats',
        body: jsonEncode(CreateChatRequest(workspaceId: ws.id).toJson()),
      );
      expect(createWsRes.statusCode, 201);
      final wsChat = Chat.fromJson(createWsRes.json);

      // GET / -> 200 (all and filtered).
      final listAll = await http.get('/api/v1/chats');
      expect(listAll.statusCode, 200);
      expect(ChatListResponse.fromJson(listAll.json).items.length, 2);

      final listWs = await http.get('/api/v1/chats?workspaceId=${ws.id}');
      expect(listWs.statusCode, 200);
      expect(ChatListResponse.fromJson(listWs.json).items.map((c) => c.id), [
        wsChat.id,
      ]);

      // GET /<id> -> 200.
      final getRes = await http.get('/api/v1/chats/${scratch.id}');
      expect(getRes.statusCode, 200);
      expect(ChatDetail.fromJson(getRes.json).chat.id, scratch.id);

      // PATCH /<id> -> 200.
      final renameRes = await http.patch(
        '/api/v1/chats/${scratch.id}',
        body: jsonEncode(const RenameChatRequest(title: 'My Chat').toJson()),
      );
      expect(renameRes.statusCode, 200);
      expect(Chat.fromJson(renameRes.json).title, 'My Chat');

      // PUT /<id>/settings -> 200.
      final settingsRes = await http.put(
        '/api/v1/chats/${scratch.id}/settings',
        body: jsonEncode(
          const UpdateChatSettingsRequest(
            harnessId: HarnessId.codex,
            fullPermissions: true,
          ).toJson(),
        ),
      );
      expect(settingsRes.statusCode, 200);
      expect(Chat.fromJson(settingsRes.json).harnessId, HarnessId.codex);

      // DELETE /<id> -> 200, then GET -> 404.
      final delRes = await http.delete('/api/v1/chats/${scratch.id}');
      expect(delRes.statusCode, 200);
      expect(delRes.json, {'id': scratch.id, 'deleted': true});
      expect((await http.get('/api/v1/chats/${scratch.id}')).statusCode, 404);

      // DELETE /api/v1/workspaces/<id> cascades to wsChat.
      final delWs = await http.delete('/api/v1/workspaces/${ws.id}');
      expect(delWs.statusCode, 200);
      expect((await http.get('/api/v1/chats/${wsChat.id}')).statusCode, 404);
    },
  );

  test('Origin rejection, validation errors, active turn conflict, and '
      'folderMissing', () async {
    final createRes = await http.post(
      '/api/v1/chats',
      body: jsonEncode(const CreateChatRequest().toJson()),
    );
    final chat = Chat.fromJson(createRes.json);

    // Origin header rejected with 403 on every route.
    final originHeaders = {'Origin': 'http://evil'};
    for (final res in [
      await http.get('/api/v1/chats', headers: originHeaders),
      await http.get('/api/v1/chats/preset', headers: originHeaders),
      await http.post('/api/v1/chats', headers: originHeaders, body: '{}'),
      await http.get('/api/v1/chats/${chat.id}', headers: originHeaders),
      await http.patch(
        '/api/v1/chats/${chat.id}',
        headers: originHeaders,
        body: '{}',
      ),
      await http.put(
        '/api/v1/chats/${chat.id}/settings',
        headers: originHeaders,
        body: '{}',
      ),
      await http.delete('/api/v1/chats/${chat.id}', headers: originHeaders),
    ]) {
      expect(res.statusCode, 403);
      expect(ApiError.fromJson(res.json).code, ApiErrorCode.originNotAllowed);
    }

    // Bad JSON / blank title -> 400 bad_request.
    final badJson = await http.post('/api/v1/chats', body: 'not json');
    expect(badJson.statusCode, 400);
    expect(ApiError.fromJson(badJson.json).code, ApiErrorCode.badRequest);

    final blankTitle = await http.patch(
      '/api/v1/chats/${chat.id}',
      body: jsonEncode(const RenameChatRequest(title: '   ').toJson()),
    );
    expect(blankTitle.statusCode, 400);
    expect(ApiError.fromJson(blankTitle.json).code, ApiErrorCode.badRequest);

    // Active turn -> PUT settings 409 conflict.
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
        text: 'go',
      ),
      now: now,
    );
    final activeSettings = await http.put(
      '/api/v1/chats/${chat.id}/settings',
      body: jsonEncode(
        const UpdateChatSettingsRequest(
          harnessId: HarnessId.codex,
          fullPermissions: false,
        ).toJson(),
      ),
    );
    expect(activeSettings.statusCode, 409);
    expect(ApiError.fromJson(activeSettings.json).code, ApiErrorCode.conflict);

    // Folder missing -> GET 200 folderMissing: true, PUT settings 409
    // chat_folder_missing without recreating folder, PATCH & DELETE succeed.
    Directory(chat.targetPath).deleteSync(recursive: true);

    final getMissing = await http.get('/api/v1/chats/${chat.id}');
    expect(getMissing.statusCode, 200);
    expect(ChatDetail.fromJson(getMissing.json).chat.folderMissing, isTrue);
    expect(Directory(chat.targetPath).existsSync(), isFalse);

    final putMissing = await http.put(
      '/api/v1/chats/${chat.id}/settings',
      body: jsonEncode(
        const UpdateChatSettingsRequest(
          harnessId: HarnessId.codex,
          fullPermissions: false,
        ).toJson(),
      ),
    );
    expect(putMissing.statusCode, 409);
    final err = ApiError.fromJson(putMissing.json);
    expect(err.code, ApiErrorCode.chatFolderMissing);
    expect(err.details?['path'], chat.targetPath);
    expect(Directory(chat.targetPath).existsSync(), isFalse);

    expect(
      (await http.patch(
        '/api/v1/chats/${chat.id}',
        body: jsonEncode(const RenameChatRequest(title: 'Renamed').toJson()),
      )).statusCode,
      200,
    );
    expect((await http.delete('/api/v1/chats/${chat.id}')).statusCode, 200);
    expect(Directory(p.dirname(chat.targetPath)).existsSync(), isFalse);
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
