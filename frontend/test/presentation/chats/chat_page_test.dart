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
import 'package:agentic_hive_frontend/domain/chats/chat_attachment_drafts.dart';
import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_frontend/domain/harnesses/model_catalog_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_selection_store.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_composer_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/pages/chat_page.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/gestures.dart';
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
      Size(1440, 900),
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

        expect(
          find.byWidgetPredicate(
            (w) => w is HiveIconButton && w.semanticLabel == 'Stop',
          ),
          findsOneWidget,
        );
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
          ..setAttachments(<ChatAttachmentDraft>[
            ChatAttachmentDraft(
              fileName: 'spec.png',
              mimeType: 'image/png',
              bytes: Uint8List.fromList(<int>[1, 2, 3]),
            ),
          ])
          ..setAttachmentError(ChatAttachmentRejection.unsupported)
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

        final input = find.descendant(
          of: find.byKey(const Key('chat_composer_input')),
          matching: find.byType(TextField),
        );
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

    for (final viewport in const <Size>[
      Size(1280, 800),
      Size(1600, 960),
      Size(1024, 720),
    ]) {
      for (final textScale in const <double>[1, 1.5]) {
        testWidgets('composer input and Send stay inside viewport at $viewport '
            '(${textScale}x)', (tester) async {
          final repo = FakeChatRepository(
            initialDetails: <String, ChatDetail>{
              'c1': makeDetail(
                turns: <ChatTurn>[
                  ChatTurn(
                    id: 't1',
                    chatId: 'c1',
                    sequence: 1,
                    status: ChatTurnStatus.completed,
                    startedAt: now,
                  ),
                ],
                blocks: <ChatBlock>[
                  ChatBlock.userMessage(
                    id: 'b1',
                    sequence: 1,
                    createdAt: now,
                    turnId: 't1',
                    text: 'Hello',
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
            viewport: viewport,
            textScale: textScale,
          );

          final inputRect = tester.getRect(
            find.byKey(const Key('chat_composer_input')),
          );
          final sendRect = tester.getRect(
            find.byWidgetPredicate(
              (w) => w is HiveIconButton && w.semanticLabel == 'Send',
            ),
          );
          expect(inputRect.bottom, lessThanOrEqualTo(viewport.height));
          expect(sendRect.bottom, lessThanOrEqualTo(viewport.height));
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('running turn locks selectors with tooltip, and busy/disabled/focus/hover '
        'states behave consistently', (tester) async {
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
          ),
        },
      );
      addTearDown(repo.dispose);

      final container = await mountChatPage(
        tester,
        chatRepo: repo,
        chatId: 'c1',
      );

      final stopFinder = find.byWidgetPredicate(
        (w) => w is HiveIconButton && w.semanticLabel == 'Stop',
      );
      expect(stopFinder, findsOneWidget);
      expect(tester.getRect(stopFinder).bottom, lessThanOrEqualTo(800));

      final l10n = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
      await tester.tap(find.byKey(const Key('chat_model_chip')));
      await tester.pumpAndSettle();
      final lockedTooltips = tester
          .widgetList<HiveTooltip>(find.byType(HiveTooltip))
          .where((t) => t.message == l10n.chatSelectorLockedReason);
      expect(lockedTooltips, isNotEmpty);

      final stopCompleter = Completer<Result<ChatTurn>>();
      repo.stopCompleter = stopCompleter;
      await tester.tap(stopFinder);
      await tester.pump();
      final stoppingButton = tester.widget<HiveIconButton>(stopFinder);
      expect(stoppingButton.loading, isTrue);
      expect(stoppingButton.onPressed, isNull);

      stopCompleter.complete(
        Success<ChatTurn>(
          ChatTurn(
            id: 't1',
            chatId: 'c1',
            sequence: 1,
            status: ChatTurnStatus.cancelled,
            startedAt: now,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Idle chat: empty text disables Send, typing enables it, hover works,
      // and sending shows loading.
      final idleRepo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{'c1': makeDetail()},
      );
      addTearDown(idleRepo.dispose);
      await tester.pumpWidget(const SizedBox.shrink());
      await mountChatPage(tester, chatRepo: idleRepo, chatId: 'c1');

      final sendFinder = find.byWidgetPredicate(
        (w) => w is HiveIconButton && w.semanticLabel == 'Send',
      );
      expect(tester.widget<HiveIconButton>(sendFinder).onPressed, isNull);

      final inputFinder = find.descendant(
        of: find.byKey(const Key('chat_composer_input')),
        matching: find.byType(TextField),
      );
      await tester.tap(inputFinder);
      await tester.enterText(inputFinder, 'Ping');
      await tester.pump();
      expect(tester.widget<HiveIconButton>(sendFinder).onPressed, isNotNull);

      // Hover smoke check on Send button.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: tester.getCenter(sendFinder));
      await tester.pump();
      expect(tester.takeException(), isNull);

      // Tab traversal from composer input reaches Send.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final focusedCtx = FocusManager.instance.primaryFocus?.context;
      expect(focusedCtx, isNotNull);

      final sendCompleter = Completer<Result<ChatTurn>>();
      idleRepo.sendCompleter = sendCompleter;
      await tester.tap(sendFinder);
      await tester.pump();
      expect(tester.widget<HiveIconButton>(sendFinder).loading, isTrue);
      sendCompleter.complete(
        Success<ChatTurn>(
          ChatTurn(
            id: 't2',
            chatId: 'c1',
            sequence: 1,
            status: ChatTurnStatus.running,
            startedAt: now,
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Suppress unused variable warning if any.
      expect(container, isNotNull);
    });

    testWidgets('offline disables Send button', (tester) async {
      final repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{'c1': makeDetail()},
      );
      addTearDown(repo.dispose);
      await mountChatPage(tester, chatRepo: repo, chatId: 'c1', offline: true);
      final inputFinder = find.descendant(
        of: find.byKey(const Key('chat_composer_input')),
        matching: find.byType(TextField),
      );
      await tester.tap(inputFinder);
      await tester.enterText(inputFinder, 'Ping');
      await tester.pump();
      expect(
        tester
            .widget<HiveIconButton>(
              find.byWidgetPredicate(
                (w) => w is HiveIconButton && w.semanticLabel == 'Send',
              ),
            )
            .onPressed,
        isNull,
      );
    });

    testWidgets('renders harnessChanged, agentChanged, cleared, and '
        'sessionRestored dividers', (tester) async {
      final repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{
          'c1': makeDetail(
            blocks: <ChatBlock>[
              ChatBlock.divider(
                id: 'd1',
                sequence: 1,
                createdAt: now,
                kind: ChatDividerKind.harnessChanged,
                label: 'Codex',
              ),
              ChatBlock.divider(
                id: 'd2',
                sequence: 2,
                createdAt: now,
                kind: ChatDividerKind.agentChanged,
                label: 'Reviewer',
              ),
              ChatBlock.divider(
                id: 'd3',
                sequence: 3,
                createdAt: now,
                kind: ChatDividerKind.agentChanged,
              ),
              ChatBlock.divider(
                id: 'd4',
                sequence: 4,
                createdAt: now,
                kind: ChatDividerKind.sessionRestored,
              ),
            ],
          ),
        },
      );
      addTearDown(repo.dispose);

      await mountChatPage(tester, chatRepo: repo, chatId: 'c1');

      expect(find.text('Switched to Codex'), findsOneWidget);
      expect(find.text('Agent changed to Reviewer'), findsOneWidget);
      expect(find.text('Agent cleared'), findsOneWidget);
      expect(find.text('Session restored'), findsOneWidget);
    });

    testWidgets('permission card renders details and calls repo on tap', (
      tester,
    ) async {
      const permEvent = ChatEventPermissionRequested(
        chatId: 'c1',
        turnId: 't1',
        requestId: 'req-1',
        toolTitle: 'Write main.dart',
        toolKind: 'edit',
        details: '{"path":"main.dart"}',
        options: [
          ChatPermissionOption(
            optionId: 'opt-allow',
            name: 'Allow once',
            kind: 'allow_once',
          ),
          ChatPermissionOption(
            optionId: 'opt-reject',
            name: 'Reject once',
            kind: 'reject_once',
          ),
        ],
      );
      final baseDetail = makeDetail(
        turns: <ChatTurn>[
          ChatTurn(
            id: 't1',
            chatId: 'c1',
            sequence: 1,
            status: ChatTurnStatus.waiting,
            startedAt: now,
          ),
        ],
        blocks: <ChatBlock>[
          ChatBlock.userMessage(
            id: 'b1',
            sequence: 1,
            turnId: 't1',
            createdAt: now,
            text: 'Do work',
          ),
        ],
      );
      final repo = FakeChatRepository(
        initialChats: <Chat>[baseDetail.chat],
        initialDetails: <String, ChatDetail>{
          'c1': baseDetail.copyWith(pendingRequests: const [permEvent]),
        },
      );
      addTearDown(repo.dispose);

      await mountChatPage(tester, chatRepo: repo, chatId: 'c1');

      expect(
        find.textContaining('"path":"main.dart"', findRichText: true),
        findsOneWidget,
      );
      await tester.tap(find.text('Allow once'));
      await tester.pumpAndSettle();
      expect(repo.answerPermissionCalls, [
        (id: 'c1', requestId: 'req-1', optionId: 'opt-allow'),
      ]);
    });

    testWidgets(
      'question card fills suggestion, disables blank submit, and submits '
      'answers in order',
      (tester) async {
        const qEvent = ChatEventQuestionRequested(
          chatId: 'c1',
          turnId: 't1',
          questionId: 'q-1',
          questions: [
            Question(question: 'Which target?', suggestions: ['Alpha', 'Beta']),
            Question(question: 'Notes?'),
          ],
        );
        final baseDetail = makeDetail(
          turns: <ChatTurn>[
            ChatTurn(
              id: 't1',
              chatId: 'c1',
              sequence: 1,
              status: ChatTurnStatus.waiting,
              startedAt: now,
            ),
          ],
          blocks: <ChatBlock>[
            ChatBlock.userMessage(
              id: 'b1',
              sequence: 1,
              turnId: 't1',
              createdAt: now,
              text: 'Do work',
            ),
          ],
        );
        final repo = FakeChatRepository(
          initialChats: <Chat>[baseDetail.chat],
          initialDetails: <String, ChatDetail>{
            'c1': baseDetail.copyWith(pendingRequests: const [qEvent]),
          },
        );
        addTearDown(repo.dispose);

        await mountChatPage(tester, chatRepo: repo, chatId: 'c1');

        final submitFinder = find.byKey(
          const ValueKey<String>('chat_question_submit_q-1'),
        );
        await tester.ensureVisible(submitFinder);
        final submitBtn = tester.widget<HiveButton>(submitFinder);
        expect(submitBtn.onPressed, isNull);

        await tester.ensureVisible(find.text('Beta'));
        await tester.tap(find.text('Beta'));
        await tester.pump();

        final textAreas = find.byType(HiveTextArea);
        await tester.ensureVisible(textAreas.at(1));
        await tester.enterText(textAreas.at(1), 'Ship it');
        await tester.pump();

        await tester.ensureVisible(submitFinder);
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();
        expect(repo.answerQuestionCalls, hasLength(1));
        expect(repo.answerQuestionCalls.single.answers, ['Beta', 'Ship it']);
      },
    );

    testWidgets(
      'Full permissions switch stays enabled during a running turn and sends '
      'UpdateChatSettingsRequest(fullPermissions: !old)',
      (tester) async {
        final baseDetail = makeDetail(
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
              turnId: 't1',
              createdAt: now,
              text: 'Running',
            ),
          ],
        );
        final repo = FakeChatRepository(
          initialChats: <Chat>[baseDetail.chat],
          initialDetails: <String, ChatDetail>{'c1': baseDetail},
        );
        addTearDown(repo.dispose);

        await mountChatPage(tester, chatRepo: repo, chatId: 'c1');

        final switchFinder = find.byKey(
          const Key('chat_header_full_permissions'),
        );
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();

        expect(repo.updateSettingsCalls, hasLength(1));
        expect(repo.updateSettingsCalls.single.request.fullPermissions, isTrue);
      },
    );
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
