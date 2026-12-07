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
import 'package:agentic_hive_frontend/domain/harnesses/model_catalog_repository.dart';
import 'package:agentic_hive_frontend/domain/runs/run_attachment_drafts.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_selection_store.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_composer_controller.dart';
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

void main() {
  final now = DateTime.utc(2026, 12, 7, 10);

  ChatDetail makeDetail({
    String id = 'c1',
    bool folderMissing = false,
    List<ChatTurn> turns = const <ChatTurn>[],
    List<ChatBlock> blocks = const <ChatBlock>[],
  }) {
    return ChatDetail(
      chat: Chat(
        id: id,
        title: 'Test chat',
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
      turns: turns,
      blocks: blocks,
      attachments: const <ChatAttachment>[],
    );
  }

  Future<ProviderContainer> mountChatPage(
    WidgetTester tester, {
    required FakeChatRepository chatRepo,
    String? chatId,
    Size viewport = const Size(1280, 800),
    double textScale = 1.0,
    bool offline = false,
  }) async {
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final client = _FakeBackendClient(offline: offline);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendClientProvider.overrideWithValue(client),
          chatRepositoryProvider.overrideWithValue(chatRepo),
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
              HarnessInfo(
                id: HarnessId.codex,
                displayName: 'Codex',
                status: HarnessStatus.ready,
                checkedAt: now,
                adapterStatus: HarnessAdapterStatus.notInstalled,
              ),
            ]),
          ),
          modelCatalogRepositoryProvider.overrideWithValue(
            _FakeModelCatalogRepo(),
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
        child: MaterialApp(
          theme: HiveTheme.dark(),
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
          home: ChatPage(chatId: chatId),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
  }

  group('ChatPage state matrix & viewports', () {
    for (final viewport in const <Size>[
      Size(1024, 720),
      Size(1280, 800),
      Size(1600, 960),
    ]) {
      testWidgets('renders new chat welcome without overflow at $viewport', (
        tester,
      ) async {
        final repo = FakeChatRepository();
        addTearDown(repo.dispose);
        await mountChatPage(tester, chatRepo: repo, viewport: viewport);

        expect(find.text('Start a chat'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('renders 1.5x text at 1024x720 without overflow', (
      tester,
    ) async {
      final repo = FakeChatRepository();
      addTearDown(repo.dispose);
      await mountChatPage(
        tester,
        chatRepo: repo,
        viewport: const Size(1024, 720),
        textScale: 1.5,
      );
      expect(find.text('Start a chat'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'active chat renders failed turn retry, cancelled, interrupted, '
      'folder gone, and offline banners',
      (tester) async {
        final repo = FakeChatRepository(
          initialDetails: <String, ChatDetail>{
            'c1': makeDetail(
              folderMissing: true,
              turns: <ChatTurn>[
                ChatTurn(
                  id: 't1',
                  chatId: 'c1',
                  sequence: 1,
                  status: ChatTurnStatus.cancelled,
                  startedAt: now,
                ),
                ChatTurn(
                  id: 't2',
                  chatId: 'c1',
                  sequence: 2,
                  status: ChatTurnStatus.interrupted,
                  startedAt: now,
                ),
                ChatTurn(
                  id: 't3',
                  chatId: 'c1',
                  sequence: 3,
                  status: ChatTurnStatus.failed,
                  errorMessage: 'Harness crashed',
                  startedAt: now,
                ),
              ],
              blocks: <ChatBlock>[
                ChatBlock.userMessage(
                  id: 'b1',
                  sequence: 1,
                  createdAt: now,
                  turnId: 't1',
                  text: 'Hi',
                ),
                ChatBlock.agentMessage(
                  id: 'b2',
                  sequence: 2,
                  createdAt: now,
                  turnId: 't1',
                  markdown: 'Hello!',
                ),
              ],
            ),
          },
        );
        addTearDown(repo.dispose);

        await mountChatPage(
          tester,
          chatRepo: repo,
          chatId: 'c1',
          offline: true,
        );

        expect(find.byKey(const Key('chat_offline_banner')), findsOneWidget);
        expect(
          find.byKey(const Key('chat_folder_missing_banner')),
          findsOneWidget,
        );
        expect(find.text('Harness crashed'), findsOneWidget);
        await tester.drag(
          find.byType(HiveTranscriptView),
          const Offset(0, 600),
        );
        await tester.pumpAndSettle();
        expect(find.text('Turn cancelled'), findsOneWidget);
        expect(
          find.text('Turn interrupted by backend restart'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'running turn shows Stop, Running…, and permission/question cards',
      (tester) async {
        final repo = FakeChatRepository(
          initialDetails: <String, ChatDetail>{
            'c1': makeDetail(
              turns: <ChatTurn>[
                ChatTurn(
                  id: 't1',
                  chatId: 'c1',
                  sequence: 1,
                  status: ChatTurnStatus.running,
                  startedAt: now,
                ),
              ],
              blocks: <ChatBlock>[
                ChatBlock.userMessage(
                  id: 'b1',
                  sequence: 1,
                  createdAt: now,
                  turnId: 't1',
                  text: 'Edit file',
                ),
              ],
            ),
          },
        );
        addTearDown(repo.dispose);

        await mountChatPage(tester, chatRepo: repo, chatId: 'c1');

        expect(find.byKey(const Key('chat_stop_button')), findsOneWidget);
        expect(find.text('Running…'), findsOneWidget);

        repo.eventsController.add(
          const ChatEventPayload.permissionRequested(
            chatId: 'c1',
            turnId: 't1',
            requestId: 'p1',
            toolTitle: 'Edit lib/main.dart',
            options: <ChatPermissionOption>[
              ChatPermissionOption(
                optionId: 'allow',
                name: 'Allow once',
                kind: 'allow_once',
              ),
            ],
          ),
        );
        repo.eventsController.add(
          const ChatEventPayload.questionRequested(
            chatId: 'c1',
            turnId: 't1',
            questionId: 'q1',
            questions: <Question>[Question(question: 'Which branch?')],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Permission requested'), findsOneWidget);
        expect(find.text('Allow once'), findsOneWidget);
        expect(find.text('Question from agent'), findsOneWidget);
        expect(find.text('Which branch?'), findsOneWidget);
      },
    );

    testWidgets(
      'renders attachment chips, error banner, and drop zone active',
      (tester) async {
        final repo = FakeChatRepository(
          initialDetails: <String, ChatDetail>{'c1': makeDetail()},
        );
        addTearDown(repo.dispose);

        final container = await mountChatPage(
          tester,
          chatRepo: repo,
          chatId: 'c1',
        );
        container.read(chatComposerControllerProvider('c1').notifier)
          ..setAttachments(<RunAttachmentDraft>[
            RunAttachmentDraft(
              fileName: 'spec.png',
              mimeType: 'image/png',
              bytes: Uint8List.fromList(<int>[1, 2, 3]),
            ),
          ])
          ..setAttachmentError('Unsupported file type')
          ..setDropActive(true);
        await tester.pumpAndSettle();

        expect(find.text('spec.png'), findsOneWidget);
        expect(find.text('Unsupported file type'), findsOneWidget);
        expect(find.text('Drop images or documents to attach'), findsOneWidget);
      },
    );

    testWidgets(
      'Enter sends, Shift+Enter adds newline, Escape does not call stopTurn',
      (tester) async {
        final repo = FakeChatRepository(
          initialDetails: <String, ChatDetail>{'c1': makeDetail()},
        );
        addTearDown(repo.dispose);

        await mountChatPage(tester, chatRepo: repo, chatId: 'c1');

        final input = find.byKey(const Key('chat_composer_input'));
        await tester.tap(input);
        await tester.enterText(input, 'First line');
        await tester.pump();

        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        expect(repo.sendCalls, isEmpty);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(repo.stopCalls, isEmpty);

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(repo.sendCalls, hasLength(1));
      },
    );

    testWidgets('meets accessibility guidelines on active chat', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();

      final repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{'c1': makeDetail()},
      );
      addTearDown(repo.dispose);

      await mountChatPage(tester, chatRepo: repo, chatId: 'c1');

      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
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
  }
}

final class _FakeBackendClient implements BackendClient {
  new({required this.offline});
  final bool offline;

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
  Future<Result<BackendWebSocketSession>> connectWebSocket() async {
    if (offline) {
      return const FailureResult<BackendWebSocketSession>(
        NetworkFailure('offline'),
      );
    }
    return Success<BackendWebSocketSession>(_FakeWebSocketSession());
  }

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
  new(this._id);
  String? _id;

  @override
  Future<String?> load() async => _id;

  @override
  Future<void> save(String? workspaceId) async {
    _id = workspaceId;
  }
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

final class _FakeModelCatalogRepo implements ModelCatalogRepository {
  @override
  Future<Result<ModelCatalogResponse>> read(
    String nodeType, {
    required bool refresh,
  }) async => const Success<ModelCatalogResponse>(
    ModelCatalogAvailable(
      catalog: ModelCatalog(
        nodeType: 'harness.claude_code',
        models: <CatalogModel>[
          CatalogModel(
            id: 'sonnet',
            label: 'Claude Sonnet',
            levels: <EffortLevel>[EffortLevel(id: 'high', label: 'High')],
          ),
        ],
      ),
    ),
  );
}

final class _FakeAgentRepo implements AgentRepository {
  new(this._agents);
  final List<AgentSummary> _agents;

  @override
  Future<Result<List<AgentSummary>>> listAgents({
    DefinitionScope? scope,
  }) async => Success<List<AgentSummary>>(_agents);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
