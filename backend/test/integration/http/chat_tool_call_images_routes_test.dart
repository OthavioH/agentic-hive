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
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';
import '../websocket/support/ws_harness.dart';
import 'support/harness.dart';

const String _onePixelPngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
    'WjR9awAAAABJRU5ErkJggg==';
final Uint8List _pngBytes = base64Decode(_onePixelPngBase64);

void main() {
  late String dataDir;
  late AppDatabase db;
  late DriftChatRepository chatRepo;
  late FileChatFolderStore folderStore;
  late BackendServer server;
  late WsGateway gateway;
  late SocketHttpClient http;
  late ChatSessionManager manager;
  final now = DateTime.utc(2026, 12, 27, 12);

  setUp(() async {
    dataDir = (await createShortTempDir()).path;
    final scenarioDir = Directory(p.join(dataDir, 'scenario'))..createSync();
    final config = configFor(dataDir);
    final paths = currentPlatformPaths();
    await LocalSocket(
      config.socketPath,
      maxPathBytes: paths.maxSocketPathBytes,
    ).prepare();

    db = AppDatabase.open(File(config.databasePath));
    chatRepo = DriftChatRepository(db);
    final wsRepo = DriftWorkspaceRepository(db);
    folderStore = FileChatFolderStore(chatsDir: config.chatsDir);
    const git = GitClient(IoProcessRunner());

    manager = ChatSessionManager(
      chats: chatRepo,
      folders: folderStore,
      pathContext: paths.context,
      profiles: [
        ClaudeCodeAcpNode(
          processLauncher: RedirectingDuplexLauncher(
            writeScenario(scenarioDir, {'steps': <Object?>[]}),
          ),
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
      harnesses: _FakeHarnessService(),
      executionSettings: _FakeExecutionSettingsService(),
      sessions: manager,
      agentPrompts: const ToolAgentResolver(),
      pathContext: paths.context,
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
    http = openClient(config.socketPath);
  });

  tearDown(() async {
    await manager.dispose();
    await gateway.close();
    await server.stop();
    await db.close();
    await deleteFolder(Directory(dataDir));
  });

  Future<Chat> createChat(String id, String folderPath) async {
    Directory(folderPath).createSync(recursive: true);
    final chat = Chat(
      id: id,
      title: id,
      targetKind: ChatTargetKind.scratch,
      targetPath: folderPath,
      harnessId: HarnessId.claudeCode,
      fullPermissions: false,
      createdAt: now,
      updatedAt: now,
      lastUsedAt: now,
    );
    await chatRepo.create(chat);
    return chat;
  }

  test('serves only images belonging to the chat tool calls and rejects '
      'cross-chat, wrong-block, traversal, symlink-escape, missing, and '
      'non-image requests', () async {
    final chatADir = p.join(dataDir, 'ws-a');
    final chatBDir = p.join(dataDir, 'ws-b');
    final outsideDir = Directory(p.join(dataDir, 'outside'))..createSync();
    final chatA = await createChat('chat-a', chatADir);
    final chatB = await createChat('chat-b', chatBDir);

    final validWorkspaceFile = File(p.join(chatADir, 'shot.png'))
      ..writeAsBytesSync(_pngBytes);
    final fakePngFile = File(p.join(chatADir, 'disguised.png'))
      ..writeAsStringSync('not actually a png');
    final outsideFile = File(p.join(outsideDir.path, 'secret.png'))
      ..writeAsBytesSync(_pngBytes);

    final written = await folderStore.writeToolImage(
      chatA.id,
      imageId: 'inline-1',
      extension: 'png',
      bytes: _pngBytes,
    );
    expect(written.isSuccess, isTrue);

    final images = <ChatToolImage>[
      const ChatToolImage(
        id: 'inline-1',
        fileName: 'inline.png',
        mimeType: 'image/png',
      ),
      ChatToolImage(
        id: 'file-ok',
        fileName: 'shot.png',
        path: validWorkspaceFile.path,
      ),
      ChatToolImage(
        id: 'file-missing',
        fileName: 'deleted.png',
        path: p.join(chatADir, 'deleted.png'),
      ),
      ChatToolImage(
        id: 'file-fake',
        fileName: 'disguised.png',
        path: fakePngFile.path,
      ),
      ChatToolImage(
        id: 'file-outside',
        fileName: 'secret.png',
        path: outsideFile.path,
      ),
    ];

    final escapeLink = Link(p.join(chatADir, 'escape.png'));
    var createdLink = false;
    try {
      escapeLink.createSync(outsideFile.path);
      createdLink = true;
      images.add(
        ChatToolImage(
          id: 'file-symlink',
          fileName: 'escape.png',
          path: escapeLink.path,
        ),
      );
    } on FileSystemException {
      // Windows without symlink privileges.
    }

    await chatRepo.upsertBlock(
      chatA.id,
      ChatBlock.toolCall(
        id: 'block-1',
        sequence: 1,
        createdAt: now,
        toolCallId: 'tc-1',
        title: 'Read images',
        kind: 'read',
        status: 'completed',
        images: images,
      ),
      now: now,
    );
    await chatRepo.upsertBlock(
      chatA.id,
      ChatBlock.toolCall(
        id: 'block-2',
        sequence: 2,
        createdAt: now,
        toolCallId: 'tc-2',
        title: 'Other call',
        kind: 'read',
        status: 'completed',
        images: const [
          ChatToolImage(
            id: 'other-img',
            fileName: 'other.png',
            mimeType: 'image/png',
          ),
        ],
      ),
      now: now,
    );

    // 1. Serves stored inline image.
    final inlineRes = await http.getBytes(
      '/api/v1/chats/${chatA.id}/tool-calls/block-1/images/inline-1',
    );
    expect(inlineRes.statusCode, 200);
    expect(inlineRes.headers.value('content-type'), 'image/png');
    expect(inlineRes.headers.value('x-content-type-options'), 'nosniff');
    expect(inlineRes.bytes, _pngBytes);

    // 2. Serves image file in the chat's folder.
    final fileRes = await http.getBytes(
      '/api/v1/chats/${chatA.id}/tool-calls/block-1/images/file-ok',
    );
    expect(fileRes.statusCode, 200);
    expect(fileRes.headers.value('content-type'), 'image/png');
    expect(fileRes.bytes, _pngBytes);

    // 3. Rejects Origin header.
    final originRes = await http.get(
      '/api/v1/chats/${chatA.id}/tool-calls/block-1/images/inline-1',
      headers: {'Origin': 'http://evil.example'},
    );
    expect(originRes.statusCode, 403);

    // 4. Rejects wrong chatId, unknown blockId, unknown/cross-block imageId.
    expect(
      (await http.get(
        '/api/v1/chats/${chatB.id}/tool-calls/block-1/images/inline-1',
      )).statusCode,
      404,
    );
    expect(
      (await http.get(
        '/api/v1/chats/${chatA.id}/tool-calls/missing/images/inline-1',
      )).statusCode,
      404,
    );
    expect(
      (await http.get(
        '/api/v1/chats/${chatA.id}/tool-calls/block-1/images/other-img',
      )).statusCode,
      404,
    );
    expect(
      (await http.get(
        '/api/v1/chats/${chatA.id}/tool-calls/block-1/images/..%2Fsecret',
      )).statusCode,
      404,
    );

    // 5. Missing file returns 404 without leaking host path.
    final missingRes = await http.get(
      '/api/v1/chats/${chatA.id}/tool-calls/block-1/images/file-missing',
    );
    expect(missingRes.statusCode, 404);
    expect(missingRes.body, isNot(contains(chatADir)));

    // 6. Disguised non-image file returns 400.
    final fakeRes = await http.get(
      '/api/v1/chats/${chatA.id}/tool-calls/block-1/images/file-fake',
    );
    expect(fakeRes.statusCode, 400);
    expect(fakeRes.body, isNot(contains(chatADir)));

    // 7. Tampered path outside workspace returns 404 without leaking path.
    final outsideRes = await http.get(
      '/api/v1/chats/${chatA.id}/tool-calls/block-1/images/file-outside',
    );
    expect(outsideRes.statusCode, 404);
    expect(outsideRes.body, isNot(contains(outsideDir.path)));

    // 8. Symlink escaping workspace returns 404 without leaking target path.
    if (createdLink) {
      final symRes = await http.get(
        '/api/v1/chats/${chatA.id}/tool-calls/block-1/images/file-symlink',
      );
      expect(symRes.statusCode, 404);
      expect(symRes.body, isNot(contains(outsideDir.path)));
    }
  });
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

final class _FakeHarnessService implements HarnessService {
  @override
  Future<Result<List<HarnessInfo>>> listHarnesses() async => Success([
    HarnessInfo(
      id: HarnessId.claudeCode,
      displayName: 'Claude Code',
      status: HarnessStatus.ready,
      adapterStatus: HarnessAdapterStatus.acpInUse,
      checkedAt: DateTime.utc(2026, 12, 27),
    ),
  ]);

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
