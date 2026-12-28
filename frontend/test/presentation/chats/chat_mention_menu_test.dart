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
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_chat_repository.dart';
import '../../support/fake_model_catalog_repository.dart';
import '../../support/reduced_motion.dart';

void main() {
  final now = DateTime.utc(2026, 12, 27, 12);

  ChatDetail makeDetail({
    String id = 'c1',
    String? workspaceId = 'ws-1',
    ChatTargetKind targetKind = ChatTargetKind.primaryCheckout,
  }) => ChatDetail(
    chat: Chat(
      id: id,
      title: 'Mention test',
      workspaceId: workspaceId,
      targetKind: targetKind,
      targetPath: '/tmp/ws1',
      harnessId: HarnessId.claudeCode,
      fullPermissions: false,
      createdAt: now,
      updatedAt: now,
      lastUsedAt: now,
    ),
    turns: const <ChatTurn>[],
    blocks: const <ChatBlock>[],
    attachments: const <ChatAttachment>[],
  );

  Future<void> mount(
    WidgetTester tester, {
    required FakeChatRepository chatRepo,
    required String chatId,
  }) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    reduceMotion(tester);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendClientProvider.overrideWithValue(_FakeBackendClient()),
          chatRepositoryProvider.overrideWithValue(chatRepo),
          workspaceRepositoryProvider.overrideWithValue(
            _FakeWorkspaceRepo(<Workspace>[
              Workspace(
                id: 'ws-1',
                name: 'agentic-hive',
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
                adapterStatus: HarnessAdapterStatus.acpInUse,
                checkedAt: now,
              ),
            ]),
          ),
          modelCatalogRepositoryProvider.overrideWithValue(
            FakeModelCatalogRepository(),
          ),
          agentRepositoryProvider.overrideWithValue(
            const _FakeAgentRepo(<AgentSummary>[]),
          ),
        ],
        child: MaterialApp(
          theme: HiveTheme.dark(),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: ChatPage(chatId: chatId)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('typing @ opens mention menu, keyboard selects removable chip, '
      'and send delivers path', (tester) async {
    final detail = makeDetail();
    final repo = FakeChatRepository(
      initialChats: <Chat>[detail.chat],
      initialDetails: <String, ChatDetail>{detail.chat.id: detail},
    );
    repo.mentionsByChat[detail.chat.id] = const <ChatMentionCandidate>[
      ChatMentionCandidate(
        path: 'lib/main.dart',
        label: 'main.dart',
        kind: ChatMentionKind.file,
      ),
      ChatMentionCandidate(
        path: 'lib/src/',
        label: 'src/',
        kind: ChatMentionKind.folder,
      ),
    ];

    await mount(tester, chatRepo: repo, chatId: detail.chat.id);

    final textField = find.descendant(
      of: find.byKey(const Key('chat_composer_input')),
      matching: find.byType(TextField),
    );
    await tester.tap(textField);
    await tester.pump();
    await tester.enterText(textField, 'Check @');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('chat_mention_menu')), findsOneWidget);
    expect(find.text('FILES & FOLDERS'), findsOneWidget);
    expect(find.text('main.dart'), findsOneWidget);
    expect(find.text('src/'), findsOneWidget);

    // Arrow down to select `lib/src/`, then Enter to insert chip.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('chat_mention_menu')), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('chat_mention_chip_lib/src/')),
      findsOneWidget,
    );

    // Press Enter to send the message; path reaches the backend.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(repo.sendCalls, hasLength(1));
    expect(repo.sendCalls.single.text, 'lib/src/\n\nCheck');
  });

  testWidgets('mention chip can be removed and Escape dismisses menu', (
    tester,
  ) async {
    final detail = makeDetail();
    final repo = FakeChatRepository(
      initialChats: <Chat>[detail.chat],
      initialDetails: <String, ChatDetail>{detail.chat.id: detail},
    );
    repo.mentionsByChat[detail.chat.id] = const <ChatMentionCandidate>[
      ChatMentionCandidate(
        path: 'README.md',
        label: 'README.md',
        kind: ChatMentionKind.file,
      ),
    ];

    await mount(tester, chatRepo: repo, chatId: detail.chat.id);

    final textField = find.descendant(
      of: find.byKey(const Key('chat_composer_input')),
      matching: find.byType(TextField),
    );
    await tester.tap(textField);
    await tester.enterText(textField, '@');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('chat_mention_menu')), findsOneWidget);

    // Escape closes the menu.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chat_mention_menu')), findsNothing);

    // Typing again re-opens and clicking inserts the chip.
    await tester.enterText(textField, '@READ');
    await tester.pump(HiveMotionTokens.standard.medium);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chat_mention_menu')), findsOneWidget);

    await tester.tap(find.text('README.md'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('chat_mention_chip_README.md')),
      findsOneWidget,
    );

    // Remove the chip via its remove button.
    final removeButton = find.bySemanticsLabel('Remove mention README.md');
    await tester.tap(removeButton);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('chat_mention_chip_README.md')),
      findsNothing,
    );
  });

  testWidgets('scratch chat without workspace shows ATTACHMENTS group', (
    tester,
  ) async {
    final detail = makeDetail(
      id: 'c-scratch',
      workspaceId: null,
      targetKind: ChatTargetKind.scratch,
    );
    final repo = FakeChatRepository(
      initialChats: <Chat>[detail.chat],
      initialDetails: <String, ChatDetail>{detail.chat.id: detail},
    );
    repo.mentionsByChat[detail.chat.id] = const <ChatMentionCandidate>[
      ChatMentionCandidate(
        path: '/chats/c-scratch/attachments/a1.txt',
        label: 'notes.txt',
        kind: ChatMentionKind.attachment,
      ),
    ];

    await mount(tester, chatRepo: repo, chatId: detail.chat.id);

    final textField = find.descendant(
      of: find.byKey(const Key('chat_composer_input')),
      matching: find.byType(TextField),
    );
    await tester.tap(textField);
    await tester.enterText(textField, '@');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('chat_mention_menu')), findsOneWidget);
    expect(find.text('ATTACHMENTS'), findsOneWidget);
    expect(find.text('notes.txt'), findsOneWidget);
  });

  testWidgets('email addresses do not open the mention menu', (tester) async {
    final detail = makeDetail();
    final repo = FakeChatRepository(
      initialChats: <Chat>[detail.chat],
      initialDetails: <String, ChatDetail>{detail.chat.id: detail},
    );
    await mount(tester, chatRepo: repo, chatId: detail.chat.id);

    final textField = find.descendant(
      of: find.byKey(const Key('chat_composer_input')),
      matching: find.byType(TextField),
    );
    await tester.tap(textField);
    await tester.enterText(textField, 'user@example.com');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('chat_mention_menu')), findsNothing);
  });
}

