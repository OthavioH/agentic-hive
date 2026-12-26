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
  late Future<void> Function() stopBackend;
  final now = DateTime.utc(2026, 12, 6, 12);

  // Starts on the current data folder, the way the kernel does.
  Future<void> startBackendWith(Map<String, Object?> scenario) async {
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
    await chatService.markInterruptedTurns();
    await server.start(startedAt: now);
    // Same order as the dependency container.
    stopBackend = () async {
      await server.stop();
      await gateway.close();
      await manager.dispose();
      await db.close();
    };
    http = openClient(config.socketPath);
  }

  Future<void> startWithScenario(Map<String, Object?> scenario) async {
    dataDir = (await createShortTempDir()).path;
    scenarioDir = Directory(p.join(dataDir, 'scenario'))..createSync();
    await startBackendWith(scenario);
    addTearDown(() async {
      await stopBackend();
      await deleteFolder(Directory(dataDir));
    });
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

  group('a question pending when the backend restarts', () {
    const hanging = {
      'agentCapabilities': {
        'sessionCapabilities': {'resume': <String, Object?>{}},
      },
      'steps': [
        {'hangUntilCancel': true},
      ],
    };

    Future<ChatDetail> detailOf(Chat chat) async =>
        ChatDetail.fromJson((await http.get('/api/v1/chats/${chat.id}')).json);

    Future<SocketResponse> send(Chat chat, String text) => http.post(
      '/api/v1/chats/${chat.id}/messages',
      body: jsonEncode(SendChatMessageRequest(text: text).toJson()),
    );

    Future<SocketResponse> answer(
      Chat chat,
      ChatEventQuestionRequested question,
      List<String> answers,
    ) => http.post(
      '/api/v1/chats/${chat.id}/questions/${question.questionId}/answer',
      body: jsonEncode(AnswerChatQuestionRequest(answers: answers).toJson()),
    );

    // Asks inside the running turn and returns once the question is pending.
    Future<ChatEventQuestionRequested> ask(Chat chat, String question) async {
      final before = (await detailOf(chat)).pendingRequests.length;
      // The restart drops the request, as it drops hive-mcp.
      http
          .post(
            '/api/v1/internal/chats/${chat.id}/ask-human',
            body: jsonEncode({
              'questions': [
                {'question': question},
              ],
            }),
          )
          .ignore();
      while (true) {
        final pending = (await detailOf(chat)).pendingRequests;
        if (pending.length > before) {
          return pending.last as ChatEventQuestionRequested;
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    // Waits for the session, so the restart has one to resume.
    Future<Chat> startAsking() async {
      await startWithScenario(hanging);
      final chat = await createChat();
      await send(chat, 'Paint it');
      while (!File(p.join(chat.targetPath, 'prompt.json')).existsSync()) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      return chat;
    }

    Future<void> restart() async {
      await stopBackend();
      await startBackendWith(hanging);
    }

    test('is offered again and its answer starts one turn in the resumed '
        'session', () async {
      final chat = await startAsking();
      final question = await ask(chat, 'Color?');

      await restart();
      final restored = await detailOf(chat);
      expect(restored.turns.single.status, ChatTurnStatus.interrupted);
      expect(restored.pendingRequests, [question]);
      expect((await answer(chat, question, [' '])).statusCode, 400);
      expect((await answer(chat, question, ['a', 'b'])).statusCode, 400);

      final ws = await WsTestClient.connect(socketPath);
      addTearDown(ws.close);
      final codes = [
        for (final res in await Future.wait([
          answer(chat, question, ['Blue']),
          answer(chat, question, ['Red']),
        ]))
          res.statusCode,
      ];
      expect(codes.where((code) => code == 200), hasLength(1));

      final events = <ChatEventPayload>[];
      while (events.whereType<ChatEventBlockUpserted>().isEmpty) {
        final env = await ws.next();
        if (env.type == WsMessageType.chatEvent) {
          events.add(ChatEventPayload.fromJson(env.payload));
        }
      }
      expect(events.first, isA<ChatEventQuestionResolved>());
      expect(events[1], isA<ChatEventTurnStarted>());

      final answered = await detailOf(chat);
      expect(answered.turns, hasLength(2));
      expect(answered.pendingRequests, isEmpty);
      final message = answered.blocks.whereType<ChatBlockUserMessage>().last;
      expect(
        message.text,
        anyOf('**Q1. Color?**\nBlue', '**Q1. Color?**\nRed'),
      );
      final prompts = File(p.join(chat.targetPath, 'prompts.jsonl'));
      while (prompts.readAsLinesSync().length < 2) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(prompts.readAsLinesSync().last, contains('**Q1. Color?**'));
      expect(
        File(p.join(chat.targetPath, 'session_resume.jsonl')).existsSync(),
        isTrue,
      );
      expect((await answer(chat, question, ['Blue'])).statusCode, 404);
    });

    test('keeps every parallel question, survives a failed answer and a '
        'second restart', () async {
      final chat = await startAsking();
      final first = await ask(chat, 'Color?');
      await ask(chat, 'Size?');

      await restart();
      final folder = Directory(chat.targetPath);
      final moved = folder.renameSync('${chat.targetPath}-moved');
      expect((await answer(chat, first, ['Blue', ''])).statusCode, 409);
      moved.renameSync(chat.targetPath);

      await restart();
      final pending = (await detailOf(chat)).pendingRequests.single;
      expect((pending as ChatEventQuestionRequested).questions, const [
        Question(question: 'Color?'),
        Question(question: 'Size?'),
      ]);
      expect((await answer(chat, first, ['Blue', ''])).statusCode, 200);
      final message = (await detailOf(chat)).blocks
          .whereType<ChatBlockUserMessage>()
          .last;
      expect(
        message.text,
        '**Q1. Color?**\nBlue\n\n**Q2. Size?**\n_(skipped)_',
      );
    });

    test('is dismissed when the user sends another message', () async {
      final chat = await startAsking();
      final question = await ask(chat, 'Color?');

      await restart();
      expect((await send(chat, 'Never mind')).statusCode, 202);
      expect((await detailOf(chat)).pendingRequests, isEmpty);
      expect((await answer(chat, question, ['Blue'])).statusCode, 404);

      await restart();
      expect((await detailOf(chat)).pendingRequests, isEmpty);
    });

    test('is not offered when it was answered or its turn stopped', () async {
      final chat = await startAsking();
      final question = await ask(chat, 'Color?');
      expect((await answer(chat, question, ['Blue'])).statusCode, 200);

      await restart();
      expect((await detailOf(chat)).pendingRequests, isEmpty);

      await send(chat, 'Again');
      await ask(chat, 'Size?');
      await http.post('/api/v1/chats/${chat.id}/stop');

      await restart();
      final detail = await detailOf(chat);
      expect(detail.turns.last.status, ChatTurnStatus.cancelled);
      expect(detail.pendingRequests, isEmpty);
    });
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
