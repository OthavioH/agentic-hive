@Timeout(Duration(seconds: 60))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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
import 'package:shelf/shelf.dart';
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

  Future<
    ({
      ChatSessionManager manager,
      RedirectingDuplexLauncher launcher,
      ChatsHandler chatsHandler,
    })
  >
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
    return (manager: manager, launcher: launcher, chatsHandler: chatsHandler);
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

  test('12b. POST background-shells stop stops a running shell and returns 404 '
      'for an unknown one', () async {
    await startWithScenario({
      'steps': [
        {
          'update': {
            'sessionUpdate': 'tool_call',
            'toolCallId': 'call-1',
            'name': 'exec_command',
            'kind': 'execute',
            'status': 'in_progress',
            'rawInput': {'command': 'npm run watch'},
          },
        },
        {
          'update': {
            'sessionUpdate': 'async_task_spawned',
            'asyncTaskId': 'task-1',
            'name': 'Watch build',
            'taskType': 'shell',
            'canStop': true,
            'toolCallId': 'call-1',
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
      body: jsonEncode(const SendChatMessageRequest(text: 'Watch').toJson()),
    );
    expect(sendRes.statusCode, 202);
    final events = await collectUntilFinished(ws, chat.id);
    expect(
      events,
      contains(
        isA<ChatEventBackgroundShellUpserted>().having(
          (e) => e.shell.status,
          'status',
          ChatBackgroundShellStatus.running,
        ),
      ),
    );

    final unknown = await http.post(
      '/api/v1/chats/${chat.id}/background-shells/missing/stop',
    );
    expect(unknown.statusCode, 404);

    final stopRes = await http.post(
      '/api/v1/chats/${chat.id}/background-shells/task-1/stop',
    );
    expect(stopRes.statusCode, 200);
    final stopped = ChatBackgroundShell.fromJson(stopRes.json);
    expect(stopped.id, 'task-1');
    expect(stopped.status, ChatBackgroundShellStatus.stopped);
    expect(stopped.canStop, isFalse);
  });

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

      final failedId = (firstEvents.last as ChatEventTurnFinished).turn.id;
      final retryPath = '/api/v1/chats/${chat.id}/turns/$failedId/retry';
      final retryRes = await http.post(retryPath);
      expect(retryRes.statusCode, 202);
      final secondEvents = await collectUntilFinished(ws, chat.id);
      expect(
        (secondEvents.last as ChatEventTurnFinished).turn.status,
        ChatTurnStatus.completed,
      );

      final conflictRetry = await http.post(retryPath);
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

  test('queue routes change the queue and broadcast it, and Stop pauses it '
      'until resume', () async {
    await startWithScenario({
      'steps': [
        {'hangUntilCancel': true},
      ],
    });
    final chat = await createChat();
    final ws = await WsTestClient.connect(socketPath);
    addTearDown(ws.close);
    expect((await ws.next()).type, WsMessageType.serverHello);
    final base = '/api/v1/chats/${chat.id}';

    Future<ChatQueue> nextQueue() async {
      while (true) {
        final env = await ws.next();
        if (env.type != WsMessageType.chatEvent) continue;
        final payload = ChatEventPayload.fromJson(env.payload);
        if (payload is ChatEventQueueUpdated) return payload.queue;
      }
    }

    Future<ChatQueue> enqueue(String text) async {
      final res = await http.post(
        '$base/queue',
        body: jsonEncode(SendChatMessageRequest(text: text).toJson()),
      );
      expect(res.statusCode, 202);
      return ChatQueue.fromJson(res.json);
    }

    await http.post(
      '$base/messages',
      body: jsonEncode(const SendChatMessageRequest(text: 'one').toJson()),
    );
    final first = await enqueue('two');
    expect(await nextQueue(), first);
    final [two, three] = (await enqueue('three')).messages;
    await nextQueue();

    final reordered = await http.put(
      '$base/queue',
      body: jsonEncode(
        ReorderChatQueueRequest(messageIds: [three.id, two.id]).toJson(),
      ),
    );
    expect(reordered.statusCode, 200);
    expect((await nextQueue()).messages, [three, two]);

    final edited = await http.put(
      '$base/queue/${three.id}',
      body: jsonEncode(const EditQueuedMessageRequest(text: 'new').toJson()),
    );
    expect(edited.statusCode, 200);
    expect((await nextQueue()).messages.first.text, 'new');

    expect((await http.delete('$base/queue/${two.id}')).statusCode, 200);
    expect((await nextQueue()).messages.single.id, three.id);
    expect((await http.delete('$base/queue/${two.id}')).statusCode, 404);

    expect((await http.post('$base/stop')).statusCode, 200);
    expect((await nextQueue()).pauseReason, ChatQueuePauseReason.stopped);

    // The stopped turn may still be closing; resuming then waits for it.
    expect((await http.post('$base/queue/resume')).statusCode, 200);
    expect((await nextQueue()).pauseReason, isNull);
    expect(await nextQueue(), const ChatQueue());
    expect((await http.post('$base/stop')).statusCode, 200);
    await collectUntilFinished(ws, chat.id);
    final detail = ChatDetail.fromJson((await http.get(base)).json);
    expect(
      [
        for (final block in detail.blocks.whereType<ChatBlockUserMessage>())
          block.text,
      ],
      ['one', 'new'],
    );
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

  test(
    'POST messages rejects body exceeding maxSendMessageBodyBytes with 400',
    () async {
      final ctx = await startWithScenario({'steps': <Object?>[]});
      final chat = await createChat();
      const limit = ChatsHandler.maxSendMessageBodyBytes;

      // 1. Content-Length exceeding the cap is rejected before reading the
      // body.
      final contentLengthRes = await ctx.chatsHandler(
        Request(
          'POST',
          Uri.parse('http://localhost/${chat.id}/messages'),
          headers: {'content-length': '${limit + 1}'},
        ),
      );
      expect(contentLengthRes.statusCode, 400);
      final contentLengthErr = ApiError.fromJson(
        jsonDecode(await contentLengthRes.readAsString()) as JsonMap,
      );
      expect(contentLengthErr.code, ApiErrorCode.badRequest);
      expect(contentLengthErr.message, 'Request body exceeds $limit bytes.');

      // 2. Streamed body without Content-Length exceeding the cap is rejected
      // once the BytesBuilder passes the limit.
      final chunk = Uint8List(1024 * 1024);
      final chunkCount = (limit ~/ chunk.length) + 2;
      final streamedRes = await ctx.chatsHandler(
        Request(
          'POST',
          Uri.parse('http://localhost/${chat.id}/messages'),
          body: Stream<List<int>>.fromIterable(
            List<List<int>>.filled(chunkCount, chunk),
          ),
        ),
      );
      expect(streamedRes.statusCode, 400);
      final streamedErr = ApiError.fromJson(
        jsonDecode(await streamedRes.readAsString()) as JsonMap,
      );
      expect(streamedErr.code, ApiErrorCode.badRequest);
      expect(streamedErr.message, 'Request body exceeds $limit bytes.');

      // 3. Invalid UTF-8 bytes inside the cap return 400 bad_request.
      final badUtf8Res = await ctx.chatsHandler(
        Request(
          'POST',
          Uri.parse('http://localhost/${chat.id}/messages'),
          body: Stream<List<int>>.value(const <int>[0xC3, 0x28]),
        ),
      );
      expect(badUtf8Res.statusCode, 400);
      final badUtf8Err = ApiError.fromJson(
        jsonDecode(await badUtf8Res.readAsString()) as JsonMap,
      );
      expect(badUtf8Err.code, ApiErrorCode.badRequest);

      expect(ctx.launcher.invocations, isEmpty);
    },
  );

  test('PUT settings returns 409 during running turn and broadcasts divider on '
      'agent switch', () async {
    await startWithScenario({
      'steps': [
        {'hangUntilCancel': true},
      ],
    });
    final agentsDir = Directory(configFor(dataDir).agentsDir)
      ..createSync(recursive: true);
    File(p.join(agentsDir.path, 'reviewer.md')).writeAsStringSync(
      '---\nname: Reviewer\ndescription: Reviews code\n---\nReview prompt.\n',
    );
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

    final sendRes = await http.post(
      '/api/v1/chats/${chat.id}/messages',
      body: jsonEncode(const SendChatMessageRequest(text: 'Hang').toJson()),
    );
    expect(sendRes.statusCode, 202);

    // Running turn -> 409 conflict.
    final conflictRes = await http.put(
      '/api/v1/chats/${chat.id}/settings',
      body: jsonEncode(
        const UpdateChatSettingsRequest(
          harnessId: HarnessId.claudeCode,
          agentId: 'reviewer',
          fullPermissions: false,
        ).toJson(),
      ),
    );
    expect(conflictRes.statusCode, 409);
    expect(ApiError.fromJson(conflictRes.json).code, ApiErrorCode.conflict);

    // Cancel the hanging turn and wait for it to finish.
    final cancelRes = await http.post('/api/v1/chats/${chat.id}/stop');
    expect(cancelRes.statusCode, 200);
    await collectUntilFinished(ws, chat.id);

    // Switch agent -> 200, broadcasts blockUpserted divider over WS, and
    // appears in GET /chats/<id>.
    final switchRes = await http.put(
      '/api/v1/chats/${chat.id}/settings',
      body: jsonEncode(
        const UpdateChatSettingsRequest(
          harnessId: HarnessId.claudeCode,
          agentId: 'reviewer',
          fullPermissions: false,
        ).toJson(),
      ),
    );
    expect(switchRes.statusCode, 200);

    ChatBlockDivider? wsDivider;
    for (var i = 0; i < 10; i++) {
      final env = await ws.next();
      if (env.type != WsMessageType.chatEvent) continue;
      final payload = ChatEventPayload.fromJson(env.payload);
      if (payload case ChatEventBlockUpserted(:final block)) {
        if (block is ChatBlockDivider) {
          wsDivider = block;
          break;
        }
      }
    }
    expect(wsDivider, isNotNull);
    expect(wsDivider!.kind, ChatDividerKind.agentChanged);
    expect(wsDivider.label, 'Reviewer');

    final detailRes = await http.get('/api/v1/chats/${chat.id}');
    expect(detailRes.statusCode, 200);
    final detail = ChatDetail.fromJson(
      jsonDecode(detailRes.body) as Map<String, Object?>,
    );
    expect(detail.blocks.whereType<ChatBlockDivider>(), contains(wsDivider));
  });

  test('POST messages copies disk attachments of any type, delivers non-block '
      'files as paths alongside inline blocks, enforces ADR 0050 limits, and '
      'DELETE removes the files', () async {
    await startWithScenario({
      'agentCapabilities': {
        'promptCapabilities': {'image': true, 'embeddedContext': true},
      },
      'steps': <Object?>[
        {
          'update': <String, Object?>{
            'sessionUpdate': 'agent_message_chunk',
            'content': <String, Object?>{'type': 'text', 'text': 'Got all'},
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

    final srcDir = Directory(p.join(dataDir, 'picked'))..createSync();
    final pngBytes = <int>[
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
    ];
    final mp4Bytes = <int>[
      0x00,
      0x00,
      0x00,
      0x18,
      0x66,
      0x74,
      0x79,
      0x70,
      0xFF,
    ];
    final diskPngPath = p.join(srcDir.path, 'disk.png');
    final diskMp4Path = p.join(srcDir.path, 'demo.mp4');
    File(diskPngPath).writeAsBytesSync(pngBytes);
    File(diskMp4Path).writeAsBytesSync(mp4Bytes);

    // Reject path traversal & relative path & > 100 MiB file before sending.
    final badPathRes = await http.post(
      '/api/v1/chats/${chat.id}/messages',
      body: jsonEncode(
        const SendChatMessageRequest(
          attachments: [
            ChatAttachmentPayload(
              fileName: 'rel.mp4',
              path: 'relative/rel.mp4',
            ),
          ],
        ).toJson(),
      ),
    );
    expect(badPathRes.statusCode, 400);

    final hugePath = p.join(srcDir.path, 'huge.mp4');
    File(hugePath).openSync(mode: FileMode.write)
      ..truncateSync(ChatAttachmentLimits.maxOtherFileBytesEach + 1)
      ..closeSync();
    final hugeRes = await http.post(
      '/api/v1/chats/${chat.id}/messages',
      body: jsonEncode(
        SendChatMessageRequest(
          attachments: [
            ChatAttachmentPayload(fileName: 'huge.mp4', path: hugePath),
          ],
        ).toJson(),
      ),
    );
    expect(hugeRes.statusCode, 400);
    expect(ApiError.fromJson(hugeRes.json).message, contains('100 MiB'));

    // Send mixed: inline clipboard PNG + disk PNG + disk MP4.
    final sendRes = await http.post(
      '/api/v1/chats/${chat.id}/messages',
      body: jsonEncode(
        SendChatMessageRequest(
          text: 'Inspect these',
          attachments: [
            ChatAttachmentPayload(
              fileName: 'clip.png',
              mimeType: 'image/png',
              data: base64Encode(pngBytes),
            ),
            ChatAttachmentPayload(fileName: 'disk.png', path: diskPngPath),
            ChatAttachmentPayload(fileName: 'demo.mp4', path: diskMp4Path),
          ],
        ).toJson(),
      ),
    );
    expect(sendRes.statusCode, 202);
    await collectUntilFinished(ws, chat.id);

    final detailRes = await http.get('/api/v1/chats/${chat.id}');
    final detail = ChatDetail.fromJson(detailRes.json);
    expect(detail.attachments, hasLength(3));
    final byName = {for (final a in detail.attachments) a.fileName: a};
    expect(byName['clip.png']!.kind, ChatAttachmentKind.image);
    expect(byName['disk.png']!.kind, ChatAttachmentKind.image);
    expect(byName['demo.mp4']!.kind, ChatAttachmentKind.file);
    expect(byName['demo.mp4']!.mimeType, 'video/mp4');

    // Fake ACP agent received the 2 PNGs as image blocks and the MP4 as a path.
    final prompt = jsonDecode(
      File(p.join(chat.targetPath, 'prompt.json')).readAsStringSync(),
    ) as Map<String, Object?>;
    final promptBlocks = prompt['prompt']! as List<Object?>;
    final imageBlocks = promptBlocks
        .cast<Map<String, Object?>>()
        .where((b) => b['type'] == 'image')
        .toList();
    final textBlocks = promptBlocks
        .cast<Map<String, Object?>>()
        .where((b) => b['type'] == 'text')
        .toList();
    expect(imageBlocks, hasLength(2));
    expect(textBlocks, hasLength(1));
    expect(textBlocks.single['text'], contains('## Chat attachments'));
    expect(textBlocks.single['text'], contains('(demo.mp4)'));

    final mp4Id = byName['demo.mp4']!.id;
    final getMp4 = await http.getBytes(
      '/api/v1/chats/${chat.id}/attachments/$mp4Id',
    );
    expect(getMp4.statusCode, 200);
    expect(getMp4.headers.value('content-type'), 'video/mp4');
    expect(getMp4.bytes, mp4Bytes);

    final attDir = Directory(
      p.join(configFor(dataDir).chatsDir, chat.id, 'attachments'),
    );
    expect(attDir.existsSync(), isTrue);
    expect(attDir.listSync(), hasLength(3));

    final deleteRes = await http.delete('/api/v1/chats/${chat.id}');
    expect(deleteRes.statusCode, 200);
    expect(attDir.existsSync(), isFalse);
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
