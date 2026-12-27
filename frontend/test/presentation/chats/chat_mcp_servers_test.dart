import 'dart:async';

import 'package:agentic_hive_frontend/core/backend/backend_client.dart';
import 'package:agentic_hive_frontend/core/backend/backend_client_provider.dart';
import 'package:agentic_hive_frontend/core/backend/backend_web_socket_session.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/agents/agent_providers.dart';
import 'package:agentic_hive_frontend/data/chats/chat_providers.dart';
import 'package:agentic_hive_frontend/data/harnesses/harness_repository_impl.dart';
import 'package:agentic_hive_frontend/data/harnesses/model_catalog_repository_impl.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_providers.dart';
import 'package:agentic_hive_frontend/domain/agents/agent_repository.dart';
import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_selection_store.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_mcp_servers_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/pages/chat_page.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/mcp/mcp_servers_list.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_chat_repository.dart';
import '../../support/fake_model_catalog_repository.dart';
import '../../support/reduced_motion.dart';

void main() {
  final now = DateTime.utc(2026, 12, 27, 12);

  HarnessMcpServersResponse sampleResponse({
    McpServerReach reach = McpServerReach.thisFolder,
    bool supported = true,
  }) => HarnessMcpServersResponse(
    harnessId: reach == McpServerReach.thisFolder
        ? HarnessId.claudeCode
        : HarnessId.codex,
    defaultReach: reach,
    supported: supported,
    servers: <McpServerInfo>[
      McpServerInfo(
        name: 'hive',
        status: McpServerStatus.connected,
        enabled: true,
        reach: reach,
        transport: McpServerTransport.stdio,
        reason: 'Connected via stdio.',
        isHive: true,
      ),
      McpServerInfo(
        name: 'docs',
        status: McpServerStatus.failed,
        enabled: true,
        reach: reach,
        transport: McpServerTransport.http,
        host: 'https://docs.example.com',
        reason: 'Connection closed',
      ),
      McpServerInfo(
        name: 'oauth-api',
        status: McpServerStatus.waitingForSignIn,
        enabled: true,
        reach: reach,
        transport: McpServerTransport.sse,
        host: 'https://auth.example.com',
        reason: 'Sign in required.',
      ),
      McpServerInfo(
        name: 'paused-srv',
        status: McpServerStatus.off,
        enabled: false,
        reach: reach,
        transport: McpServerTransport.stdio,
        reason: 'Disabled for this folder.',
      ),
      McpServerInfo(
        name: 'read-only-srv',
        status: McpServerStatus.unknown,
        enabled: true,
        reach: reach,
        canToggle: false,
        reason: 'Not checked.',
      ),
    ],
  );

  ChatDetail sampleChatDetail({
    bool turnRunning = false,
    bool folderMissing = false,
  }) => ChatDetail(
    chat: Chat(
      id: 'c1',
      title: 'MCP demo',
      workspaceId: 'ws-1',
      targetKind: ChatTargetKind.primaryCheckout,
      targetPath: '/tmp/ws1',
      harnessId: HarnessId.claudeCode,
      fullPermissions: false,
      folderMissing: folderMissing,
      createdAt: now,
      updatedAt: now,
      lastUsedAt: now,
    ),
    turns: <ChatTurn>[
      if (turnRunning)
        ChatTurn(
          id: 't1',
          chatId: 'c1',
          sequence: 1,
          status: ChatTurnStatus.running,
          startedAt: now,
        ),
    ],
    blocks: const <ChatBlock>[],
    attachments: const <ChatAttachment>[],
  );

  group('ChatMcpServersController', () {
    test('loads, refreshes, toggles, and surfaces toggle errors', () async {
      final repo = FakeChatRepository()
        ..mcpServersByChat['c1'] = sampleResponse();
      addTearDown(repo.dispose);

      final container = ProviderContainer.test(
        overrides: [chatRepositoryProvider.overrideWithValue(repo)],
      );

      final initial = await container.read(
        chatMcpServersControllerProvider('c1').future,
      );
      expect(initial.response.servers, hasLength(5));

      final notifier = container.read(
        chatMcpServersControllerProvider('c1').notifier,
      );
      await notifier.setEnabled('docs', enabled: false);
      expect(repo.setMcpServerCalls.single.serverName, 'docs');
      expect(repo.setMcpServerCalls.single.enabled, isFalse);

      final afterToggle = container
          .read(chatMcpServersControllerProvider('c1'))
          .asData!
          .value;
      expect(
        afterToggle.response.servers.firstWhere((s) => s.name == 'docs').status,
        McpServerStatus.off,
      );

      repo.setMcpServerResult = const FailureResult(
        ConflictFailure('Cannot change MCP servers while a turn is running.'),
      );
      await notifier.setEnabled('hive', enabled: false);
      final afterError = container
          .read(chatMcpServersControllerProvider('c1'))
          .asData!
          .value;
      expect(afterError.actionError?.message, contains('turn is running'));
    });
  });

  group('McpServersList', () {
    Widget wrap(Widget child) => MaterialApp(
      theme: HiveTheme.dark(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => SizedBox(
            width: context.hiveSpacing.space8 * 9,
            height: context.hiveSpacing.space8 * 9,
            child: child,
          ),
        ),
      ),
    );

    testWidgets('shows all 5 statuses with tooltip reasons and hive warning', (
      tester,
    ) async {
      reduceMotion(tester);
      String? toggledName;
      bool? toggledValue;
      await tester.pumpWidget(
        wrap(
          McpServersList(
            response: sampleResponse(),
            query: '',
            onQueryChanged: (_) {},
            onToggleServer: (name, {required enabled}) {
              toggledName = name;
              toggledValue = enabled;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Changes apply to this folder only.'), findsOneWidget);
      expect(
        find.text(
          'Changes take effect on the next message without losing this chat.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('chat_mcp_hive_badge')), findsOneWidget);
      expect(
        find.text('Turning this off disables questions from the agent.'),
        findsOneWidget,
      );
      expect(find.text('Connected'), findsOneWidget);
      expect(find.text('Failed'), findsOneWidget);
      expect(find.text('Waiting for sign-in'), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
      expect(find.text('Unknown'), findsOneWidget);
      expect(find.text('https://docs.example.com'), findsOneWidget);

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(
        tester.getCenter(find.byKey(const Key('chat_mcp_status_docs'))),
      );
      await tester.pump(HiveMotionTokens.standard.long);
      await tester.pumpAndSettle();
      expect(find.text('Connection closed'), findsOneWidget);

      final docsSwitch = find.byKey(const Key('chat_mcp_switch_docs'));
      await tester.tap(docsSwitch);
      await tester.pumpAndSettle();
      expect(toggledName, 'docs');
      expect(toggledValue, isFalse);

      final readOnlySwitch = tester.widget<HiveSwitch>(
        find.byKey(const Key('chat_mcp_switch_read-only-srv')),
      );
      expect(readOnlySwitch.onChanged, isNull);
    });

    testWidgets('shows global reach for allFolders and filters by search', (
      tester,
    ) async {
      reduceMotion(tester);
      await tester.pumpWidget(
        wrap(
          McpServersList(
            response: sampleResponse(reach: McpServerReach.allFolders),
            query: 'oauth',
            onQueryChanged: (_) {},
            onToggleServer: (_, {required enabled}) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Changes apply to all folders.'), findsOneWidget);
      expect(find.byKey(const Key('chat_mcp_row_oauth-api')), findsOneWidget);
      expect(find.byKey(const Key('chat_mcp_row_docs')), findsNothing);
    });
  });

  group('ChatPage Tools button', () {
    testWidgets('opens searchable MCP dialog, toggles, and closes on Escape', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      reduceMotion(tester);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final detail = sampleChatDetail();
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      )..mcpServersByChat['c1'] = sampleResponse();
      addTearDown(repo.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            backendClientProvider.overrideWithValue(_FakeBackendClient()),
            chatRepositoryProvider.overrideWithValue(repo),
            workspaceRepositoryProvider.overrideWithValue(
              _FakeWorkspaceRepo(<Workspace>[
                Workspace(
                  id: 'ws-1',
                  name: 'Workspace One',
                  rootPath: '/tmp/ws1',
                  isGit: true,
                  createdAt: now,
                  updatedAt: now,
                ),
              ]),
            ),
            workspaceSelectionStoreProvider.overrideWithValue(
              _FakeSelectionStore('ws-1'),
            ),
            harnessRepositoryProvider.overrideWithValue(
              _FakeHarnessRepo(<HarnessInfo>[
                HarnessInfo(
                  id: HarnessId.claudeCode,
                  displayName: 'Claude Code',
                  status: HarnessStatus.ready,
                  checkedAt: now,
                  adapterStatus: HarnessAdapterStatus.acpInUse,
                ),
              ]),
            ),
            agentRepositoryProvider.overrideWithValue(_FakeAgentRepo()),
            modelCatalogRepositoryProvider.overrideWithValue(
              FakeModelCatalogRepository(),
            ),
          ],
          child: MaterialApp(
            theme: HiveTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: ChatPage(chatId: 'c1')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('chat_header_tools')));
      await tester.pumpAndSettle();
      expect(find.text('Tools · Claude Code'), findsOneWidget);
      expect(find.byKey(const Key('chat_mcp_row_hive')), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('chat_mcp_search_field')),
        'docs',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chat_mcp_row_docs')), findsOneWidget);
      expect(find.byKey(const Key('chat_mcp_row_hive')), findsNothing);

      await tester.tap(find.byKey(const Key('chat_mcp_switch_docs')));
      await tester.pumpAndSettle();
      expect(repo.setMcpServerCalls.single.serverName, 'docs');
      expect(repo.setMcpServerCalls.single.enabled, isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Tools · Claude Code'), findsNothing);
    });
  });
}

final class _FakeBackendClient implements BackendClient {
  @override
  Future<Result<StatusResponse>> checkStatus() async => const Success(
    StatusResponse(
      status: BackendStatus.ok,
      version: '0.1.0',
      uptimeSeconds: 10,
      dataDir: '/tmp/hive',
      database: DatabaseStatus(ok: true, schemaVersion: 1),
    ),
  );

  @override
  Future<Result<BackendWebSocketSession>> connectWebSocket() async =>
      Success<BackendWebSocketSession>(_FakeWebSocketSession());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeWebSocketSession implements BackendWebSocketSession {
  final StreamController<WsEnvelope> _messages =
      StreamController<WsEnvelope>.broadcast();
  final Completer<void> _done = Completer<void>();

  @override
  ServerHelloPayload get serverHello => const ServerHelloPayload(
    serverVersion: '0.1.0',
    protocolVersion: wsProtocolVersion,
  );

  @override
  Stream<WsEnvelope> get messages => _messages.stream;

  @override
  Future<void> get done => _done.future;

  @override
  bool get isClosed => false;

  @override
  Future<Result<void>> send(WsEnvelope envelope) async =>
      const Success<void>(null);

  @override
  Future<void> close([int? code, String? reason]) async {}
}

final class _FakeWorkspaceRepo implements WorkspaceRepository {
  new(this._workspaces);
  final List<Workspace> _workspaces;

  @override
  Future<Result<List<Workspace>>> listWorkspaces() async =>
      Success<List<Workspace>>(_workspaces);

  @override
  Future<Result<List<Worktree>>> listWorktrees(String workspaceId) async =>
      const Success<List<Worktree>>(<Worktree>[]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeSelectionStore implements WorkspaceSelectionStore {
  new(this._id);
  final String? _id;

  @override
  Future<String?> load() async => _id;

  @override
  Future<void> save(String? workspaceId) async {}
}

final class _FakeHarnessRepo implements HarnessRepository {
  new(this._harnesses);
  final List<HarnessInfo> _harnesses;
  final StreamController<McpSignInState> signInUpdates =
      StreamController<McpSignInState>.broadcast();
  final List<({HarnessId id, String name, String? chatId})> startSignInCalls =
      <({HarnessId id, String name, String? chatId})>[];
  final List<({HarnessId id, String name})> cancelSignInCalls =
      <({HarnessId id, String name})>[];
  Result<McpSignInState>? nextStartSignInResult;
  Result<McpSignInState>? nextCancelSignInResult;

  @override
  Future<Result<List<HarnessInfo>>> getHarnesses() async =>
      Success<List<HarnessInfo>>(_harnesses);

  @override
  Future<Result<List<McpSignInState>>> listMcpSignInStates(
    HarnessId id,
  ) async => const Success(<McpSignInState>[]);

  @override
  Future<Result<McpSignInState>> startMcpSignIn(
    HarnessId id,
    String serverName, {
    String? chatId,
  }) async {
    startSignInCalls.add((id: id, name: serverName, chatId: chatId));
    return nextStartSignInResult ??
        const FailureResult(UnexpectedFailure('not scripted'));
  }

  @override
  Future<Result<McpSignInState>> cancelMcpSignIn(
    HarnessId id,
    String serverName,
  ) async {
    cancelSignInCalls.add((id: id, name: serverName));
    return nextCancelSignInResult ??
        const FailureResult(UnexpectedFailure('not scripted'));
  }

  @override
  Stream<McpSignInState> watchMcpSignInUpdates() => signInUpdates.stream;

  Future<void> dispose() => signInUpdates.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeAgentRepo implements AgentRepository {
  @override
  Future<Result<List<AgentSummary>>> listAgents({
    DefinitionScope? scope,
  }) async => const Success<List<AgentSummary>>(<AgentSummary>[]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
