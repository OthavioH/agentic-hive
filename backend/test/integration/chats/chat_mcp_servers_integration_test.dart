@Timeout(Duration(seconds: 60))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/agents/local_agent_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/drift_chat_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/file_chat_folder_store.dart';
import 'package:agentic_hive_backend/src/data/harnesses/claude_code_mcp_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/codex_mcp_manager.dart';
import 'package:agentic_hive_backend/src/data/workspace/drift_workspace_repository.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/domain/agents/agent_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_session_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_backend/src/domain/nodes/claude_code_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/codex_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/settings/execution_settings_service.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';

void main() {
  late Directory tempDir;
  late Directory scenarioDir;
  late Directory targetDir;
  late File claudeConfig;
  late File codexConfig;
  late AppDatabase db;
  late DriftChatRepository chatRepo;
  late FileChatFolderStore folderStore;
  final now = DateTime.utc(2026, 12, 27, 12);
  var nextId = 0;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('chat_mcp_int_');
    scenarioDir = Directory(p.join(tempDir.path, 'scenario'))..createSync();
    targetDir = Directory(p.join(tempDir.path, 'workspace'))..createSync();
    claudeConfig = File(p.join(tempDir.path, '.claude.json'));
    codexConfig = File(p.join(tempDir.path, 'config.toml'));
    await claudeConfig.writeAsString(
      jsonEncode(<String, Object?>{
        'keepMe': 'unchanged',
        'mcpServers': <String, Object?>{
          'hive': <String, Object?>{'type': 'stdio', 'command': 'dart'},
          'docs': <String, Object?>{
            'type': 'http',
            'url': 'https://docs.example.com/mcp?token=topsecret',
          },
        },
        'projects': <String, Object?>{
          targetDir.path: <String, Object?>{'trust': true},
        },
      }),
    );
    await codexConfig.writeAsString('''
# Keep comment
[mcp_servers.hive]
command = "dart"
''');
    db = AppDatabase.open(File(p.join(tempDir.path, 'app.db')));
    chatRepo = DriftChatRepository(db);
    folderStore = FileChatFolderStore(chatsDir: p.join(tempDir.path, 'chats'));
    nextId = 0;
  });

  tearDown(() async {
    await db.close();
    await deleteFolder(tempDir);
  });

  Future<ChatTurn> waitTurnFinished(
    Stream<ChatEventPayload> events,
    String chatId,
  ) async {
    final event = await events.firstWhere(
      (e) => e is ChatEventTurnFinished && e.chatId == chatId,
    );
    return (event as ChatEventTurnFinished).turn;
  }

  test(
    'toggling MCP server ends idle session, resumes conversation on next turn, '
    'and skips hive injection when hive is turned off',
    () async {
      final launcher = RedirectingDuplexLauncher(
        writeScenario(scenarioDir, {
          'agentCapabilities': {
            'sessionCapabilities': {'resume': <String, Object?>{}},
          },
          'sessionId': 'ext-sess-1',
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
          ],
        }),
      );
      final runner = _FakeCliRunner();
      final managers = HarnessMcpManagerRegistry([
        ClaudeCodeMcpManager(
          processRunner: runner,
          configPathOverride: claudeConfig.path,
        ),
        CodexMcpManager(
          processRunner: runner,
          configPathOverride: codexConfig.path,
        ),
      ]);
      final sessions = ChatSessionManager(
        chats: chatRepo,
        folders: folderStore,
        profiles: [
          ClaudeCodeAcpNode(
            processLauncher: launcher,
            resultContract: const FileResultContract(),
            agentPromptResolver: const _NoAgentResolver(),
          ),
          CodexAcpNode(
            processLauncher: launcher,
            resultContract: const FileResultContract(),
            agentPromptResolver: const _NoAgentResolver(),
          ),
        ],
        hiveMcpServer: (chatId) => const AcpStdioMcpServer(
          name: 'hive',
          command: 'dart',
          args: <String>['run', 'hive_mcp.dart'],
        ),
        mcpManagers: managers,
        harnessExecutablePath: (_) => 'claude',
        generateId: () => 'id-${++nextId}',
        now: () => now,
      );
      addTearDown(sessions.dispose);

      final service = ChatService(
        chats: chatRepo,
        folders: folderStore,
        workspaces: DriftWorkspaceRepository(db),
        worktrees: WorktreeService(
          git: GitClient(runner),
          activeRuns: _NoActiveRuns(),
          worktreesDir: p.join(tempDir.path, 'worktrees'),
        ),
        agents: AgentService(
          LocalAgentRepository(agentsDir: p.join(tempDir.path, 'agents')),
        ),
        harnesses: _FakeHarnessService(now),
        executionSettings: _StubExecutionSettings(),
        sessions: sessions,
        agentPrompts: const _NoAgentResolver(),
        mcpManagers: managers,
        generateId: () => 'id-${++nextId}',
        now: () => now,
      );

      final chat = Chat(
        id: 'c-1',
        title: 'MCP Test',
        targetKind: ChatTargetKind.scratch,
        targetPath: targetDir.path,
        harnessId: HarnessId.claudeCode,
        fullPermissions: false,
        createdAt: now,
        updatedAt: now,
        lastUsedAt: now,
      );
      await chatRepo.create(chat);
      sessions.viewed(chat.id, 'viewer-1');

      // Turn 1 starts a session with `hive` injected.
      final t1Done = waitTurnFinished(sessions.events, chat.id);
      expect(
        (await service.sendMessage(
          chat.id,
          const SendChatMessageRequest(text: 'Hello 1'),
        )).isSuccess,
        isTrue,
      );
      await t1Done;
      expect(sessions.isLive(chat.id), isTrue);
      expect(launcher.invocations, hasLength(1));
      final firstSessionNew = jsonDecode(
        File(p.join(targetDir.path, 'session_new.json')).readAsStringSync(),
      ) as Map<String, Object?>;
      expect(firstSessionNew['mcpServers'], hasLength(1));

      // Toggling `docs` off writes config preserving unknown keys and ends the
      // idle session without clearing externalSessionId or history.
      final toggleDocs = await service.setMcpServerEnabled(
        chat.id,
        'docs',
        const SetMcpServerEnabledRequest(enabled: false),
      );
      expect(toggleDocs.isSuccess, isTrue);
      expect(sessions.isLive(chat.id), isFalse);
      final savedCfg =
          jsonDecode(await claudeConfig.readAsString()) as Map<String, Object?>;
      expect(savedCfg['keepMe'], 'unchanged');
      expect(
        (await chatRepo.getExternalSessionId(chat.id)).valueOrNull,
        'ext-sess-1',
      );

      // Turn 2 spawns a fresh process and resumes `ext-sess-1`.
      final t2Done = waitTurnFinished(sessions.events, chat.id);
      expect(
        (await service.sendMessage(
          chat.id,
          const SendChatMessageRequest(text: 'Hello 2'),
        )).isSuccess,
        isTrue,
      );
      await t2Done;
      expect(launcher.invocations, hasLength(2));
      final resumes = File(p.join(targetDir.path, 'session_resume.jsonl'))
          .readAsLinesSync()
          .where((l) => l.trim().isNotEmpty)
          .map((l) => jsonDecode(l) as Map<String, Object?>)
          .toList();
      expect(resumes, hasLength(1));
      expect(resumes.first['sessionId'], 'ext-sess-1');
      expect(resumes.first['mcpServers'], hasLength(1));

      // Toggling `hive` off suppresses `hive` injection on Turn 3.
      expect(
        (await service.setMcpServerEnabled(
          chat.id,
          'hive',
          const SetMcpServerEnabledRequest(enabled: false),
        )).isSuccess,
        isTrue,
      );
      expect(sessions.isLive(chat.id), isFalse);

      final t3Done = waitTurnFinished(sessions.events, chat.id);
      expect(
        (await service.sendMessage(
          chat.id,
          const SendChatMessageRequest(text: 'Hello 3'),
        )).isSuccess,
        isTrue,
      );
      await t3Done;
      expect(launcher.invocations, hasLength(3));
      final resumesAfterHiveOff =
          File(p.join(targetDir.path, 'session_resume.jsonl'))
              .readAsLinesSync()
              .where((l) => l.trim().isNotEmpty)
              .map((l) => jsonDecode(l) as Map<String, Object?>)
              .toList();
      expect(resumesAfterHiveOff, hasLength(2));
      expect(resumesAfterHiveOff.last['mcpServers'], isEmpty);

      final detail = (await service.get(chat.id)).valueOrNull!;
      expect(detail.turns, hasLength(3));
    },
  );

  test(
    'refuses toggle while a turn is running and leaves config untouched',
    () async {
      final launcher = RedirectingDuplexLauncher(
        writeScenario(scenarioDir, {
          'turns': [
            [
              {'hang': true},
            ],
          ],
        }),
      );
      final managers = HarnessMcpManagerRegistry([
        ClaudeCodeMcpManager(
          processRunner: _FakeCliRunner(),
          configPathOverride: claudeConfig.path,
        ),
      ]);
      final sessions = ChatSessionManager(
        chats: chatRepo,
        folders: folderStore,
        profiles: [
          ClaudeCodeAcpNode(
            processLauncher: launcher,
            resultContract: const FileResultContract(),
            agentPromptResolver: const _NoAgentResolver(),
          ),
        ],
        mcpManagers: managers,
        generateId: () => 'id-${++nextId}',
        now: () => now,
      );
      addTearDown(sessions.dispose);

      final service = ChatService(
        chats: chatRepo,
        folders: folderStore,
        workspaces: DriftWorkspaceRepository(db),
        worktrees: WorktreeService(
          git: GitClient(_FakeCliRunner()),
          activeRuns: _NoActiveRuns(),
          worktreesDir: p.join(tempDir.path, 'worktrees'),
        ),
        agents: AgentService(
          LocalAgentRepository(agentsDir: p.join(tempDir.path, 'agents')),
        ),
        harnesses: _FakeHarnessService(now),
        executionSettings: _StubExecutionSettings(),
        sessions: sessions,
        agentPrompts: const _NoAgentResolver(),
        mcpManagers: managers,
        generateId: () => 'id-${++nextId}',
        now: () => now,
      );

      final chat = Chat(
        id: 'c-busy',
        title: 'Busy',
        targetKind: ChatTargetKind.scratch,
        targetPath: targetDir.path,
        harnessId: HarnessId.claudeCode,
        fullPermissions: false,
        createdAt: now,
        updatedAt: now,
        lastUsedAt: now,
      );
      await chatRepo.create(chat);
      final originalConfig = await claudeConfig.readAsString();

      expect(
        (await service.sendMessage(
          chat.id,
          const SendChatMessageRequest(text: 'Hold'),
        )).isSuccess,
        isTrue,
      );
      final res = await service.setMcpServerEnabled(
        chat.id,
        'docs',
        const SetMcpServerEnabledRequest(enabled: false),
      );
      expect(res, isA<FailureResult<HarnessMcpServersResponse>>());
      expect(
        (res as FailureResult<HarnessMcpServersResponse>).failure,
        isA<ConflictFailure>(),
      );
      expect(await claudeConfig.readAsString(), originalConfig);
      await sessions.end(chat.id);
    },
  );
}

final class _FakeCliRunner implements ProcessRunner {
  @override
  Future<ProcessRunResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
    String? workingDirectory,
    Map<String, String>? environment,
  }) async => const ProcessRunResult(
    exitCode: 0,
    stdout:
        'hive: dart run hive.dart - ✓ Connected\n'
        'docs: https://docs.example.com/mcp?token=topsecret - ✓ Connected\n',
    stderr: '',
  );
}

final class _FakeHarnessService implements HarnessService {
  new(this._now);
  final DateTime _now;

  HarnessInfo get _claude => HarnessInfo(
    id: HarnessId.claudeCode,
    displayName: 'Claude Code',
    status: HarnessStatus.ready,
    executablePath: 'claude',
    adapterStatus: HarnessAdapterStatus.acpInUse,
    checkedAt: _now,
  );

  @override
  HarnessInfo? cachedInfo(HarnessId id) =>
      id == HarnessId.claudeCode ? _claude : null;

  @override
  Future<Result<List<HarnessInfo>>> listHarnesses() async => Success([_claude]);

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

final class _NoAgentResolver implements AgentPromptResolver {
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
