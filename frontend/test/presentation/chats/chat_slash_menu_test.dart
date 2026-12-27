@Tags(<String>['skip_very_good_optimization'])
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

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
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_composer_bar.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_chat_repository.dart';
import '../../support/fake_model_catalog_repository.dart';
import '../../support/reduced_motion.dart';

const String _envCaptureDir = String.fromEnvironment('HIVE_CAPTURE_DIR');
const ValueKey<String> _boundaryKey = ValueKey<String>('slash_menu_boundary');

Future<void> _loadFonts() async {
  const fonts = <String, String>{
    'BricolageGrotesque':
        'assets/fonts/bricolage_grotesque/BricolageGrotesque-Variable.ttf',
    'Geist': 'assets/fonts/geist/Geist-Variable.ttf',
    'GeistMono': 'assets/fonts/geist_mono/GeistMono-Variable.ttf',
  };
  for (final entry in fonts.entries) {
    final bytes = await File('../design_system/${entry.value}').readAsBytes();
    final loader = FontLoader('packages/design_system/${entry.key}')
      ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    await loader.load();
  }
}

Future<void> _capture(WidgetTester tester, String fileName) async {
  if (_envCaptureDir.isEmpty) return;
  Directory(_envCaptureDir).createSync(recursive: true);
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_boundaryKey),
  );
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  });
  File(p.join(_envCaptureDir, '$fileName.png')).writeAsBytesSync(bytes!);
}