final class _FakeWebSocketSession implements BackendWebSocketSession {
  final StreamController<WsEnvelope> _messages =
      StreamController<WsEnvelope>.broadcast();
  final Completer<void> _done = Completer<void>();

  @override
  ServerHelloPayload get serverHello =>
      const ServerHelloPayload(protocolVersion: 1, serverVersion: '0.1.0');

  @override
  Stream<WsEnvelope> get messages => _messages.stream;

  @override
  Future<void> get done => _done.future;

  @override
  bool get isClosed => _done.isCompleted;

  @override
  Future<Result<void>> send(WsEnvelope envelope) async => const Success(null);

  @override
  Future<void> close([int? code, String? reason]) async {
    if (!_done.isCompleted) _done.complete();
    await _messages.close();
  }
}

final class _FakeBackendClient implements BackendClient {
  @override
  Future<Result<BackendWebSocketSession>> connectWebSocket() async =>
      Success<BackendWebSocketSession>(_FakeWebSocketSession());

  @override
  Future<Result<StatusResponse>> checkStatus() async => const Success(
    StatusResponse(
      status: BackendStatus.ok,
      version: '0.1.0',
      uptimeSeconds: 1,
      dataDir: '/tmp/hive',
      database: DatabaseStatus(ok: true, schemaVersion: 1),
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeWorkspaceRepo implements WorkspaceRepository {
  const new(this._items);
  final List<Workspace> _items;

  @override
  Future<Result<List<Workspace>>> listWorkspaces() async =>
      Success<List<Workspace>>(_items);

  @override
  Future<Result<List<Worktree>>> listWorktrees(String workspaceId) async =>
      const Success<List<Worktree>>(<Worktree>[]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeSelectionStore implements WorkspaceSelectionStore {
  new(this._id);
  String? _id;

  @override
  Future<String?> load() async => _id;

  @override
  Future<void> save(String? workspaceId) async => _id = workspaceId;
}

final class _FakeHarnessRepo implements HarnessRepository {
  const new(this._items);
  final List<HarnessInfo> _items;

  @override
  Future<Result<List<HarnessInfo>>> getHarnesses() async =>
      Success<List<HarnessInfo>>(_items);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeAgentRepo implements AgentRepository {
  const new(this._items);
  final List<AgentSummary> _items;

  @override
  Future<Result<List<AgentSummary>>> listAgents({
    DefinitionScope? scope,
  }) async => Success<List<AgentSummary>>(_items);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
