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
import 'package:agentic_hive_backend/src/domain/nodes/claude_code_node.dart';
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

  Future<({ChatSessionManager manager, RedirectingDuplexLauncher launcher})>
  startWithScenario(Map<String, Object?> scenario) async {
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

    final registry = ConnectionRegistry();
    gateway = WsGateway(
      registry: registry,
      pingInterval: const Duration(seconds: 30),
      serverVersion: backendVersion,
      chatSessions: manager,
    );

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
      chatsHandler: ChatsHandler(service: chatService),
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
    return (manager: manager, launcher: launcher);
  }

  Future<Chat> createChat() async {
    final res = await http.post(
      '/api/v1/chats',
      body: jsonEncode(const CreateChatRequest().toJson()),
    );
    expect(res.statusCode, 201);
    return Chat.fromJson(res.json);
  }

  Future<List<ChatEventPayload>> collectUntilFinished(
    WsTestClient ws,
    String chatId,
  ) async {
    final events = <ChatEventPayload>[];
    while (true) {
      final env = await ws.next();
      if (env.type != WsMessageType.chatEvent) continue;
      final payload = ChatEventPayload.fromJson(env.payload);
      if (payload.chatId != chatId) continue;
      events.add(payload);
      if (payload is ChatEventTurnFinished) return events;
    }
  }

  test(
    '11. POST messages returns 202, streams WS events, and persists blocks',
    () async {
      await startWithScenario({
        'steps': [
          {
            'update': {
              'sessionUpdate': 'agent_message_chunk',
              'content': {'type': 'text', 'text': 'Hi '},
            },
          },
          {
            'update': {
              'sessionUpdate': 'agent_message_chunk',
              'content': {'type': 'text', 'text': 'there'},
            },
          },
          {
            'respond': {'stopReason': 'end_turn'},
          },
        ],
      });
      final chat = await createChat();

      final ws = await WsTestClient.connect(socketPath);
      addTearDown(ws.close);
      expect((await ws.next()).type, WsMessageType.serverHello);

      final sendRes = await http.post(
        '/api/v1/chats/${chat.id}/messages',
        body: jsonEncode(const SendChatMessageRequest(text: 'Hello').toJson()),
      );
      expect(sendRes.statusCode, 202);
      expect(ChatTurn.fromJson(sendRes.json).status, ChatTurnStatus.running);

      final events = await collectUntilFinished(ws, chat.id);
      expect(events, [
        isA<ChatEventTurnStarted>(),
        isA<ChatEventBlockUpserted>().having(
          (e) => e.block,
          'block',
          isA<ChatBlockUserMessage>(),
        ),
        isA<ChatEventBlockUpserted>().having(
          (e) => e.block,
          'block',
          isA<ChatBlockAgentMessage>(),
        ),
        isA<ChatEventMarkdownDelta>(),
        isA<ChatEventTurnFinished>().having(
          (e) => e.turn.status,
          'status',
          ChatTurnStatus.completed,
        ),
      ]);

      final getRes = await http.get('/api/v1/chats/${chat.id}');
      expect(getRes.statusCode, 200);
      final detail = ChatDetail.fromJson(getRes.json);
      expect(detail.blocks, hasLength(2));
      expect((detail.blocks[1] as ChatBlockAgentMessage).markdown, 'Hi there');
    },
  );

  test(
    '12. POST stop cancels running turn and returns 409 when idle',
    () async {
      await startWithScenario({
        'steps': [
          {'hangUntilCancel': true},
        ],
      });
      final chat = await createChat();

      final idleStop = await http.post('/api/v1/chats/${chat.id}/stop');
      expect(idleStop.statusCode, 409);

      final ws = await WsTestClient.connect(socketPath);
      addTearDown(ws.close);
      expect((await ws.next()).type, WsMessageType.serverHello);

      final sendRes = await http.post(
        '/api/v1/chats/${chat.id}/messages',
        body: jsonEncode(const SendChatMessageRequest(text: 'Wait').toJson()),
      );
      expect(sendRes.statusCode, 202);
      // Wait until turnStarted arrives.
      while (true) {
        final env = await ws.next();
        if (env.type == WsMessageType.chatEvent &&
            ChatEventPayload.fromJson(env.payload) is ChatEventTurnStarted) {
          break;
        }
      }

      final stopRes = await http.post('/api/v1/chats/${chat.id}/stop');
      expect(stopRes.statusCode, 200);
      expect(ChatTurn.fromJson(stopRes.json).status, ChatTurnStatus.cancelled);
    },
  );

  test(
    '13. POST retry returns 202 after failed turn and 409 after completed',
    () async {
      await startWithScenario({
        'turns': [
          [
            {
              'errorResponse': {'code': -32000, 'message': 'Auth failed'},
            },
          ],
          [
            {
              'respond': {'stopReason': 'end_turn'},
            },
          ],
        ],
      });
      final chat = await createChat();

      final ws = await WsTestClient.connect(socketPath);
      addTearDown(ws.close);
      expect((await ws.next()).type, WsMessageType.serverHello);

      ws.sendText(
        WsEnvelope(
          type: WsMessageType.chatViewed,
          id: 'v-1',
          payload: ChatPresencePayload(chatId: chat.id).toJson(),
        ).encode(),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      await http.post(
        '/api/v1/chats/${chat.id}/messages',
        body: jsonEncode(const SendChatMessageRequest(text: 'Try me').toJson()),
      );
      final firstEvents = await collectUntilFinished(ws, chat.id);
      expect(
        (firstEvents.last as ChatEventTurnFinished).turn.status,
        ChatTurnStatus.failed,
      );

      final retryRes = await http.post('/api/v1/chats/${chat.id}/retry');
      expect(retryRes.statusCode, 202);
      final secondEvents = await collectUntilFinished(ws, chat.id);
      expect(
        (secondEvents.last as ChatEventTurnFinished).turn.status,
        ChatTurnStatus.completed,
      );

      final conflictRetry = await http.post('/api/v1/chats/${chat.id}/retry');
      expect(conflictRetry.statusCode, 409);
    },
  );

  test(
    '14. POST messages returns 409 chat_folder_missing without recreating',
    () async {
      final ctx = await startWithScenario({'steps': <Object?>[]});
      final chat = await createChat();
      Directory(chat.targetPath).deleteSync(recursive: true);

      final res = await http.post(
        '/api/v1/chats/${chat.id}/messages',
        body: jsonEncode(const SendChatMessageRequest(text: 'Hello').toJson()),
      );
      expect(res.statusCode, 409);
      expect(ApiError.fromJson(res.json).code, ApiErrorCode.chatFolderMissing);
      expect(Directory(chat.targetPath).existsSync(), isFalse);
      expect(ctx.launcher.invocations, isEmpty);
    },
  );

  test('15. WS presence keeps session alive then closes on chat.closed; '
      'blank chatId returns WS error', () async {
    final ctx = await startWithScenario({
      'steps': [
        {
          'respond': {'stopReason': 'end_turn'},
        },
      ],
    });
    final chat = await createChat();

    final ws = await WsTestClient.connect(socketPath);
    addTearDown(ws.close);
    expect((await ws.next()).type, WsMessageType.serverHello);

    ws.sendText(
      WsEnvelope(
        type: WsMessageType.chatViewed,
        id: 'v-1',
        payload: ChatPresencePayload(chatId: chat.id).toJson(),
      ).encode(),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));

    await http.post(
      '/api/v1/chats/${chat.id}/messages',
      body: jsonEncode(const SendChatMessageRequest(text: 'Hi').toJson()),
    );
    await collectUntilFinished(ws, chat.id);
    expect(ctx.manager.isLive(chat.id), isTrue);

    ws.sendText(
      WsEnvelope(
        type: WsMessageType.chatClosed,
        id: 'c-1',
        payload: ChatPresencePayload(chatId: chat.id).toJson(),
      ).encode(),
    );
    for (var i = 0; i < 40 && ctx.manager.isLive(chat.id); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(ctx.manager.isLive(chat.id), isFalse);

    ws.sendText(
      WsEnvelope(
        type: WsMessageType.chatViewed,
        id: 'bad-1',
        payload: const ChatPresencePayload(chatId: '   ').toJson(),
      ).encode(),
    );
    final errEnv = await ws.next();
    expect(errEnv.type, WsMessageType.error);
    expect(
      WsErrorPayload.fromJson(errEnv.payload).code,
      WsErrorCode.invalidMessage,
    );
  });

  test('16. Origin header on new routes returns 403', () async {
    await startWithScenario({'steps': <Object?>[]});
    final chat = await createChat();

    final res = await http.post(
      '/api/v1/chats/${chat.id}/messages',
      headers: {'Origin': 'http://evil.example'},
      body: jsonEncode(const SendChatMessageRequest(text: 'Hi').toJson()),
    );
    expect(res.statusCode, 403);
  });

  test('POST messages supports attachment-only send and GET attachment serves '
      'bytes', () async {
    await startWithScenario({
      'steps': <Object?>[
        {
          'update': <String, Object?>{
            'sessionUpdate': 'agent_message_chunk',
            'content': <String, Object?>{'type': 'text', 'text': 'Seen'},
          },
        },
        {'stopReason': 'end_turn'},
      ],
    });
    final chat = await createChat();

    // Empty text without attachments -> 400.
    final emptyRes = await http.post(
      '/api/v1/chats/${chat.id}/messages',
      body: jsonEncode(const SendChatMessageRequest().toJson()),
    );
    expect(emptyRes.statusCode, 400);

    final txtBytes = utf8.encode('hello attachment');
    final res = await http.post(
      '/api/v1/chats/${chat.id}/messages',
      body: jsonEncode(
        SendChatMessageRequest(
          attachments: [
            ChatAttachmentPayload(
              fileName: 'shot.txt',
              mimeType: 'text/plain',
              data: base64Encode(txtBytes),
            ),
          ],
        ).toJson(),
      ),
    );
    expect(res.statusCode, 202);

    // Wait for turn to finish so DB and file are settled.
    late ChatDetail detail;
    for (var i = 0; i < 40; i++) {
      final detailRes = await http.get('/api/v1/chats/${chat.id}');
      detail = ChatDetail.fromJson(
        jsonDecode(detailRes.body) as Map<String, Object?>,
      );
      if (detail.turns.isNotEmpty && !detail.turns.last.status.isActive) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(detail.attachments, hasLength(1));
    final att = detail.attachments.single;
    final userBlock = detail.blocks.whereType<ChatBlockUserMessage>().single;
    expect(att.blockId, userBlock.id);
    expect(userBlock.attachmentIds, [att.id]);
    expect(detail.chat.title, 'shot.txt');

    final getAtt = await http.get(
      '/api/v1/chats/${chat.id}/attachments/${att.id}',
    );
    expect(getAtt.statusCode, 200);
    expect(getAtt.headers.value('content-type'), 'text/plain');
    expect(getAtt.body, 'hello attachment');

    final missingAtt = await http.get(
      '/api/v1/chats/${chat.id}/attachments/does-not-exist',
    );
    expect(missingAtt.statusCode, 404);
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