void main() {
  setUpAll(_loadFonts);

  final now = DateTime.utc(2026, 12, 27, 12);

  ChatDetail makeDetail({
    String id = 'c1',
    HarnessId harnessId = HarnessId.claudeCode,
  }) => ChatDetail(
    chat: Chat(
      id: id,
      title: 'Slash test',
      workspaceId: 'ws-1',
      targetKind: ChatTargetKind.primaryCheckout,
      targetPath: '/tmp/ws1',
      harnessId: harnessId,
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
    String? chatId,
    Size viewport = const Size(1280, 800),
    double textScale = 1.0,
    ThemeData? theme,
    FakeModelCatalogRepository? catalogRepo,
    Widget? home,
  }) async {
    tester.view.physicalSize = viewport;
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
                checkedAt: now,
                adapterStatus: HarnessAdapterStatus.acpInUse,
              ),
              HarnessInfo(
                id: HarnessId.codex,
                displayName: 'Codex',
                status: HarnessStatus.ready,
                checkedAt: now,
                adapterStatus: HarnessAdapterStatus.acpInUse,
              ),
            ]),
          ),
          modelCatalogRepositoryProvider.overrideWithValue(
            catalogRepo ?? FakeModelCatalogRepository(),
          ),
          agentRepositoryProvider.overrideWithValue(
            _FakeAgentRepo(<AgentSummary>[
              AgentSummary(
                id: 'a1',
                name: 'reviewer',
                contentHash: 'h1',
                updatedAt: now,
              ),
            ]),
          ),
        ],
        child: RepaintBoundary(
          key: _boundaryKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme ?? HiveTheme.dark(),
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: home ?? Scaffold(body: ChatPage(chatId: chatId)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  const sampleCommands = <ChatAvailableCommand>[
    ChatAvailableCommand(
      name: 'mcp',
      description: 'Harness MCP should be shadowed',
    ),
    ChatAvailableCommand(
      name: 'model',
      description: 'Harness model should be shadowed',
    ),
    ChatAvailableCommand(
      name: 'compact',
      description: 'Summarize conversation history',
    ),
    ChatAvailableCommand(
      name: 'review',
      description: 'Review code changes',
      inputHint: '<PR>',
    ),
    ChatAvailableCommand(
      name: r'$tdd',
      description: 'Test-driven workflow',
      group: ChatCommandGroup.skills,
    ),
  ];

  testWidgets('composer hint mentions / and not @ on new and active chats', (
    tester,
  ) async {
    final repo = FakeChatRepository(
      initialDetails: <String, ChatDetail>{'c1': makeDetail()},
    );
    addTearDown(repo.dispose);

    await mount(tester, chatRepo: repo);
    expect(find.textContaining('/'), findsWidgets);
    expect(
      tester.widget<TextField>(find.byType(TextField)).decoration?.hintText,
      allOf(contains('/'), isNot(contains('@'))),
    );
    await tester.tap(find.byType(TextField));
    await tester.enterText(find.byType(TextField), '/');
    await tester.pumpAndSettle();
    expect(find.text('/mcp'), findsNothing);
    expect(find.text('/model'), findsOneWidget);

    await mount(tester, chatRepo: repo, chatId: 'c1');
    expect(
      tester.widget<TextField>(find.byType(TextField)).decoration?.hintText,
      allOf(contains('/'), isNot(contains('@'))),
    );
  });

  testWidgets('groups, clashes, filtering, and keyboard controls work before '
      'the first message', (tester) async {
    final repo = FakeChatRepository(
      initialDetails: <String, ChatDetail>{'c1': makeDetail()},
    )..commandsByChat['c1'] = sampleCommands;
    addTearDown(repo.dispose);

    await mount(tester, chatRepo: repo, chatId: 'c1');
    expect(repo.getCommandsCalls, contains('c1'));

    final field = find.descendant(
      of: find.byType(HiveChatComposer),
      matching: find.byType(TextField),
    );
    await tester.tap(field);
    await tester.enterText(field, '/');
    await tester.pumpAndSettle();

    // Menu floats above the composer card.
    final menuBottom = tester.getBottomLeft(find.byType(HiveCommandMenu)).dy;
    final fieldTop = tester.getTopLeft(field).dy;
    expect(menuBottom, lessThan(fieldTop));

    // Groups shown with Hive > Skills > Harness precedence; unbuilt hidden.
    expect(find.text('HIVE'), findsOneWidget);
    expect(find.text('SKILLS'), findsOneWidget);
    expect(find.text('CLAUDE CODE'), findsOneWidget);
    expect(find.text('/mcp'), findsOneWidget);
    expect(find.text('/model'), findsOneWidget);
    expect(find.text('/effort'), findsOneWidget);
    expect(find.text('/agent'), findsOneWidget);
    expect(find.text('/new'), findsOneWidget);
    expect(find.text('/skills'), findsOneWidget);
    expect(find.text('/changes'), findsOneWidget);
    expect(find.text('Harness MCP should be shadowed'), findsNothing);
    expect(find.text('Harness model should be shadowed'), findsNothing);
    expect(find.text('/compact'), findsOneWidget);
    expect(find.text(r'/$tdd'), findsOneWidget);

    // Filtering narrows the list.
    await tester.enterText(field, '/comp');
    await tester.pumpAndSettle();
    expect(find.text('/compact'), findsOneWidget);
    expect(find.text('/model'), findsNothing);

    // Escape closes without clearing text.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(HiveCommandMenu), findsNothing);
    expect(tester.widget<TextField>(field).controller?.text, '/comp');

    // Editing reopens the menu; Tab autocompletes and closes it.
    await tester.enterText(field, '/rev');
    await tester.pumpAndSettle();
    expect(find.text('/review'), findsOneWidget);
    // /changes also matches "review" in its description and sits above /review.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller?.text, '/review ');
    expect(find.byType(HiveCommandMenu), findsNothing);

    // Pressing Enter sends the harness command with arguments unchanged.
    await tester.enterText(field, '/review PR 42');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(repo.sendCalls.single.text, '/review PR 42');

    // Finish the first turn so the composer can send a second command.
    repo.eventsController.add(
      ChatEventPayload.turnFinished(
        chatId: 'c1',
        turn: ChatTurn(
          id: 'turn-1',
          chatId: 'c1',
          sequence: 1,
          status: ChatTurnStatus.completed,
          startedAt: now,
          finishedAt: now,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Enter on a no-hint harness command sends it unchanged.
    await tester.enterText(field, '/comp');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(repo.sendCalls.last.text, '/compact');

    // Arrow wrap + Enter on /mcp opens the MCP servers dialog instead of
    // sending.
    final sendsBefore = repo.sendCalls.length;
    await tester.enterText(field, '/');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(repo.sendCalls, hasLength(sendsBefore));
    expect(repo.listMcpServersCalls, contains('c1'));
    expect(find.text('Tools · Claude Code'), findsOneWidget);
    expect(tester.widget<TextField>(field).controller?.text, isEmpty);

    await tester.tap(find.byKey(const Key('chat_mcp_close_button')));
    await tester.pumpAndSettle();
    expect(find.text('Tools · Claude Code'), findsNothing);

    // Enter on /model opens the Model menu instead of sending.
    await tester.tap(field);
    await tester.enterText(field, '/model');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(repo.sendCalls, hasLength(sendsBefore));
    expect(find.text('MODEL'), findsOneWidget);
    expect(tester.widget<TextField>(field).controller?.text, isEmpty);
  });

  testWidgets(
    'Shift+Enter inserts newline and normal Enter sends when closed',
    (tester) async {
      final repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{'c1': makeDetail()},
      );
      addTearDown(repo.dispose);

      await mount(tester, chatRepo: repo, chatId: 'c1');
      final field = find.byType(TextField);
      await tester.tap(field);
      await tester.enterText(field, 'hello');
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(repo.sendCalls, isEmpty);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(repo.sendCalls.single.text, 'hello');
    },
  );

  testWidgets(
    'live availableCommandsUpdated updates open menu and /new fires',
    (tester) async {
      var newChatCalls = 0;
      final repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{'c1': makeDetail()},
      );
      addTearDown(repo.dispose);

      await mount(tester, chatRepo: repo, chatId: 'c1');
      final activeField = find.byType(TextField);
      await tester.tap(activeField);
      await tester.enterText(activeField, '/');
      await tester.pumpAndSettle();
      expect(find.text('/livecmd'), findsNothing);

      repo.eventsController.add(
        const ChatEventPayload.availableCommandsUpdated(
          chatId: 'c1',
          commands: <ChatAvailableCommand>[
            ChatAvailableCommand(
              name: 'livecmd',
              description: 'Arrived over WebSocket',
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('/livecmd'), findsOneWidget);

      await mount(
        tester,
        chatRepo: repo,
        chatId: 'c1',
        home: Scaffold(
          body: Center(
            child: ChatComposerBar(
              chatKey: 'c1',
              chatId: 'c1',
              workspaceId: 'ws-1',
              harnessId: HarnessId.claudeCode,
              model: null,
              effort: null,
              agentId: null,
              fullPermissions: false,
              locked: false,
              isTurnActive: false,
              isSending: false,
              isStopping: false,
              offline: false,
              readOnly: false,
              hintText: 'Reply… Type / for commands',
              onNewChat: () => newChatCalls++,
              onHarnessChanged: (_) {},
              onModelEffortChanged: (_, _) {},
              onAgentChanged: (_) {},
              onFullPermissionsChanged: (_) {},
              onSend: (_, _) async => true,
              onStop: () {},
            ),
          ),
        ),
      );

      final field = find.byType(TextField);
      await tester.tap(field);
      await tester.enterText(field, '/new');
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(newChatCalls, 1);
      expect(tester.widget<TextField>(field).controller?.text, isEmpty);
    },
  );

  testWidgets('/effort is hidden when model has no levels; /agent opens menu', (
    tester,
  ) async {
    final repo = FakeChatRepository(
      initialDetails: <String, ChatDetail>{'c1': makeDetail()},
    );
    addTearDown(repo.dispose);

    await mount(
      tester,
      chatRepo: repo,
      chatId: 'c1',
      catalogRepo: FakeModelCatalogRepository(
        responses: <String, ModelCatalogResponse>{
          NodeTypeId.claudeCode: const ModelCatalogResponse.available(
            catalog: ModelCatalog(
              nodeType: NodeTypeId.claudeCode,
              defaultModelId: 'no-levels',
              models: <CatalogModel>[
                CatalogModel(id: 'no-levels', label: 'No Levels'),
              ],
            ),
          ),
        },
      ),
    );
    final field = find.byType(TextField);
    await tester.tap(field);
    await tester.enterText(field, '/');
    await tester.pumpAndSettle();
    expect(find.text('/effort'), findsNothing);
    expect(find.text('/agent'), findsOneWidget);

    await tester.enterText(field, '/agent');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('No agent'), findsOneWidget);
    expect(find.text('reviewer'), findsOneWidget);
    expect(repo.sendCalls, isEmpty);
  });

  testWidgets(
    'workspace skills show under SKILLS, send short name, and display only '
    'short name in transcript',
    (tester) async {
      final repo =
          FakeChatRepository(
              initialDetails: <String, ChatDetail>{'c1': makeDetail()},
            )
            ..commandsByChat['c1'] = const <ChatAvailableCommand>[
              ChatAvailableCommand(
                name: 'deploy',
                description: 'Deploy from workspace',
                group: ChatCommandGroup.skills,
                skillPath: '/tmp/ws1/.agents/skills/deploy/SKILL.md',
              ),
              ChatAvailableCommand(
                name: 'deploy',
                description: 'Harness duplicate should not appear',
              ),
              ChatAvailableCommand(
                name: 'compact',
                description: 'Summarize conversation history',
              ),
            ];
      addTearDown(repo.dispose);

      await mount(tester, chatRepo: repo, chatId: 'c1');
      final field = find.descendant(
        of: find.byType(HiveChatComposer),
        matching: find.byType(TextField),
      );
      await tester.tap(field);
      await tester.enterText(field, '/dep');
      await tester.pumpAndSettle();

      expect(find.text('SKILLS'), findsOneWidget);
      expect(find.text('/deploy'), findsOneWidget);
      expect(find.text('Deploy from workspace'), findsOneWidget);
      expect(find.text('Harness duplicate should not appear'), findsNothing);

      // Enter sends only the short skill command, never the SKILL.md path.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(repo.sendCalls.single.text, '/deploy');
      expect(repo.sendCalls.single.text, isNot(contains('SKILL.md')));

      // Transcript shows only the short skill name echoed by the backend.
      repo.eventsController.add(
        ChatEventPayload.blockUpserted(
          chatId: 'c1',
          block: ChatBlock.userMessage(
            id: 'u1',
            sequence: 1,
            turnId: 'turn-1',
            createdAt: now,
            text: '/deploy',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('/deploy'), findsOneWidget);
      expect(find.textContaining('SKILL.md'), findsNothing);
    },
  );

  testWidgets('captures slash menu gallery across themes, narrow, and 1.5x', (
    tester,
  ) async {
    final repo = FakeChatRepository(
      initialDetails: <String, ChatDetail>{'c1': makeDetail()},
    )..commandsByChat['c1'] = sampleCommands;
    addTearDown(repo.dispose);

    for (final spec in <(String, Size, double, ThemeData)>[
      ('slash_menu_1280x800_dark', const Size(1280, 800), 1, HiveTheme.dark()),
      (
        'slash_menu_1280x800_light',
        const Size(1280, 800),
        1,
        HiveTheme.light(),
      ),
      ('slash_menu_1024x720_dark', const Size(1024, 720), 1, HiveTheme.dark()),
      (
        'slash_menu_1024x720_1_5x_dark',
        const Size(1024, 720),
        1.5,
        HiveTheme.dark(),
      ),
    ]) {
      await mount(
        tester,
        chatRepo: repo,
        chatId: 'c1',
        viewport: spec.$2,
        textScale: spec.$3,
        theme: spec.$4,
      );
      final field = find.byType(TextField);
      await tester.tap(field);
      await tester.enterText(field, '/');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _capture(tester, spec.$1);
    }
  });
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
  new(this._selected);

  String? _selected;

  @override
  Future<String?> load() async => _selected;

  @override
  Future<void> save(String? workspaceId) async => _selected = workspaceId;
}

final class _FakeHarnessRepo implements HarnessRepository {
  new(this._items);

  final List<HarnessInfo> _items;

  @override
  Future<Result<List<HarnessInfo>>> getHarnesses() async =>
      Success<List<HarnessInfo>>(_items);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeAgentRepo implements AgentRepository {
  new(this._items);

  final List<AgentSummary> _items;

  @override
  Future<Result<List<AgentSummary>>> listAgents({
    DefinitionScope? scope,
  }) async => Success<List<AgentSummary>>(_items);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
