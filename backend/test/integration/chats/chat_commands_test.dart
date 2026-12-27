@Timeout(Duration(seconds: 60))
library;

import 'dart:async';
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
import 'package:agentic_hive_backend/src/domain/chats/chat_commands_service.dart';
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
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';
import '../http/support/harness.dart';

void main() {
  late Directory tempDir;
  late Directory scenarioDir;
  late AppDatabase db;
  late DriftChatRepository chatRepo;
  late FileChatFolderStore folderStore;
  final now = DateTime.utc(2026, 12, 27, 12);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('chat_commands_');
    scenarioDir = Directory(p.join(tempDir.path, 'scenario'))..createSync();
    db = AppDatabase.open(File(p.join(tempDir.path, 'app.db')));
    chatRepo = DriftChatRepository(db);
    folderStore = FileChatFolderStore(chatsDir: p.join(tempDir.path, 'chats'));
  });

  tearDown(() async {
    await db.close();
    await deleteFolder(tempDir);
  });

  Future<void> waitUntilDead(int pid) async {
    for (var i = 0; i < 60; i++) {
      if (!isProcessAlive(pid)) return;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    fail('Probe process $pid was still alive after timeout');
  }

  test('readAvailableCommands collects commands sent before session/new and '
      'kills probe process', () async {
    final cwd = Directory(p.join(tempDir.path, 'cwd1'))..createSync();
    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, {
        'commandsBeforeSessionNew': [
          {'name': 'compact', 'description': 'Compact context'},
          {
            'name': 'review',
            'description': 'Review PR',
            'input': {'hint': 'PR number'},
          },
        ],
      }),
    );
    final node = ClaudeCodeAcpNode(
      processLauncher: launcher,
      resultContract: const FileResultContract(),
      agentPromptResolver: const ToolAgentResolver(),
    );

    final commands = await node.readAvailableCommands(
      workingDirectory: cwd.path,
      waitForCommands: const Duration(seconds: 2),
      settle: const Duration(milliseconds: 50),
    );
    expect(commands.map((c) => c.name), ['compact', 'review']);
    expect(commands.last.inputHint, 'PR number');
    expect(File(p.join(cwd.path, 'prompts.jsonl')).existsSync(), isFalse);
    final pid = jsonDecode(
      File(p.join(cwd.path, 'agent.pid')).readAsStringSync(),
    ) as int;
    await waitUntilDead(pid);
  });

  test(
    'readAvailableCommands keeps latest update sent after session/new',
    () async {
      final cwd = Directory(p.join(tempDir.path, 'cwd2'))..createSync();
      final launcher = RedirectingDuplexLauncher(
        writeScenario(scenarioDir, {
          'commandsAfterSessionNewDelayMs': 30,
          'commandsAfterSessionNew': [
            [
              {'name': 'old', 'description': 'Initial list'},
            ],
            [
              {'name': 'compact', 'description': 'Compact context'},
              {'name': r'$ship', 'description': 'Ship skill'},
            ],
          ],
        }),
      );
      final node = ClaudeCodeAcpNode(
        processLauncher: launcher,
        resultContract: const FileResultContract(),
        agentPromptResolver: const ToolAgentResolver(),
      );

      final commands = await node.readAvailableCommands(
        workingDirectory: cwd.path,
        waitForCommands: const Duration(seconds: 2),
        settle: const Duration(milliseconds: 80),
      );
      expect(commands.map((c) => c.name), ['compact', r'$ship']);
      final pid = jsonDecode(
        File(p.join(cwd.path, 'agent.pid')).readAsStringSync(),
      ) as int;
      await waitUntilDead(pid);
    },
  );

  test('readAvailableCommands returns empty when harness sends none', () async {
    final cwd = Directory(p.join(tempDir.path, 'cwd3'))..createSync();
    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, const <String, Object?>{}),
    );
    final node = ClaudeCodeAcpNode(
      processLauncher: launcher,
      resultContract: const FileResultContract(),
      agentPromptResolver: const ToolAgentResolver(),
    );

    final commands = await node.readAvailableCommands(
      workingDirectory: cwd.path,
      waitForCommands: const Duration(milliseconds: 200),
      settle: const Duration(milliseconds: 50),
    );
    expect(commands, isEmpty);
    final pid = jsonDecode(
      File(p.join(cwd.path, 'agent.pid')).readAsStringSync(),
    ) as int;
    await waitUntilDead(pid);
  });

  test('HTTP routes serve commands before first message, emit live updates, '
      'and forward harness commands unchanged', () async {
    final dataDir = (await createTempDir()).path;
    final config = configFor(dataDir);
    final paths = currentPlatformPaths();
    await LocalSocket(
      config.socketPath,
      maxPathBytes: paths.maxSocketPathBytes,
    ).prepare();

    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, {
        'commandsAfterSessionNew': [
          [
            {'name': 'compact', 'description': 'Compact context'},
            {
              'name': 'review',
              'description': 'Review code',
              'input': {'hint': 'PR'},
            },
            {
              'name': 'my-skill',
              'description': 'Run skill',
              '_meta': {
                'jetbrains': {
                  'air': {
                    'kind': 'skill',
                    'skillPath': '/tmp/my-skill/SKILL.md',
                  },
                },
              },
            },
          ],
        ],
        'steps': [
          {
            'update': {
              'sessionUpdate': 'available_commands_update',
              'availableCommands': [
                {'name': 'compact', 'description': 'Updated compact'},
                {'name': 'extra', 'description': 'Added mid-turn'},
              ],
            },
          },
          {
            'respond': {'stopReason': 'end_turn'},
          },
        ],
      }),
    );

    final profile = ClaudeCodeAcpNode(
      processLauncher: launcher,
      resultContract: const FileResultContract(),
      agentPromptResolver: const ToolAgentResolver(),
    );
    final commandsService = DefaultChatCommandsService(profiles: [profile]);
    final sessions = ChatSessionManager(
      chats: chatRepo,
      folders: folderStore,
      profiles: [profile],
      commands: commandsService,
    );
    final wsRepo = DriftWorkspaceRepository(db);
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
      ]),
      executionSettings: _FakeExecutionSettingsService(),
      sessions: sessions,
      agentPrompts: const ToolAgentResolver(),
      commands: commandsService,
    );
    final server = BackendServer(
      handler: buildApiHandler(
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
      ),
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
      commandsService.dispose();
      await sessions.dispose();
      await server.stop();
    });

    final http = openClient(config.socketPath);

    // Bad/missing harnessId -> 400.
    expect((await http.get('/api/v1/chats/commands')).statusCode, 400);
    expect(
      (await http.get('/api/v1/chats/commands?harnessId=nope')).statusCode,
      400,
    );
    // Origin header -> 403.
    expect(
      (await http.get(
        '/api/v1/chats/commands?harnessId=claude_code',
        headers: {'Origin': 'http://evil'},
      )).statusCode,
      403,
    );

    // Pre-chat commands route works before any chat exists.
    final preRes = await http.get(
      '/api/v1/chats/commands?harnessId=claude_code',
    );
    expect(preRes.statusCode, 200);
    final preBody = ChatCommandsResponse.fromJson(preRes.json);
    expect(preBody.commands.map((c) => c.name), [
      'compact',
      'review',
      'my-skill',
    ]);
    expect(preBody.commands[1].inputHint, 'PR');
    expect(preBody.commands[2].group, ChatCommandGroup.skills);
    expect(launcher.invocations, hasLength(1));

    // Create a workspace chat and fetch its commands before the first message.
    final wsDir = await createTempDir();
    final wsRes = await http.post(
      '/api/v1/workspaces',
      body: jsonEncode(CreateWorkspaceRequest(rootPath: wsDir.path).toJson()),
    );
    final ws = Workspace.fromJson(wsRes.json);
    final createRes = await http.post(
      '/api/v1/chats',
      body: jsonEncode(CreateChatRequest(workspaceId: ws.id).toJson()),
    );
    final chat = Chat.fromJson(createRes.json);

    final chatCmdRes = await http.get('/api/v1/chats/${chat.id}/commands');
    expect(chatCmdRes.statusCode, 200);
    expect(
      ChatCommandsResponse.fromJson(chatCmdRes.json).commands
          .map((c) => c.name),
      ['compact', 'review', 'my-skill'],
    );
    expect(launcher.invocations, hasLength(2));

    // Second fetch hits cache (no new spawn).
    await http.get('/api/v1/chats/${chat.id}/commands');
    expect(launcher.invocations, hasLength(2));

    // Send a harness command; verify it is forwarded unchanged and mid-turn
    // available_commands_update is emitted and recorded.
    final events = <ChatEventPayload>[];
    final sub = sessions.events.listen(events.add);
    addTearDown(sub.cancel);
    final finished = sessions.events.firstWhere(
      (e) => e is ChatEventTurnFinished && e.chatId == chat.id,
    );
    final sendRes = await http.post(
      '/api/v1/chats/${chat.id}/messages',
      body: jsonEncode(
        const SendChatMessageRequest(text: '/review PR 42').toJson(),
      ),
    );
    expect(sendRes.statusCode, 202);
    await finished;

    final prompts = [
      for (final line in File(
        p.join(chat.targetPath, 'prompts.jsonl'),
      ).readAsLinesSync())
        if (line.trim().isNotEmpty) jsonDecode(line) as Map<String, Object?>,
    ];
    final sentBlocks = prompts.single['prompt']! as List<Object?>;
    expect(
      (sentBlocks.first! as Map<String, Object?>)['text'],
      '/review PR 42',
    );

    final cmdEvents = events
        .whereType<ChatEventAvailableCommandsUpdated>()
        .toList();
    expect(cmdEvents, isNotEmpty);
    expect(cmdEvents.last.commands.map((c) => c.name), ['compact', 'extra']);

    // Cache now reflects the live update.
    final afterRes = await http.get('/api/v1/chats/${chat.id}/commands');
    expect(
      ChatCommandsResponse.fromJson(afterRes.json).commands.map((c) => c.name),
      ['compact', 'extra'],
    );
  });

  test(
    'available_commands_update is not discarded during session/load',
    () async {
      final cwd = Directory(p.join(tempDir.path, 'load_chat'))..createSync();
      final chat = Chat(
        id: 'c-load',
        title: 'Load',
        targetKind: ChatTargetKind.scratch,
        targetPath: cwd.path,
        harnessId: HarnessId.claudeCode,
        fullPermissions: false,
        createdAt: now,
        updatedAt: now,
        lastUsedAt: now,
      );
      await chatRepo.create(chat);
      await chatRepo.setExternalSessionId(chat.id, 'sess-existing');

      final launcher = RedirectingDuplexLauncher(
        writeScenario(scenarioDir, {
          'agentCapabilities': {'loadSession': true},
          'loadHistory': [
            {
              'sessionUpdate': 'available_commands_update',
              'availableCommands': [
                {'name': 'restored', 'description': 'From load'},
              ],
            },
            {
              'sessionUpdate': 'agent_message_chunk',
              'content': {'type': 'text', 'text': 'Old replay'},
            },
          ],
          'steps': [
            {
              'respond': {'stopReason': 'end_turn'},
            },
          ],
        }),
      );
      final sessions = ChatSessionManager(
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
      addTearDown(sessions.dispose);

      final events = <ChatEventPayload>[];
      final sub = sessions.events.listen(events.add);
      addTearDown(sub.cancel);
      final finished = sessions.events.firstWhere(
        (e) => e is ChatEventTurnFinished && e.chatId == chat.id,
      );
      await sessions.send(chat, 'Continue');
      await finished;

      expect(
        events
            .whereType<ChatEventAvailableCommandsUpdated>()
            .single
            .commands
            .map((c) => c.name),
        ['restored'],
      );
      expect(
        events.whereType<ChatEventBlockUpserted>().where(
          (e) => e.block is ChatBlockAgentMessage,
        ),
        isEmpty,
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
