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
import 'package:agentic_hive_frontend/presentation/chats/pages/chat_page.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_context_format.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_chat_repository.dart';
import '../../support/fake_model_catalog_repository.dart';
import '../../support/reduced_motion.dart';

void main() {
  final now = DateTime.utc(2026, 12, 27, 12);

  group('chat_context_format', () {
    test('formats compact tokens cleanly', () {
      expect(formatCompactTokens(0), '0');
      expect(formatCompactTokens(842), '842');
      expect(formatCompactTokens(19781), '19.8k');
      expect(formatCompactTokens(12000), '12k');
      expect(formatCompactTokens(258400), '258k');
      expect(formatCompactTokens(1000000), '1M');
      expect(formatCompactTokens(1500000), '1.5M');
    });

    test('formats percentage without turning tiny non-zero into 0%', () {
      expect(formatContextPercentage(0, lessThanPointOne: '<0.1%'), '0%');
      expect(
        formatContextPercentage(0.0001, lessThanPointOne: '<0.1%'),
        '<0.1%',
      );
      expect(
        formatContextPercentage(0.041928, lessThanPointOne: '<0.1%'),
        '4.2%',
      );
      expect(formatContextPercentage(0.02, lessThanPointOne: '<0.1%'), '2%');
      expect(formatContextPercentage(0.753, lessThanPointOne: '<0.1%'), '75%');
    });

    test('selects tone thresholds accurately', () {
      expect(contextUsageTone(0.5), isNull);
      expect(contextUsageTone(0.75), HiveFeedbackTone.warning);
      expect(contextUsageTone(0.89), HiveFeedbackTone.warning);
      expect(contextUsageTone(0.9), HiveFeedbackTone.danger);
    });
  });

  ChatDetail buildDetail({
    String title = 'Investigate scheduler timeout',
    ChatContextUsage? contextUsage,
    int userMessages = 2,
    int agentMessages = 3,
    int turns = 2,
  }) => ChatDetail(
    chat: Chat(
      id: 'c1',
      title: title,
      workspaceId: 'ws-1',
      targetKind: ChatTargetKind.primaryCheckout,
      targetPath: '/src/agentic-hive',
      harnessId: HarnessId.claudeCode,
      fullPermissions: false,
      contextUsage: contextUsage,
      createdAt: now,
      updatedAt: now,
      lastUsedAt: now,
    ),
    turns: <ChatTurn>[
      for (var i = 1; i <= turns; i++)
        ChatTurn(
          id: 't$i',
          chatId: 'c1',
          sequence: i,
          status: ChatTurnStatus.completed,
          startedAt: now,
          finishedAt: now,
        ),
    ],
    blocks: <ChatBlock>[
      for (var i = 1; i <= userMessages; i++)
        ChatBlock.userMessage(
          id: 'u$i',
          sequence: i,
          turnId: 't1',
          createdAt: now,
          text: 'User $i',
        ),
      for (var i = 1; i <= agentMessages; i++)
        ChatBlock.agentMessage(
          id: 'a$i',
          sequence: userMessages + i,
          turnId: 't1',
          createdAt: now,
          markdown: 'Agent $i',
        ),
    ],
    attachments: const <ChatAttachment>[],
  );

  Future<void> mount(
    WidgetTester tester,
    FakeChatRepository repo, {
    Size size = const Size(1280, 800),
    double textScale = 1.0,
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    reduceMotion(tester);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          backendClientProvider.overrideWithValue(_FakeBackendClient()),
          chatRepositoryProvider.overrideWithValue(repo),
          workspaceRepositoryProvider.overrideWithValue(
            _FakeWorkspaceRepo(<Workspace>[
              Workspace(
                id: 'ws-1',
                name: 'agentic-hive',
                rootPath: '/src/agentic-hive',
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
          theme: theme ?? HiveTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const Scaffold(body: ChatPage(chatId: 'c1')),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('hides indicator when harness reports no usage', (tester) async {
    final repo = FakeChatRepository(
      initialDetails: <String, ChatDetail>{'c1': buildDetail()},
    );
    addTearDown(repo.dispose);
    await mount(tester, repo);

    expect(find.byKey(const Key('chat_header_context')), findsNothing);
    expect(find.byKey(const Key('chat_header_tools')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows full usage in chip and popover panel, and keeps it on '
      'reopen', (tester) async {
    final fullUsage = ChatContextUsage(
      usedTokens: 41928,
      limitTokens: 1000000,
      inputTokens: 4,
      outputTokens: 192,
      cachedReadTokens: 56957,
      cachedWriteTokens: 24519,
      thoughtTokens: 116,
      totalTokens: 81672,
      model: 'claude-haiku-5-5',
      updatedAt: now,
    );
    final repo = FakeChatRepository(
      initialDetails: <String, ChatDetail>{
        'c1': buildDetail(contextUsage: fullUsage),
      },
    );
    addTearDown(repo.dispose);
    await mount(tester, repo);

    expect(find.byKey(const Key('chat_header_context')), findsOneWidget);
    expect(find.text('41.9k · 4.2%'), findsOneWidget);

    await tester.tap(find.byKey(const Key('chat_header_context')));
    await tester.pumpAndSettle();

    expect(find.text('CONTEXT'), findsOneWidget);
    expect(find.byType(HiveMeter), findsOneWidget);
    expect(find.text('41.9k / 1M'), findsOneWidget);
    expect(find.text('41,928'), findsOneWidget);
    expect(find.text('1,000,000'), findsOneWidget);
    expect(find.text('4.2%'), findsNWidgets(2));
    expect(find.text('claude-haiku-5-5'), findsOneWidget);
    expect(find.text('LAST TURN TOKENS'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('192'), findsOneWidget);
    expect(find.text('56,957'), findsOneWidget);
    expect(find.text('24,519'), findsOneWidget);
    expect(find.text('116'), findsOneWidget);
    expect(find.text('81,672'), findsOneWidget);
    expect(find.text('MESSAGES'), findsOneWidget);
    expect(find.text('2'), findsNWidgets(2));
    expect(find.text('3'), findsOneWidget);

    // Reopen chat in a fresh ProviderScope; last persisted value shows again.
    await mount(tester, repo);
    expect(find.text('41.9k · 4.2%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('omits every field not reported by the harness', (tester) async {
    const partial = ChatContextUsage(
      usedTokens: 16728,
      inputTokens: 17824,
      outputTokens: 37,
    );
    final repo = FakeChatRepository(
      initialDetails: <String, ChatDetail>{
        'c1': buildDetail(contextUsage: partial),
      },
    );
    addTearDown(repo.dispose);
    await mount(tester, repo);

    expect(find.text('16.7k'), findsOneWidget);
    await tester.tap(find.byKey(const Key('chat_header_context')));
    await tester.pumpAndSettle();

    expect(find.byType(HiveMeter), findsNothing);
    expect(find.text('Used'), findsOneWidget);
    expect(find.text('16,728'), findsOneWidget);
    expect(find.text('Limit'), findsNothing);
    expect(find.text('Usage'), findsNothing);
    expect(find.text('Model'), findsNothing);
    expect(find.text('Input'), findsOneWidget);
    expect(find.text('17,824'), findsOneWidget);
    expect(find.text('Output'), findsOneWidget);
    expect(find.text('37'), findsOneWidget);
    expect(find.text('Cache read'), findsNothing);
    expect(find.text('Cache write'), findsNothing);
    expect(find.text('Reasoning'), findsNothing);
    expect(find.text('Total'), findsNothing);
    expect(find.text('MESSAGES'), findsOneWidget);
  });

  testWidgets('handles turn-only usage without window counts', (tester) async {
    const turnOnly = ChatContextUsage(inputTokens: 120, outputTokens: 45);
    final repo = FakeChatRepository(
      initialDetails: <String, ChatDetail>{
        'c1': buildDetail(contextUsage: turnOnly),
      },
    );
    addTearDown(repo.dispose);
    await mount(tester, repo);

    expect(find.text('Context'), findsOneWidget);
    await tester.tap(find.byKey(const Key('chat_header_context')));
    await tester.pumpAndSettle();

    expect(find.byType(HiveMeter), findsNothing);
    expect(find.text('Used'), findsNothing);
    expect(find.text('Limit'), findsNothing);
    expect(find.text('Usage'), findsNothing);
    expect(find.text('120'), findsOneWidget);
    expect(find.text('45'), findsOneWidget);
  });

  testWidgets('updates live from WebSocket events and hides when cleared', (
    tester,
  ) async {
    final repo = FakeChatRepository(
      initialDetails: <String, ChatDetail>{'c1': buildDetail()},
    );
    addTearDown(repo.dispose);
    await mount(tester, repo);
    expect(find.byKey(const Key('chat_header_context')), findsNothing);

    repo.eventsController.add(
      const ChatEventPayload.contextUsageUpdated(
        chatId: 'c1',
        contextUsage: ChatContextUsage(usedTokens: 78000, limitTokens: 100000),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('78k · 78%'), findsOneWidget);

    repo.eventsController.add(
      const ChatEventPayload.contextUsageUpdated(chatId: 'c1'),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chat_header_context')), findsNothing);
  });

  testWidgets('opens with keyboard Enter, exposes semantics, and closes with '
      'Escape', (tester) async {
    final semantics = tester.ensureSemantics();

    final repo = FakeChatRepository(
      initialDetails: <String, ChatDetail>{
        'c1': buildDetail(
          contextUsage: const ChatContextUsage(
            usedTokens: 50000,
            limitTokens: 100000,
          ),
        ),
      },
    );
    addTearDown(repo.dispose);
    await mount(tester, repo);

    final trigger = find.byKey(const Key('chat_header_context'));
    final node = tester.getSemantics(trigger);
    expect(node.label, contains('50,000'));
    expect(node.label, contains('100,000'));
    expect(node.label, contains('50%'));

    // Focus trigger directly and open with Enter.
    tester.widget<HiveToolChip>(trigger).focusNode?.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('CONTEXT'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('CONTEXT'), findsNothing);
    semantics.dispose();
  });

  for (final config
      in <({String label, Size size, double scale, ThemeData theme})>[
        (
          label: '1024x720 1.5x dark',
          size: const Size(1024, 720),
          scale: 1.5,
          theme: HiveTheme.dark(),
        ),
        (
          label: '1024x720 1.5x light',
          size: const Size(1024, 720),
          scale: 1.5,
          theme: HiveTheme.light(),
        ),
        (
          label: '420x720 compact dark',
          size: const Size(420, 720),
          scale: 1.0,
          theme: HiveTheme.dark(),
        ),
      ]) {
    testWidgets('renders header with Tools + Context without overflow at '
        '${config.label}', (tester) async {
      final repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{
          'c1': buildDetail(
            title:
                'Very long chat title that must wrap cleanly without '
                'overflowing alongside Context and Tools controls',
            contextUsage: const ChatContextUsage(
              usedTokens: 920000,
              limitTokens: 1000000,
              inputTokens: 45000,
              outputTokens: 3200,
              model: 'claude-opus-5-5',
            ),
          ),
        },
      );
      addTearDown(repo.dispose);
      await mount(
        tester,
        repo,
        size: config.size,
        textScale: config.scale,
        theme: config.theme,
      );

      expect(find.byKey(const Key('chat_header_context')), findsOneWidget);
      expect(find.byKey(const Key('chat_header_tools')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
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

  @override
  Future<Result<List<HarnessInfo>>> getHarnesses() async =>
      Success<List<HarnessInfo>>(_harnesses);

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
