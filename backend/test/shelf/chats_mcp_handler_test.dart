import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/api/chats/chats_handler.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/agents/local_agent_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/drift_chat_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/file_chat_folder_store.dart';
import 'package:agentic_hive_backend/src/data/harnesses/claude_code_mcp_manager.dart';
import 'package:agentic_hive_backend/src/data/workspace/drift_workspace_repository.dart';
import 'package:agentic_hive_backend/src/data/workspace/git_client.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/domain/agents/agent_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_session_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/acp_harness_profile.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/settings/execution_settings_service.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/active_run_lookup.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  late Directory tempDir;
  late Directory targetDir;
  late File claudeConfig;
  late AppDatabase db;
  late DriftChatRepository chatRepo;
  late ChatsHandler handler;
  late List<LogRecord> logRecords;
  final now = DateTime.utc(2026, 12, 27, 12);
  const envSecret = 'sk-shelf-secret-999';

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('chats_mcp_shelf_');
    targetDir = Directory(p.join(tempDir.path, 'workspace'))..createSync();
    claudeConfig = File(p.join(tempDir.path, '.claude.json'));
    await claudeConfig.writeAsString(
      jsonEncode(<String, Object?>{
        'mcpServers': <String, Object?>{
          'hive': <String, Object?>{'type': 'stdio', 'command': 'dart'},
          'ns:docs': <String, Object?>{
            'type': 'http',
            'url': 'https://docs.example.com/path?token=$envSecret',
            'env': <String, String>{'API_KEY': envSecret},
          },
        },
        'projects': <String, Object?>{
          targetDir.path: <String, Object?>{'disabledMcpServers': <String>[]},
        },
      }),
    );

    db = AppDatabase.open(File(p.join(tempDir.path, 'app.db')));
    chatRepo = DriftChatRepository(db);
    await chatRepo.create(
      Chat(
        id: 'c1',
        title: 'Test',
        targetKind: ChatTargetKind.scratch,
        targetPath: targetDir.path,
        harnessId: HarnessId.claudeCode,
        fullPermissions: false,
        createdAt: now,
        updatedAt: now,
        lastUsedAt: now,
      ),
    );

    final runner = _StubProcessRunner();
    final managers = HarnessMcpManagerRegistry([
      ClaudeCodeMcpManager(
        processRunner: runner,
        configPathOverride: claudeConfig.path,
      ),
    ]);
    final folders = FileChatFolderStore(
      chatsDir: p.join(tempDir.path, 'chats'),
    );
    final sessions = ChatSessionManager(
      chats: chatRepo,
      folders: folders,
      profiles: const <AcpHarnessProfile>[],
      mcpManagers: managers,
    );
    final service = ChatService(
      chats: chatRepo,
      folders: folders,
      workspaces: DriftWorkspaceRepository(db),
      worktrees: WorktreeService(
        git: GitClient(runner),
        activeRuns: _NoActiveRuns(),
        worktreesDir: p.join(tempDir.path, 'worktrees'),
      ),
      agents: AgentService(
        LocalAgentRepository(agentsDir: p.join(tempDir.path, 'agents')),
      ),
      harnesses: _StubHarnessService(now),
      executionSettings: _StubExecutionSettings(),
      sessions: sessions,
      agentPrompts: const _EmptyAgentResolver(),
      mcpManagers: managers,
      now: () => now,
    );
    handler = ChatsHandler(service: service);

    logRecords = <LogRecord>[];
    final sub = Logger('chats').onRecord.listen(logRecords.add);
    addTearDown(sub.cancel);
    addTearDown(sessions.dispose);
  });

  tearDown(() async {
    await db.close();
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  test('GET lists MCP servers without leaking secrets', () async {
    final response = await handler.call(
      Request('GET', Uri.parse('http://localhost/c1/mcp/servers')),
    );
    expect(response.statusCode, 200);
    final body = await response.readAsString();
    expect(body, isNot(contains(envSecret)));
    expect(body, isNot(contains('/path')));

    final parsed = HarnessMcpServersResponse.fromJson(
      jsonDecode(body) as Map<String, Object?>,
    );
    expect(parsed.servers.map((s) => s.name), <String>['hive', 'ns:docs']);
    expect(
      parsed.servers.firstWhere((s) => s.name == 'ns:docs').host,
      'https://docs.example.com',
    );
  });

  test('PUT toggles encoded server name and never logs secrets', () async {
    final response = await handler.call(
      Request(
        'PUT',
        Uri.parse('http://localhost/c1/mcp/servers/ns%3Adocs'),
        body: jsonEncode(
          const SetMcpServerEnabledRequest(enabled: false).toJson(),
        ),
      ),
    );
    expect(response.statusCode, 200);
    final body = await response.readAsString();
    expect(body, isNot(contains(envSecret)));

    final parsed = HarnessMcpServersResponse.fromJson(
      jsonDecode(body) as Map<String, Object?>,
    );
    final docs = parsed.servers.firstWhere((s) => s.name == 'ns:docs');
    expect(docs.enabled, isFalse);
    expect(docs.status, McpServerStatus.off);

    for (final record in logRecords) {
      expect('${record.message} ${record.object}', isNot(contains(envSecret)));
    }
  });

  test('PUT returns 409 when chat folder is missing', () async {
    await targetDir.delete(recursive: true);
    final response = await handler.call(
      Request(
        'PUT',
        Uri.parse('http://localhost/c1/mcp/servers/hive'),
        body: jsonEncode(<String, Object?>{'enabled': false}),
      ),
    );
    expect(response.statusCode, 409);
    final body = await response.readAsString();
    expect(body, contains(ApiErrorCode.chatFolderMissing));
  });

  test('PUT returns 400 on invalid server name', () async {
    final response = await handler.call(
      Request(
        'PUT',
        Uri.parse('http://localhost/c1/mcp/servers/--bad'),
        body: jsonEncode(<String, Object?>{'enabled': false}),
      ),
    );
    expect(response.statusCode, 400);
  });
}

final class _StubProcessRunner implements ProcessRunner {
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
        'ns:docs: https://docs.example.com/path?token=sk-shelf-secret-999 - ✓ Connected\n',
    stderr: '',
  );
}

final class _StubHarnessService implements HarnessService {
  new(this._now);
  final DateTime _now;

  HarnessInfo get _info => HarnessInfo(
    id: HarnessId.claudeCode,
    displayName: 'Claude Code',
    status: HarnessStatus.ready,
    executablePath: 'claude',
    adapterStatus: HarnessAdapterStatus.acpInUse,
    checkedAt: _now,
  );

  @override
  HarnessInfo? cachedInfo(HarnessId id) =>
      id == HarnessId.claudeCode ? _info : null;

  @override
  Future<Result<List<HarnessInfo>>> listHarnesses() async => Success([_info]);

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
