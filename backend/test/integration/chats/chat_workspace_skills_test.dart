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
import 'package:agentic_hive_backend/src/data/skills/local_agents_skill_discovery_service.dart';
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
  late Directory fakeHome;
  late AppDatabase db;
  late DriftChatRepository chatRepo;
  late FileChatFolderStore folderStore;
  final now = DateTime.utc(2026, 12, 27, 14);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('chat_ws_skills_');
    scenarioDir = Directory(p.join(tempDir.path, 'scenario'))..createSync();
    fakeHome = Directory(p.join(tempDir.path, 'home'))..createSync();
    db = AppDatabase.open(File(p.join(tempDir.path, 'app.db')));
    chatRepo = DriftChatRepository(db);
    folderStore = FileChatFolderStore(chatsDir: p.join(tempDir.path, 'chats'));
  });

  tearDown(() async {
    await db.close();
    await deleteFolder(tempDir);
  });

  String writeSkill(String root, String folder, String contents) {
    final dir = Directory(p.join(root, '.agents', 'skills', folder))
      ..createSync(recursive: true);
    final file = File(p.join(dir.path, 'SKILL.md'))
      ..writeAsStringSync(contents);
    return file.resolveSymbolicLinksSync();
  }

  List<String> readPrompts(String targetPath) => [
    for (final line in File(
      p.join(targetPath, 'prompts.jsonl'),
    ).readAsLinesSync())
      if (line.trim().isNotEmpty)
        ((jsonDecode(line) as Map<String, Object?>)['prompt']! as List<Object?>)
                .cast<Map<String, Object?>>()
                .first['text']!
            as String,
  ];

  test('merges workspace and home .agents/skills, skips malformed, delivers '
      'unknown SKILL.md, keeps known verbatim, and shows short name', () async {
    final dataDir = (await createTempDir()).path;
    final wsDir = await createTempDir();
    final config = configFor(dataDir);
    final paths = platformPathsFor(
      Platform.operatingSystem,
      environment: <String, String>{
        'HOME': fakeHome.path,
        'USERPROFILE': fakeHome.path,
      },
    );
    await LocalSocket(
      config.socketPath,
      maxPathBytes: paths.maxSocketPathBytes,
    ).prepare();

    // Workspace-only unknown skill.
    final deploySkillPath = writeSkill(
      wsDir.path,
      'deploy',
      '---\nname: deploy\ndescription: Deploy workspace app\n---\nSteps\n',
    );
    // Global-only unknown skill.
    final globalOnlyPath = writeSkill(
      fakeHome.path,
      'global-only',
      '---\nname: global-only\ndescription: Global helper\n---\nSteps\n',
    );
    // Shared skill: workspace beats global AND overrides harness global copy.
    final wsOverridePath = writeSkill(
      wsDir.path,
      'shared-skill',
      '---\nname: shared-skill\ndescription: Workspace shared\n---\nWS\n',
    );
    final globalSharedPath = writeSkill(
      fakeHome.path,
      'shared-skill',
      '---\nname: shared-skill\ndescription: Global shared\n---\nGlobal\n',
    );
    // Native skill known to harness at the exact same global path.
    final nativeSkillPath = writeSkill(
      fakeHome.path,
      'native-skill',
      '---\nname: native-skill\ndescription: Native global\n---\nNative\n',
    );
    // Malformed skill folders that must be skipped.
    Directory(p.join(wsDir.path, '.agents', 'skills', 'missing-md'))
        .createSync(recursive: true);
    writeSkill(wsDir.path, 'bad-yaml', '---\nname: [broken\n---\n');
    writeSkill(wsDir.path, 'bad-name', '---\nname: bad name\n---\n');

    final harnessCommands = <Object?>[
      {'name': 'compact', 'description': 'Compact context'},
      {
        'name': r'$shared-skill',
        'description': 'Harness global shared',
        '_meta': {
          'jetbrains': {
            'air': {'kind': 'skill', 'skillPath': globalSharedPath},
          },
        },
      },
      {
        'name': r'$native-skill',
        'description': 'Harness native skill',
        '_meta': {
          'jetbrains': {
            'air': {'kind': 'skill', 'skillPath': nativeSkillPath},
          },
        },
      },
    ];

    final launcher = RedirectingDuplexLauncher(
      writeScenario(scenarioDir, {
        'commandsBeforeSessionNew': harnessCommands,
        'turns': [
          [
            {
              'respond': {'stopReason': 'end_turn'},
            },
          ],
          [
            {
              'respond': {'stopReason': 'end_turn'},
            },
          ],
          [
            {
              'respond': {'stopReason': 'end_turn'},
            },
          ],
          [
            {
              'update': {
                'sessionUpdate': 'available_commands_update',
                'availableCommands': harnessCommands,
              },
            },
            {
              'respond': {'stopReason': 'end_turn'},
            },
          ],
        ],
      }),
    );

    final skillDiscovery = LocalAgentsSkillDiscoveryService(
      platformPaths: paths,
    );
    final profile = ClaudeCodeAcpNode(
      processLauncher: launcher,
      resultContract: const FileResultContract(),
      agentPromptResolver: const ToolAgentResolver(),
    );
    final commandsService = DefaultChatCommandsService(
      profiles: [profile],
      skillDiscovery: skillDiscovery,
      pathContext: paths.context,
    );
    final sessions = ChatSessionManager(
      chats: chatRepo,
      folders: folderStore,
      profiles: [profile],
      commands: commandsService,
      skills: skillDiscovery,
      pathContext: paths.context,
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
    final wsRes = await http.post(
      '/api/v1/workspaces',
      body: jsonEncode(CreateWorkspaceRequest(rootPath: wsDir.path).toJson()),
    );
    final ws = Workspace.fromJson(wsRes.json);

    // Pre-chat commands merge workspace + global + harness without duplicates.
    final preRes = await http.get(
      '/api/v1/chats/commands?harnessId=claude_code&workspaceId=${ws.id}',
    );
    expect(preRes.statusCode, 200);
    final preCommands = ChatCommandsResponse.fromJson(preRes.json).commands;
    expect(preCommands.map((c) => c.name), [
      'compact',
      'shared-skill',
      r'$native-skill',
      'deploy',
      'global-only',
    ]);
    final sharedCmd = preCommands.firstWhere((c) => c.name == 'shared-skill');
    expect(sharedCmd.description, 'Workspace shared');
    expect(p.equals(sharedCmd.skillPath!, wsOverridePath), isTrue);

    final createRes = await http.post(
      '/api/v1/chats',
      body: jsonEncode(CreateChatRequest(workspaceId: ws.id).toJson()),
    );
    final chat = Chat.fromJson(createRes.json);
    sessions.viewed(chat.id, 'viewer-1');

    final events = <ChatEventPayload>[];
    final sub = sessions.events.listen(events.add);
    addTearDown(sub.cancel);

    Future<void> sendAndWait(String text) async {
      final finished = sessions.events.firstWhere(
        (e) => e is ChatEventTurnFinished && e.chatId == chat.id,
      );
      final res = await http.post(
        '/api/v1/chats/${chat.id}/messages',
        body: jsonEncode(SendChatMessageRequest(text: text).toJson()),
      );
      expect(res.statusCode, 202);
      await finished;
    }

    // 1. Unknown workspace skill with args -> tells agent to read SKILL.md.
    await sendAndWait('/deploy staging');
    // 2. Unknown global skill -> tells agent to read global SKILL.md.
    await sendAndWait('/global-only');
    // 3. Known native skill -> forwarded verbatim.
    await sendAndWait(r'/$native-skill');
    // 4. Workspace skill overriding harness global copy -> reads workspace.
    await sendAndWait('/shared-skill');

    final sentPrompts = readPrompts(chat.targetPath);
    expect(sentPrompts, hasLength(4));
    expect(sentPrompts[0], contains(deploySkillPath));
    expect(sentPrompts[0], contains('staging'));
    expect(sentPrompts[1], contains(globalOnlyPath));
    expect(sentPrompts[2], r'/$native-skill');
    expect(sentPrompts[3], contains(wsOverridePath));

    // Conversation stores and emits ONLY the short skill names (+ args).
    final detailRes = await http.get('/api/v1/chats/${chat.id}');
    final detail = ChatDetail.fromJson(detailRes.json);
    final userMessages = detail.blocks
        .whereType<ChatBlockUserMessage>()
        .map((b) => b.text)
        .toList();
    expect(userMessages, [
      '/deploy staging',
      '/global-only',
      r'/$native-skill',
      '/shared-skill',
    ]);

    // Live available_commands_update keeps merged .agents/skills entries.
    final cmdEvents = events
        .whereType<ChatEventAvailableCommandsUpdated>()
        .toList();
    expect(cmdEvents, isNotEmpty);
    expect(cmdEvents.last.commands.map((c) => c.name), [
      'compact',
      'shared-skill',
      r'$native-skill',
      'deploy',
      'global-only',
    ]);

    final chatCmdRes = await http.get('/api/v1/chats/${chat.id}/commands');
    expect(
      ChatCommandsResponse.fromJson(chatCmdRes.json).commands
          .map((c) => c.name),
      ['compact', 'shared-skill', r'$native-skill', 'deploy', 'global-only'],
    );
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
