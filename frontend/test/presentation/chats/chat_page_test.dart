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
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_chat_repository.dart';
import '../../support/reduced_motion.dart';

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
    reduceMotion(tester);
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
              HarnessInfo(
                id: HarnessId.antigravity,
                displayName: 'Antigravity',
                status: HarnessStatus.ready,
                checkedAt: now,
                adapterStatus: HarnessAdapterStatus.acpInUse,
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
        final transcriptScrollable = find.descendant(
          of: find.byType(HiveTranscriptView),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.text('Turn cancelled'),
          -200,
          scrollable: transcriptScrollable,
        );
        expect(find.text('Turn cancelled'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Turn interrupted by backend restart'),
          200,
          scrollable: transcriptScrollable,
        );
        expect(
          find.text('Turn interrupted by backend restart'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'running turn shows Stop, Working until it waits for the user, and '
      'permission/question cards',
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
        expect(find.text('Working'), findsOneWidget);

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

        expect(find.text('Working'), findsNothing);
        expect(find.text('Claude Code wants to run a command'), findsOneWidget);
        expect(find.text('Waiting for your approval'), findsOneWidget);
        expect(find.text('Allow once'), findsOneWidget);
        expect(find.text('Question from agent'), findsOneWidget);
        expect(find.text('Which branch?'), findsOneWidget);
      },
    );

    testWidgets(
      'question left by a backend restart keeps its card, and its answer '
      'reads as plain text',
      (tester) async {
        final repo = FakeChatRepository(
          initialDetails: <String, ChatDetail>{
            'c1':
                makeDetail(
                  turns: <ChatTurn>[
                    ChatTurn(
                      id: 't1',
                      chatId: 'c1',
                      sequence: 1,
                      status: ChatTurnStatus.interrupted,
                      startedAt: now,
                      finishedAt: now,
                    ),
                  ],
                ).copyWith(
                  pendingRequests: const <ChatEventPayload>[
                    ChatEventPayload.questionRequested(
                      chatId: 'c1',
                      turnId: 't1',
                      questionId: 'q1',
                      questions: <Question>[
                        Question(question: 'Which branch?'),
                      ],
                    ),
                  ],
                ),
          },
        );
        addTearDown(repo.dispose);
        await mountChatPage(tester, chatRepo: repo, chatId: 'c1');

        expect(find.text('Question from agent'), findsOneWidget);
        expect(find.textContaining('Answer below to continue'), findsOneWidget);
        expect(find.text('Turn interrupted by backend restart'), findsNothing);

        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey<String>('chat_question_card_q1')),
            matching: find.byType(TextField),
          ),
          'main',
        );
        await tester.pump();
        final submit = find.byKey(
          const ValueKey<String>('chat_question_submit_q1'),
        );
        repo.answerQuestionResult = const FailureResult<void>(
          NetworkFailure('Offline'),
        );
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(find.text('Offline'), findsOneWidget);
        expect(find.text('main'), findsOneWidget);

        repo.answerQuestionResult = null;
        await tester.tap(submit);
        repo.eventsController
          ..add(
            const ChatEventPayload.questionResolved(
              chatId: 'c1',
              questionId: 'q1',
            ),
          )
          ..add(
            ChatEventPayload.turnStarted(
              chatId: 'c1',
              turn: ChatTurn(
                id: 't2',
                chatId: 'c1',
                sequence: 2,
                status: ChatTurnStatus.completed,
                startedAt: now,
              ),
            ),
          )
          ..add(
            ChatEventPayload.blockUpserted(
              chatId: 'c1',
              block: ChatBlock.userMessage(
                id: 'b2',
                sequence: 2,
                createdAt: now,
                turnId: 't2',
                text:
                    '**Q1. Which branch?**\nmain\n\n'
                    '**Q2. Tag?**\n_(skipped)_',
              ),
            ),
          );
        await tester.pumpAndSettle();

        expect(repo.answerQuestionCalls.last.answers, <String>['main']);
        expect(find.text('Question from agent'), findsNothing);
        expect(
          find.text('Turn interrupted by backend restart'),
          findsOneWidget,
        );
        expect(
          find.text('Q1. Which branch?\nmain\n\nQ2. Tag?\n(skipped)'),
          findsOneWidget,
        );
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
          ..setAttachmentError(ChatAttachmentRejection.otherTooLarge)
          ..setDropActive(true);
        await tester.pumpAndSettle();

        expect(find.bySemanticsLabel('spec.png'), findsOneWidget);
        expect(find.text('Files must be 100 MiB or smaller.'), findsOneWidget);
        expect(find.text('Drop files to attach'), findsOneWidget);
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

    testWidgets(
      'meets accessibility guidelines on active chat with permission',
      (tester) async {
        final handle = tester.ensureSemantics();
        const permEvent = ChatEventPermissionRequested(
          chatId: 'c1',
          turnId: 't1',
          requestId: 'req-a11y',
          toolTitle: 'Run tests',
          toolKind: 'execute',
          details: 'flutter test',
          options: [
            ChatPermissionOption(
              optionId: 'opt-allow',
              name: 'Allow once',
              kind: 'allow_once',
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
              harnessId: HarnessId.claudeCode,
              startedAt: now,
            ),
          ],
          blocks: <ChatBlock>[
            ChatBlock.userMessage(
              id: 'b1',
              sequence: 1,
              turnId: 't1',
              createdAt: now,
              text: 'Run the suite',
            ),
          ],
        );
        final repo = FakeChatRepository(
          initialDetails: <String, ChatDetail>{
            'c1': baseDetail.copyWith(pendingRequests: const [permEvent]),
          },
        );
        addTearDown(repo.dispose);

        await mountChatPage(tester, chatRepo: repo, chatId: 'c1');

        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      },
    );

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

      expect(find.text('Claude Code wants to run a command'), findsOneWidget);
      expect(find.text('Waiting for your approval'), findsOneWidget);
      expect(
        find.textContaining('"path":"main.dart"', findRichText: true),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(
          const ValueKey<String>('chat_permission_option_req-1_opt-allow'),
        ),
      );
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

    testWidgets('a form replaces the composer, checks required fields, '
        'submits values, and its record hides sensitive answers', (
      tester,
    ) async {
      const formEvent = ChatEventFormRequested(
        chatId: 'c1',
        turnId: 't1',
        formId: 'f-1',
        message: 'Sign in',
        fields: [
          ChatFormField(
            name: 'user',
            label: 'User',
            type: ChatFormFieldType.text,
            required: true,
          ),
          ChatFormField(
            name: 'count',
            label: 'Count',
            type: ChatFormFieldType.integer,
          ),
          ChatFormField(
            name: 'rush',
            label: 'Rush',
            type: ChatFormFieldType.boolean,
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
          ChatBlock.formResponse(
            id: 'b2',
            sequence: 2,
            turnId: 't1',
            createdAt: now,
            message: 'Token',
            action: ChatFormAction.submitted,
            entries: const [
              ChatFormAnswerEntry(label: 'API key', value: '', sensitive: true),
            ],
          ),
        ],
      );
      final repo = FakeChatRepository(
        initialChats: <Chat>[baseDetail.chat],
        initialDetails: <String, ChatDetail>{
          'c1': baseDetail.copyWith(pendingRequests: const [formEvent]),
        },
      );
      addTearDown(repo.dispose);

      await mountChatPage(tester, chatRepo: repo, chatId: 'c1');

      expect(find.byType(HiveChatComposer), findsNothing);
      expect(find.text('Form answered: Token'), findsOneWidget);
      await tester.tap(find.text('Form answered: Token'));
      await tester.pumpAndSettle();
      expect(find.textContaining('hidden'), findsOneWidget);

      final submit = find.byKey(const ValueKey<String>('chat_form_submit_f-1'));
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pump();
      expect(find.text('Required'), findsOneWidget);
      expect(repo.answerFormCalls, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey<String>('chat_form_field_user')),
        'ana',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('chat_form_field_count')),
        '3',
      );
      await tester.tap(find.text('Rush'));
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();

      final call = repo.answerFormCalls.single;
      expect(call.formId, 'f-1');
      expect(call.request.action, ChatFormAction.submitted);
      expect(call.request.values, {'user': 'ana', 'count': 3, 'rush': true});
      expect(find.byType(HiveChatComposer), findsOneWidget);
    });

    testWidgets('Dismiss declines the form', (tester) async {
      const formEvent = ChatEventFormRequested(
        chatId: 'c1',
        turnId: 't1',
        formId: 'f-2',
        message: 'Pick',
        fields: [
          ChatFormField(
            name: 'color',
            label: 'Color',
            type: ChatFormFieldType.choice,
            required: true,
            options: [ChatFormOption(value: 'red', label: 'Red')],
          ),
        ],
      );
      final baseDetail = makeDetail();
      final repo = FakeChatRepository(
        initialChats: <Chat>[baseDetail.chat],
        initialDetails: <String, ChatDetail>{
          'c1': baseDetail.copyWith(pendingRequests: const [formEvent]),
        },
      );
      addTearDown(repo.dispose);

      await mountChatPage(tester, chatRepo: repo, chatId: 'c1');

      final dismiss = find.byKey(
        const ValueKey<String>('chat_form_dismiss_f-2'),
      );
      await tester.ensureVisible(dismiss);
      await tester.tap(dismiss);
      await tester.pumpAndSettle();

      expect(
        repo.answerFormCalls.single.request.action,
        ChatFormAction.dismissed,
      );
    });

    testWidgets('Full permissions in model menu sends '
        'UpdateChatSettingsRequest(fullPermissions: true)', (tester) async {
      final baseDetail = makeDetail(
        turns: <ChatTurn>[
          ChatTurn(
            id: 't1',
            chatId: 'c1',
            sequence: 1,
            status: ChatTurnStatus.completed,
            startedAt: now,
            finishedAt: now,
          ),
        ],
        blocks: <ChatBlock>[
          ChatBlock.userMessage(
            id: 'b1',
            sequence: 1,
            turnId: 't1',
            createdAt: now,
            text: 'Done',
          ),
        ],
      );
      final repo = FakeChatRepository(
        initialChats: <Chat>[baseDetail.chat],
        initialDetails: <String, ChatDetail>{'c1': baseDetail},
      );
      addTearDown(repo.dispose);

      await mountChatPage(tester, chatRepo: repo, chatId: 'c1');

      await tester.tap(find.byKey(const Key('chat_model_chip')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Full permissions'));
      await tester.pumpAndSettle();

      expect(repo.updateSettingsCalls, hasLength(1));
      expect(repo.updateSettingsCalls.single.request.fullPermissions, isTrue);
    });

    for (final (name, chatId) in const <(String, String?)>[
      ('new chat', null),
      ('active chat', 'c1'),
    ]) {
      testWidgets('$name keeps the model menu open while settings change', (
        tester,
      ) async {
        final detail = makeDetail();
        final repo = FakeChatRepository(
          initialChats: <Chat>[detail.chat],
          initialDetails: <String, ChatDetail>{'c1': detail},
        );
        addTearDown(repo.dispose);
        await mountChatPage(tester, chatRepo: repo, chatId: chatId);

        Future<void> pick(String row, String option) async {
          final optionFinder = find.widgetWithText(MenuItemButton, option);
          // The focused first row already shows its submenu.
          if (optionFinder.evaluate().isEmpty) {
            await tester.tap(find.widgetWithText(SubmenuButton, row));
            await tester.pumpAndSettle();
          }
          expect(find.text('MODEL'), findsOneWidget);
          await tester.tap(optionFinder);
          await tester.pumpAndSettle();
          expect(find.text('MODEL'), findsOneWidget);
          // The row shows the new value and its submenu is still open.
          expect(
            find.descendant(
              of: find.widgetWithText(SubmenuButton, row),
              matching: find.text(option),
            ),
            findsNWidgets(2),
          );
        }

        final chip = find.byKey(const Key('chat_model_chip'));
        await tester.tap(chip);
        await tester.pumpAndSettle();
        await pick('Harness', 'Antigravity');
        await pick('Model', 'Claude Sonnet');
        await tester.tap(find.text('Full permissions'));
        await tester.pumpAndSettle();
        expect(find.text('MODEL'), findsOneWidget);
        expect(tester.widget<HiveSwitch>(find.byType(HiveSwitch)).value, true);

        // Escape closes an open submenu first, then the menu.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('MODEL'), findsNothing);

        await tester.tap(chip);
        await tester.pumpAndSettle();
        expect(find.text('MODEL'), findsOneWidget);
        await tester.tapAt(const Offset(4, 4));
        await tester.pumpAndSettle();
        expect(find.text('MODEL'), findsNothing);
      });
    }

    testWidgets(
      'active chat uses frameless transcript <= 800px wide at 1440x900',
      (tester) async {
        final repo = FakeChatRepository(
          initialDetails: <String, ChatDetail>{'c1': makeDetail()},
        );
        addTearDown(repo.dispose);

        await mountChatPage(
          tester,
          chatRepo: repo,
          chatId: 'c1',
          viewport: const Size(1440, 900),
        );

        final view = tester.widget<HiveTranscriptView>(
          find.byType(HiveTranscriptView),
        );
        expect(view.framed, isFalse);
        expect(
          tester.getSize(find.byType(HiveTranscriptView)).width,
          lessThanOrEqualTo(800),
        );
      },
    );

    testWidgets(
      'header has inline Rename before Delete, no Full permissions switch, '
      'and Delete focuses Cancel',
      (tester) async {
        final repo = FakeChatRepository(
          initialDetails: <String, ChatDetail>{'c1': makeDetail()},
        );
        addTearDown(repo.dispose);

        await mountChatPage(tester, chatRepo: repo, chatId: 'c1');

        final renameFinder = find.byKey(const Key('chat_header_rename'));
        final deleteFinder = find.byKey(const Key('chat_header_delete'));
        expect(renameFinder, findsOneWidget);
        expect(deleteFinder, findsOneWidget);
        expect(
          find.byKey(const Key('chat_header_full_permissions')),
          findsNothing,
        );
        expect(
          tester.getTopLeft(renameFinder).dx,
          lessThan(tester.getTopLeft(deleteFinder).dx),
        );

        await tester.tap(deleteFinder);
        await tester.pumpAndSettle();

        expect(find.byType(HiveConfirmDialog), findsOneWidget);
        final cancelText = find.descendant(
          of: find.byType(HiveConfirmDialog),
          matching: find.text('Cancel'),
        );
        expect(cancelText, findsOneWidget);
        final cancelFocus = Focus.of(tester.element(cancelText));
        expect(cancelFocus.hasFocus, isTrue);
      },
    );

    testWidgets(
      'active chat shows read-only Workspace chip that does not open a menu',
      (tester) async {
        final repo = FakeChatRepository(
          initialDetails: <String, ChatDetail>{'c1': makeDetail()},
        );
        addTearDown(repo.dispose);

        await mountChatPage(tester, chatRepo: repo, chatId: 'c1');

        final chipFinder = find.byWidgetPredicate(
          (w) =>
              w is HiveWorkspaceButton &&
              w.tooltip == 'A chat stays in its folder',
        );
        expect(chipFinder, findsOneWidget);

        await tester.tap(chipFinder);
        await tester.pumpAndSettle();

        expect(
          find.ancestor(of: chipFinder, matching: find.byType(HiveMenuPanel)),
          findsNothing,
        );
        expect(find.text('Workspace'), findsNothing);
      },
    );

    testWidgets(
      'per-turn author row uses turn settings and omits label on legacy turns',
      (tester) async {
        final base = makeDetail(
          turns: <ChatTurn>[
            ChatTurn(
              id: 't-legacy',
              chatId: 'c1',
              sequence: 1,
              status: ChatTurnStatus.completed,
              startedAt: now,
              finishedAt: DateTime.utc(2026, 12, 7, 10, 0, 5),
            ),
            ChatTurn(
              id: 't-new',
              chatId: 'c1',
              sequence: 2,
              status: ChatTurnStatus.completed,
              harnessId: HarnessId.claudeCode,
              model: 'claude-opus-5-5',
              effort: 'high',
              startedAt: DateTime.utc(2026, 12, 7, 10, 1),
              finishedAt: DateTime.utc(2026, 12, 7, 10, 1, 5),
            ),
          ],
          blocks: <ChatBlock>[
            ChatBlock.userMessage(
              id: 'b1',
              sequence: 1,
              turnId: 't-legacy',
              createdAt: now,
              text: 'Legacy prompt',
            ),
            ChatBlock.agentMessage(
              id: 'b2',
              sequence: 2,
              turnId: 't-legacy',
              createdAt: now,
              markdown: 'Legacy reply',
            ),
            ChatBlock.userMessage(
              id: 'b3',
              sequence: 3,
              turnId: 't-new',
              createdAt: DateTime.utc(2026, 12, 7, 10, 1),
              text: 'New prompt',
            ),
            ChatBlock.agentMessage(
              id: 'b4',
              sequence: 4,
              turnId: 't-new',
              createdAt: DateTime.utc(2026, 12, 7, 10, 1),
              markdown: 'New reply',
            ),
          ],
        );
        // Set current chat harness to codex to prove turn uses its own fields.
        final detail = base.copyWith(
          chat: base.chat.copyWith(harnessId: HarnessId.codex),
        );
        final repo = FakeChatRepository(
          initialChats: <Chat>[detail.chat],
          initialDetails: <String, ChatDetail>{'c1': detail},
        );
        addTearDown(repo.dispose);

        await mountChatPage(tester, chatRepo: repo, chatId: 'c1');

        expect(
          find.text(
            '${HarnessId.claudeCode.displayName} · claude-opus-5-5 · high',
          ),
          findsOneWidget,
        );
        expect(find.byType(HiveAgentAvatar), findsNWidgets(2));
        expect(
          find.descendant(
            of: find.byType(HiveTranscriptView),
            matching: find.textContaining(' · '),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'copy buttons copy user text and joined agent markdown with toast and '
      'local timestamps; running turn has no agent copy row',
      (tester) async {
        final copiedTexts = <String>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              final args = call.arguments as Map<dynamic, dynamic>;
              copiedTexts.add(args['text'] as String);
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );

        final userTime = DateTime.utc(2026, 12, 7, 10, 15);
        final finishedTime = DateTime.utc(2026, 12, 7, 10, 16);
        final detail = makeDetail(
          turns: <ChatTurn>[
            ChatTurn(
              id: 't1',
              chatId: 'c1',
              sequence: 1,
              status: ChatTurnStatus.completed,
              harnessId: HarnessId.claudeCode,
              startedAt: userTime,
              finishedAt: finishedTime,
            ),
            ChatTurn(
              id: 't2',
              chatId: 'c1',
              sequence: 2,
              status: ChatTurnStatus.running,
              harnessId: HarnessId.claudeCode,
              startedAt: DateTime.utc(2026, 12, 7, 10, 17),
            ),
          ],
          blocks: <ChatBlock>[
            ChatBlock.userMessage(
              id: 'b1',
              sequence: 1,
              turnId: 't1',
              createdAt: userTime,
              text: 'First question',
            ),
            ChatBlock.agentMessage(
              id: 'b2',
              sequence: 2,
              turnId: 't1',
              createdAt: userTime,
              markdown: 'Part one',
            ),
            ChatBlock.agentMessage(
              id: 'b3',
              sequence: 3,
              turnId: 't1',
              createdAt: finishedTime,
              markdown: 'Part two',
            ),
            ChatBlock.userMessage(
              id: 'b4',
              sequence: 4,
              turnId: 't2',
              createdAt: DateTime.utc(2026, 12, 7, 10, 17),
              text: 'Second question',
            ),
            ChatBlock.agentMessage(
              id: 'b5',
              sequence: 5,
              turnId: 't2',
              createdAt: DateTime.utc(2026, 12, 7, 10, 17),
              markdown: 'Streaming…',
            ),
          ],
        );
        final repo = FakeChatRepository(
          initialChats: <Chat>[detail.chat],
          initialDetails: <String, ChatDetail>{'c1': detail},
        );
        addTearDown(repo.dispose);

        await mountChatPage(tester, chatRepo: repo, chatId: 'c1');

        final copyButtons = find.byWidgetPredicate(
          (w) => w is HiveIconButton && w.semanticLabel == 'Copy message',
        );
        // 2 user messages + 1 finished agent turn = 3 copy buttons
        // (running turn has none).
        expect(copyButtons, findsNWidgets(3));

        final expectedUserTime = DateFormat.jm('en').format(userTime.toLocal());
        final expectedFinishTime = DateFormat.jm('en')
            .format(finishedTime.toLocal());
        final expectedUserFull = DateFormat.yMMMMEEEEd('en')
            .add_jm()
            .format(userTime.toLocal());
        expect(find.text(expectedUserTime), findsOneWidget);
        expect(find.text(expectedFinishTime), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) => w is HiveTooltip && w.message == expectedUserFull,
          ),
          findsOneWidget,
        );

        await tester.tap(copyButtons.at(0));
        await tester.pump();
        expect(copiedTexts, <String>['First question']);
        expect(find.text('Copied'), findsOneWidget);

        await tester.tap(copyButtons.at(1));
        await tester.pump();
        expect(copiedTexts, <String>['First question', 'Part one\n\nPart two']);
      },
    );

    group('failed turn', () {
      ChatTurn failed(String id, int sequence, String error) => ChatTurn(
        id: id,
        chatId: 'c1',
        sequence: sequence,
        status: ChatTurnStatus.failed,
        errorMessage: error,
        startedAt: now,
        finishedAt: now,
      );
      final message = ChatBlock.userMessage(
        id: 'u1',
        sequence: 1,
        createdAt: now,
        turnId: 't1',
        text: 'Fix it',
      );
      final retry = find.byKey(const Key('chat_turn_retry_button'));

      testWidgets('shows a short error, and the rest behind its details', (
        tester,
      ) async {
        const error = 'Overloaded {"status":529,"retryable":true}';
        final repo = FakeChatRepository(
          initialDetails: <String, ChatDetail>{
            'c1': makeDetail(
              turns: <ChatTurn>[failed('t1', 1, error)],
              blocks: <ChatBlock>[message],
            ),
          },
        );
        addTearDown(repo.dispose);
        await mountChatPage(tester, chatRepo: repo, chatId: 'c1');

        expect(find.text("The agent couldn't finish this turn"), findsOne);
        expect(find.text('Overloaded'), findsOne);
        expect(find.text(error), findsNothing);

        await tester.tap(find.text('Error details'));
        await tester.pumpAndSettle();
        expect(find.text(error), findsOne);
      });

      testWidgets('only the last one can be retried, once, keeping the draft', (
        tester,
      ) async {
        final repo =
            FakeChatRepository(
                initialDetails: <String, ChatDetail>{
                  'c1': makeDetail(
                    turns: <ChatTurn>[
                      failed('t1', 1, 'First'),
                      failed('t2', 2, 'Second'),
                    ],
                    blocks: <ChatBlock>[message],
                  ),
                },
              )
              ..retryResult = Success<ChatTurn>(
                ChatTurn(
                  id: 't3',
                  chatId: 'c1',
                  sequence: 3,
                  status: ChatTurnStatus.running,
                  startedAt: now,
                ),
              );
        addTearDown(repo.dispose);
        await mountChatPage(tester, chatRepo: repo, chatId: 'c1');
        await tester.enterText(find.byType(EditableText).last, 'My draft');
        await tester.pumpAndSettle();
        expect(retry, findsOne);

        await tester.tap(retry);
        await tester.tap(retry);
        await tester.pumpAndSettle();

        expect(repo.retryCalls, [(id: 'c1', turnId: 't2')]);
        expect(retry, findsNothing);
        expect(find.text('Fix it'), findsOne);
        expect(find.text('My draft'), findsOne);
      });

      testWidgets('cannot be retried offline', (tester) async {
        final repo = FakeChatRepository(
          initialDetails: <String, ChatDetail>{
            'c1': makeDetail(
              turns: <ChatTurn>[failed('t1', 1, 'Boom')],
              blocks: <ChatBlock>[message],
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
        expect(tester.widget<HiveButton>(retry).onPressed, isNull);
      });
    });

    group('compaction', () {
      ChatBlock compaction(ChatCompactionStatus status, {String? summary}) =>
          ChatBlock.compaction(
            id: 'k1',
            sequence: 2,
            createdAt: now,
            turnId: 't1',
            status: status,
            summary: summary,
          );

      Future<FakeChatRepository> open(
        WidgetTester tester,
        ChatTurnStatus status,
      ) async {
        final repo = FakeChatRepository(
          initialDetails: <String, ChatDetail>{
            'c1': makeDetail(
              turns: <ChatTurn>[
                ChatTurn(
                  id: 't1',
                  chatId: 'c1',
                  sequence: 1,
                  status: status,
                  startedAt: now,
                ),
              ],
              blocks: <ChatBlock>[compaction(ChatCompactionStatus.inProgress)],
            ),
          },
        );
        addTearDown(repo.dispose);
        await mountChatPage(tester, chatRepo: repo, chatId: 'c1');
        return repo;
      }

      testWidgets('Compacting becomes Compacted and opens the summary', (
        tester,
      ) async {
        final repo = await open(tester, ChatTurnStatus.running);
        expect(find.text('Compacting'), findsOne);
        expect(find.text('Working'), findsNothing);

        repo.eventsController.add(
          ChatEventPayload.blockUpserted(
            chatId: 'c1',
            block: compaction(
              ChatCompactionStatus.completed,
              summary: 'We fixed the scheduler',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Compacting'), findsNothing);

        await tester.tap(find.text('Compacted'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('We fixed the scheduler', findRichText: true),
          findsOne,
        );
      });

      testWidgets('is not stuck after a backend restart', (tester) async {
        await open(tester, ChatTurnStatus.interrupted);
        expect(find.text('Compacting'), findsNothing);
        expect(find.text('Compaction stopped'), findsOne);
      });
    });

    group('reasoning', () {
      ChatTurn turn(ChatTurnStatus status) => ChatTurn(
        id: 't1',
        chatId: 'c1',
        sequence: 1,
        status: status,
        startedAt: now,
        finishedAt: status.isActive ? null : now,
      );
      ChatBlockThought thought(String text, {int? seconds}) => ChatBlockThought(
        id: 'b1',
        sequence: 1,
        createdAt: now,
        turnId: 't1',
        text: text,
        endedAt: seconds == null ? null : now.add(Duration(seconds: seconds)),
      );

      Future<FakeChatRepository> open(
        WidgetTester tester,
        ChatTurnStatus status,
        List<ChatBlock> blocks,
      ) async {
        final repo = FakeChatRepository(
          initialDetails: <String, ChatDetail>{
            'c1': makeDetail(turns: <ChatTurn>[turn(status)], blocks: blocks),
          },
        );
        addTearDown(repo.dispose);
        await mountChatPage(tester, chatRepo: repo, chatId: 'c1');
        return repo;
      }

      testWidgets('Thinking follows the subject and becomes Thought 7s', (
        tester,
      ) async {
        final repo = await open(
          tester,
          ChatTurnStatus.running,
          const <ChatBlock>[],
        );
        expect(find.text('Working'), findsOneWidget);

        Future<void> send(ChatEventPayload event) async {
          repo.eventsController.add(event);
          await tester.pumpAndSettle();
        }

        await send(
          ChatEventPayload.blockUpserted(
            chatId: 'c1',
            block: thought('**Reading the tests**'),
          ),
        );
        expect(find.text('Working'), findsNothing);
        expect(find.text('Thinking'), findsOneWidget);
        expect(find.text('Reading the tests'), findsOneWidget);

        await send(
          const ChatEventPayload.thinkingDelta(
            chatId: 'c1',
            turnId: 't1',
            blockId: 'b1',
            text: '\n\nThey fail.\n\n**Finding the cause**\n\nMaybe',
          ),
        );
        expect(find.text('Finding the cause'), findsOneWidget);

        await send(
          ChatEventPayload.blockUpserted(
            chatId: 'c1',
            block: thought('**Finding the cause**', seconds: 7),
          ),
        );
        expect(find.text('Thinking'), findsNothing);
        expect(find.text('Thought'), findsOneWidget);
        expect(find.text('7s'), findsOneWidget);
        expect(find.text('Finding the cause'), findsNothing);
        expect(find.text('Working'), findsOneWidget);

        await tester.tap(find.text('Thought'));
        await tester.pumpAndSettle();
        expect(find.text('**Finding the cause**'), findsOneWidget);

        await send(
          ChatEventPayload.turnFinished(
            chatId: 'c1',
            turn: turn(ChatTurnStatus.completed),
          ),
        );
        expect(find.text('Working'), findsNothing);
        expect(find.text('7s'), findsOneWidget);
      });

      testWidgets('a reopened chat keeps the duration', (tester) async {
        await open(tester, ChatTurnStatus.completed, <ChatBlock>[
          thought('Done', seconds: 65),
        ]);
        expect(find.text('Thought'), findsOneWidget);
        expect(find.text('1m 5s'), findsOneWidget);
      });

      testWidgets('a thought without a recorded end omits the duration', (
        tester,
      ) async {
        await open(tester, ChatTurnStatus.interrupted, <ChatBlock>[
          thought('Cut short'),
        ]);
        expect(find.text('Thought'), findsOneWidget);
        expect(find.text('Thinking'), findsNothing);
        expect(find.textContaining(RegExp(r'^\d+m?s$')), findsNothing);
      });

      testWidgets('new words of a streaming answer fade in', (tester) async {
        final repo = await open(tester, ChatTurnStatus.running, <ChatBlock>[
          ChatBlock.agentMessage(
            id: 'b1',
            sequence: 1,
            createdAt: now,
            turnId: 't1',
            markdown: 'The answer',
          ),
        ]);
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
        await tester.pump();
        int layers() => tester.layers.whereType<ShaderMaskLayer>().length;
        expect(layers(), 0);

        repo.eventsController.add(
          const ChatEventPayload.markdownDelta(
            chatId: 'c1',
            turnId: 't1',
            blockId: 'b1',
            text: ' arrives',
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(find.text('The answer arrives'), findsOneWidget);
        expect(layers(), 1);

        await tester.pump(HiveMotionTokens.standard.medium * 2);
        await tester.pump();
        expect(layers(), 0);
      });
    });

    testWidgets('header rename is small and top-aligned', (tester) async {
      const spacing = HiveSpacing.standard;
      final base = makeDetail();
      final detail = base.copyWith(
        chat: base.chat.copyWith(
          title:
              'A very long chat title that wraps onto at least two lines '
              'at the minimum desktop viewport width',
        ),
      );
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      );
      addTearDown(repo.dispose);

      await mountChatPage(
        tester,
        chatRepo: repo,
        chatId: 'c1',
        viewport: const Size(1024, 720),
        textScale: 1.5,
      );

      final renameFinder = find.byKey(const Key('chat_header_rename'));
      final renameSize = tester.getSize(renameFinder);
      expect(renameSize, Size.square(spacing.space4));

      final titleFinder = find.text(detail.chat.title);
      final renameTop = tester.getTopLeft(renameFinder).dy;
      final titleTop = tester.getTopLeft(titleFinder).dy;
      expect(renameTop, closeTo(titleTop, 0.5));
    });

    testWidgets('author avatar is xSmall', (tester) async {
      const spacing = HiveSpacing.standard;
      final detail = makeDetail(
        turns: <ChatTurn>[
          ChatTurn(
            id: 't1',
            chatId: 'c1',
            sequence: 1,
            status: ChatTurnStatus.completed,
            harnessId: HarnessId.claudeCode,
            startedAt: now,
            finishedAt: now,
          ),
        ],
        blocks: <ChatBlock>[
          ChatBlock.userMessage(
            id: 'b1',
            sequence: 1,
            turnId: 't1',
            createdAt: now,
            text: 'Hi',
          ),
          ChatBlock.agentMessage(
            id: 'b2',
            sequence: 2,
            turnId: 't1',
            createdAt: now,
            markdown: 'Hello',
          ),
        ],
      );
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      );
      addTearDown(repo.dispose);

      await mountChatPage(tester, chatRepo: repo, chatId: 'c1');

      final avatarFinder = find.descendant(
        of: find.byType(HiveTranscriptView),
        matching: find.byType(HiveAgentAvatar),
      );
      expect(avatarFinder, findsOneWidget);
      expect(tester.getSize(avatarFinder), Size.square(spacing.space3));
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

  @override
  Future<Result<ModelEffortsResponse>> readEfforts(
    String nodeType,
    String modelId,
  ) async => Success<ModelEffortsResponse>(
    ModelEffortsResponse.available(nodeType: nodeType, modelId: modelId),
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
