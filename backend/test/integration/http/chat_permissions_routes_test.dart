@Timeout(Duration(seconds: 60))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/agentic_hive_backend.dart';
import 'package:agentic_hive_backend/src/api/chats/chats_handler.dart';
import 'package:agentic_hive_backend/src/api/pauses/pauses_handler.dart';
import 'package:agentic_hive_backend/src/api/workspace/workspaces_handler.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/agents/local_agent_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/drift_chat_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/file_chat_folder_store.dart';
import 'package:agentic_hive_backend/src/data/harnesses/io_process_runner.dart';
import 'package:agentic_hive_backend/src/data/pauses/drift_pause_repository.dart';
import 'package:agentic_hive_backend/src/data/workspace/drift_workspace_repository.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/db/database_health_check.dart';
import 'package:agentic_hive_backend/src/domain/agents/agent_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_session_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/nodes/claude_code_node.dart';
import 'package:agentic_hive_backend/src/domain/pauses/pause_service.dart';
import 'package:agentic_hive_backend/src/domain/result_contract/human_pause_gateway.dart';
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
import 'package:agentic_hive_backend/src/ws/ws_gateway.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';
import '../websocket/support/ws_harness.dart';
import 'support/harness.dart';

void main() {
  late String dataDir;
  late Directory scenarioDir;
  late AppDatabase db;
  late DriftChatRepository chatRepo;
  late BackendServer server;
  late WsGateway gateway;
  late SocketHttpClient http;
  late String socketPath;
  final now = DateTime.utc(2026, 12, 6, 12);

  Future<ChatSessionManager> startWithScenario(
    Map<String, Object?> scenario,
  ) async {
    dataDir = (await createShortTempDir()).path;
    scenarioDir = Directory(p.join(dataDir, 'scenario'))..createSync();
    final config = configFor(dataDir);
    socketPath = config.socketPath;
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

    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, scenario),
    );
    final manager = ChatSessionManager(
      chats: chatRepo,
      folders: folderStore,
      profiles: [
        ClaudeCodeAcpNode(
          processLauncher: launcher,
          resultContract: const FileResultContract(),
          agentPromptResolver: const ToolAgentResolver(),
        ),
      ],
    );

    final wsService = WorkspaceService(
      workspaces: wsRepo,
      capabilities: const WorkspaceCapabilitiesService(git),
      chats: chatRepo,
      chatFolders: folderStore,
      chatSessions: manager,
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
      ]),
      executionSettings: _FakeExecutionSettingsService(),
      sessions: manager,
      agentPrompts: const ToolAgentResolver(),
    );
    final pauseService = PauseService(
      pauses: DriftPauseRepository(db),
      pauseGateway: _NoopPauseGateway(),
      resumePausedRun: (_, {required input}) async =>
          throw UnimplementedError(),
    );

    final registry = ConnectionRegistry();
    gateway = WsGateway(
      registry: registry,
      pingInterval: const Duration(seconds: 30),
      serverVersion: backendVersion,
      chatSessions: manager,
    );

    final chatsHandler = ChatsHandler(service: chatService);
    final handler = buildApiHandler(
      statusHandler: StatusHandler(
        databaseHealthCheck: DriftDatabaseHealthCheck(db),
        version: backendVersion,
        dataDir: dataDir,
        startedAt: now,
      ),
      shutdownHandler: ShutdownHandler(onShutdown: () async {}),
      webSocketHandler: gateway.handler,
      workspacesHandler: WorkspacesHandler(service: wsService),
      chatsHandler: chatsHandler,
      pausesHandler: PausesHandler(service: pauseService),
    );

    server = BackendServer(
      handler: handler,
      socket: LocalSocket(
        config.socketPath,
        maxPathBytes: paths.maxSocketPathBytes,
      ),
      serverInfo: ServerInfoFile(config.serverInfoPath),
      connections: registry,
      version: backendVersion,
    );
    await server.start(startedAt: now);
    addTearDown(() async {
      await manager.dispose();
      await gateway.close();
      await server.stop();
      await db.close();
      await deleteFolder(Directory(dataDir));
    });
    http = openClient(config.socketPath);
    return manager;
  }

  Future<Chat> createChat() async {
    final res = await http.post(
      '/api/v1/chats',
      body: jsonEncode(
        const CreateChatRequest(fullPermissions: false).toJson(),
      ),
    );
    expect(res.statusCode, 201);
    return Chat.fromJson(res.json);
  }

  test('permission answer routes, GET pendingRequests, PUT fullPermissions '
      'during turn, pauses isolation, and Origin rejection', () async {
    await startWithScenario({
      'steps': [
        {
          'request': {
            'method': 'session/request_permission',
            'params': {
              'sessionId': 'sess-1',
              'toolCall': {'title': 'Write foo.dart', 'kind': 'edit'},
              'options': [
                {
                  'optionId': 'opt-allow',
                  'name': 'Allow once',
                  'kind': 'allow_once',
                },
                {
                  'optionId': 'opt-reject',
                  'name': 'Reject once',
                  'kind': 'reject_once',
                },
              ],
            },
          },
        },
        {
          'respond': {'stopReason': 'end_turn'},
        },
      ],
    });

    final ws = await WsTestClient.connect(socketPath);
    addTearDown(ws.close);
    final chat = await createChat();

    final sendRes = await http.post(
      '/api/v1/chats/${chat.id}/messages',
      body: jsonEncode(const SendChatMessageRequest(text: 'Edit').toJson()),
    );
    expect(sendRes.statusCode, 202);

    // Wait for permissionRequested WS event and verify no pauseCreated frame.
    late ChatEventPermissionRequested permReq;
    while (true) {
      final env = await ws.next();
      expect(env.type, isNot(WsMessageType.pauseCreated));
      if (env.type == WsMessageType.chatEvent) {
        final payload = ChatEventPayload.fromJson(env.payload);
        if (payload is ChatEventPermissionRequested &&
            payload.chatId == chat.id) {
          permReq = payload;
          break;
        }
      }
    }

    // GET /api/v1/chats/<id> includes pendingRequests.
    final detailRes = await http.get('/api/v1/chats/${chat.id}');
    expect(detailRes.statusCode, 200);
    final detail = ChatDetail.fromJson(detailRes.json);
    expect(detail.pendingRequests, [permReq]);

    // GET /api/v1/pauses is empty.
    final pausesRes = await http.get('/api/v1/pauses');
    expect(pausesRes.statusCode, 200);
    expect(pausesRes.json['items'], isEmpty);

    // PUT /settings with only fullPermissions during running turn -> 200.
    final toggleRes = await http.put(
      '/api/v1/chats/${chat.id}/settings',
      body: jsonEncode(
        UpdateChatSettingsRequest(
          harnessId: chat.harnessId,
          fullPermissions: true,
        ).toJson(),
      ),
    );
    expect(toggleRes.statusCode, 200);

    // PUT /settings with model change during running turn -> 409.
    final modelRes = await http.put(
      '/api/v1/chats/${chat.id}/settings',
      body: jsonEncode(
        UpdateChatSettingsRequest(
          harnessId: chat.harnessId,
          model: 'opus',
          fullPermissions: true,
        ).toJson(),
      ),
    );
    expect(modelRes.statusCode, 409);

    // Bad optionId -> 400.
    final badOpt = await http.post(
      '/api/v1/chats/${chat.id}/permissions/${permReq.requestId}/answer',
      body: jsonEncode(
        const AnswerChatPermissionRequest(optionId: 'nope').toJson(),
      ),
    );
    expect(badOpt.statusCode, 400);

    // Unknown requestId -> 404.
    final unknownReq = await http.post(
      '/api/v1/chats/${chat.id}/permissions/missing/answer',
      body: jsonEncode(
        const AnswerChatPermissionRequest(optionId: 'opt-allow').toJson(),
      ),
    );
    expect(unknownReq.statusCode, 404);

    // Valid optionId -> 200.
    final okAns = await http.post(
      '/api/v1/chats/${chat.id}/permissions/${permReq.requestId}/answer',
      body: jsonEncode(
        const AnswerChatPermissionRequest(optionId: 'opt-allow').toJson(),
      ),
    );
    expect(okAns.statusCode, 200);
    expect(okAns.json['resolved'], isTrue);

    // Wait for turnFinished.
    while (true) {
      final env = await ws.next();
      if (env.type == WsMessageType.chatEvent) {
        final payload = ChatEventPayload.fromJson(env.payload);
        if (payload is ChatEventTurnFinished && payload.chatId == chat.id) {
          break;
        }
      }
    }
  });

  test('internal ask-human blocks until answered, handles 404/409/400, and rejects Origin', () async {
    await startWithScenario({
      'steps': [
        {'hangUntilCancel': true},
      ],
    });

    final chat = await createChat();

    // Origin header rejected.
    final originRes = await http.post(
      '/api/v1/internal/chats/${chat.id}/ask-human',
      headers: const {'Origin': 'https://evil.example'},
      body: jsonEncode({
        'questions': [
          {'question': 'Blocked?'},
        ],
      }),
    );
    expect(originRes.statusCode, 403);

    // Unknown chat -> 404.
    final missingChat = await http.post(
      '/api/v1/internal/chats/missing-chat/ask-human',
      body: jsonEncode({
        'questions': [
          {'question': 'Hello?'},
        ],
      }),
    );
    expect(missingChat.statusCode, 404);

    // No active turn -> 409.
    final noTurn = await http.post(
      '/api/v1/internal/chats/${chat.id}/ask-human',
      body: jsonEncode({
        'questions': [
          {'question': 'Hello?'},
        ],
      }),
    );
    expect(noTurn.statusCode, 409);

    final ws = await WsTestClient.connect(socketPath);
    addTearDown(ws.close);

    final sendRes = await http.post(
      '/api/v1/chats/${chat.id}/messages',
      body: jsonEncode(const SendChatMessageRequest(text: 'Ask').toJson()),
    );
    expect(sendRes.statusCode, 202);

    // Start blocking ask-human request.
    final askFuture = http.post(
      '/api/v1/internal/chats/${chat.id}/ask-human',
      body: jsonEncode({
        'questions': [
          {
            'question': 'Target?',
            'suggestions': ['A', 'B'],
          },
        ],
      }),
    );

    late ChatEventQuestionRequested qReq;
    while (true) {
      final env = await ws.next();
      expect(env.type, isNot(WsMessageType.pauseCreated));
      if (env.type == WsMessageType.chatEvent) {
        final payload = ChatEventPayload.fromJson(env.payload);
        if (payload is ChatEventQuestionRequested &&
            payload.chatId == chat.id) {
          qReq = payload;
          break;
        }
      }
    }

    // Wrong answer count -> 400.
    final wrongCount = await http.post(
      '/api/v1/chats/${chat.id}/questions/${qReq.questionId}/answer',
      body: jsonEncode(
        const AnswerChatQuestionRequest(answers: ['A', 'B']).toJson(),
      ),
    );
    expect(wrongCount.statusCode, 400);

    // All blank -> 400.
    final allBlank = await http.post(
      '/api/v1/chats/${chat.id}/questions/${qReq.questionId}/answer',
      body: jsonEncode(
        const AnswerChatQuestionRequest(answers: ['   ']).toJson(),
      ),
    );
    expect(allBlank.statusCode, 400);

    // Valid answer -> 200 and ask-human returns {answer}.
    final okAnswer = await http.post(
      '/api/v1/chats/${chat.id}/questions/${qReq.questionId}/answer',
      body: jsonEncode(
        const AnswerChatQuestionRequest(answers: ['B']).toJson(),
      ),
    );
    expect(okAnswer.statusCode, 200);
    expect(okAnswer.json['resolved'], isTrue);

    final askRes = await askFuture;
    expect(askRes.statusCode, 200);
    expect(askRes.json['answer'], contains('B'));

    await http.post('/api/v1/chats/${chat.id}/stop');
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

final class _NoActiveRuns implements ActiveRunLookup {
  @override
  Future<Result<Set<String>>> activeTargetFolders(String workspaceId) async =>
      const Success(<String>{});

  @override
  Future<Result<List<({String path, String? branch})>>> preparingWorktrees(
    String workspaceId,
  ) async => const Success([]);
}

final class _NoopPauseGateway implements HumanPauseGateway {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
