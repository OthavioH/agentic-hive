import 'dart:async';
import 'dart:convert';

import 'package:agentic_hive_frontend/core/attachments/attachment_input_source.dart';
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
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/pages/chat_page.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_attachment_input_source.dart';
import '../../support/fake_chat_repository.dart';
import '../../support/reduced_motion.dart';

void main() {
  final now = DateTime.utc(2026, 12, 7, 10);
  final pngBytes = Uint8List.fromList(<int>[
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    0x00,
    0x00,
    0x00,
    0x0D,
  ]);
  final txtBytes = Uint8List.fromList(utf8.encode('hello'));

  ChatDetail makeDetail({bool folderMissing = false}) => ChatDetail(
    chat: Chat(
      id: 'c1',
      title: 'Test chat',
      targetKind: ChatTargetKind.scratch,
      targetPath: '/tmp/c1',
      harnessId: HarnessId.claudeCode,
      fullPermissions: false,
      folderMissing: folderMissing,
      createdAt: now,
      updatedAt: now,
      lastUsedAt: now,
    ),
    turns: const <ChatTurn>[],
    blocks: const <ChatBlock>[],
    attachments: const <ChatAttachment>[],
  );

  Future<void> mountPage(
    WidgetTester tester, {
    required FakeChatRepository chatRepo,
    required FakeAttachmentInputSource inputSource,
    bool offline = false,
    String? chatId = 'c1',
  }) async {
    reduceMotion(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendClientProvider.overrideWithValue(
            _FakeBackendClient(offline: offline),
          ),
          chatRepositoryProvider.overrideWithValue(chatRepo),
          attachmentInputSourceProvider.overrideWithValue(inputSource),
          workspaceRepositoryProvider.overrideWithValue(_FakeWorkspaceRepo()),
          harnessRepositoryProvider.overrideWithValue(_FakeHarnessRepo()),
          modelCatalogRepositoryProvider.overrideWithValue(
            _FakeModelCatalogRepo(),
          ),
          agentRepositoryProvider.overrideWithValue(_FakeAgentRepo()),
        ],
        child: MaterialApp(
          theme: HiveTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: ChatPage(chatId: chatId)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('Chat composer attachments', () {
    testWidgets('picker adds chip, remove removes it, send sends & clears', (
      tester,
    ) async {
      final repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{'c1': makeDetail()},
      );
      final inputSource = FakeAttachmentInputSource()
        ..pickedFiles = <RunAttachmentCandidate>[
          RunAttachmentCandidate(
            fileName: 'note.txt',
            sizeBytes: txtBytes.length,
            bytes: txtBytes,
          ),
        ];
      addTearDown(repo.dispose);
      addTearDown(inputSource.dispose);

      await mountPage(tester, chatRepo: repo, inputSource: inputSource);

      // Initially send is disabled.
      final sendFinder = find.byWidgetPredicate(
        (w) => w is HiveIconButton && w.semanticLabel == 'Send',
      );
      expect(tester.widget<HiveIconButton>(sendFinder).onPressed, isNull);

      // Tap attach -> adds chip and enables attachment-only send.
      await tester.tap(find.byKey(const Key('chat_attach_button')));
      await tester.pumpAndSettle();
      expect(find.text('note.txt'), findsOneWidget);
      expect(tester.widget<HiveIconButton>(sendFinder).onPressed, isNotNull);

      // Remove chip -> chip gone, send disabled again.
      await tester.tap(find.bySemanticsLabel('Remove note.txt'));
      await tester.pumpAndSettle();
      expect(find.text('note.txt'), findsNothing);
      expect(tester.widget<HiveIconButton>(sendFinder).onPressed, isNull);

      // Pick again and send without text.
      await tester.tap(find.byKey(const Key('chat_attach_button')));
      await tester.pumpAndSettle();
      await tester.tap(sendFinder);
      await tester.pumpAndSettle();

      expect(repo.sendCalls, hasLength(1));
      expect(repo.sendCalls.single.text, '');
      expect(repo.sendAttachmentsCalls.single, const <ChatAttachmentPayload>[
        ChatAttachmentPayload(
          fileName: 'note.txt',
          mimeType: 'text/plain',
          data: 'aGVsbG8=',
        ),
      ]);
      expect(find.text('note.txt'), findsNothing);
    });

    testWidgets('Ctrl+V pastes clipboard image as chip, else falls back', (
      tester,
    ) async {
      final repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{'c1': makeDetail()},
      );
      final inputSource = FakeAttachmentInputSource()
        ..clipboardImage = pngBytes;
      addTearDown(repo.dispose);
      addTearDown(inputSource.dispose);

      await mountPage(tester, chatRepo: repo, inputSource: inputSource);

      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('chat_composer_input')),
          matching: find.byType(TextField),
        ),
      );
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      // The image shows no name, only its accessible label.
      expect(find.bySemanticsLabel('Pasted image 1.png'), findsOneWidget);
      expect(find.text('Pasted image 1.png'), findsNothing);

      // Without clipboard image, Ctrl+V falls back to PasteTextIntent without
      // adding a chip.
      inputSource.clipboardImage = null;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.byType(HiveImageAttachmentCard), findsOneWidget);
    });

    testWidgets('sent attachments show previews and load each image once', (
      tester,
    ) async {
      const png =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwAD'
          'hgGAWjR9awAAAABJRU5ErkJggg==';
      ChatAttachment sent(String id, String mimeType) => ChatAttachment(
        id: id,
        chatId: 'c1',
        fileName: '$id.bin',
        mimeType: mimeType,
        sizeBytes: 1,
        kind: ChatAttachmentKind.document,
        createdAt: now,
        blockId: 'b1',
      );
      final repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{
          'c1': makeDetail().copyWith(
            blocks: <ChatBlock>[
              ChatBlock.userMessage(
                id: 'b1',
                sequence: 1,
                createdAt: now,
                text: 'See these',
              ),
            ],
            attachments: <ChatAttachment>[
              sent('picture', 'image/png'),
              sent('gone', 'image/png'),
              sent('clip', 'video/mp4'),
              sent('spec', 'application/pdf'),
            ],
          ),
        },
      )..attachmentBytes['picture'] = base64Decode(png);
      final inputSource = FakeAttachmentInputSource();
      addTearDown(repo.dispose);
      addTearDown(inputSource.dispose);
      addTearDown(imageCache.clear);
      await mountPage(tester, chatRepo: repo, inputSource: inputSource);
      await tester.runAsync(() => Future<void>.delayed(Durations.short4));
      await tester.pumpAndSettle();

      expect(find.byType(HiveImageAttachmentCard), findsNWidgets(2));
      expect(find.byType(HiveVideoAttachmentCard), findsOneWidget);
      expect(find.byType(HiveFileAttachmentCard), findsOneWidget);
      expect(find.text('picture.bin'), findsNothing);
      expect(find.text('clip.bin'), findsOneWidget);
      expect(find.text('spec.bin'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is HiveIcon && w.icon == HiveIcons.imageBroken,
        ),
        findsOneWidget,
      );
      expect(repo.getAttachmentCalls, <String>['picture', 'gone']);

      // A rebuild of the transcript fetches nothing again.
      repo.eventsController.add(
        ChatEventPayload.blockUpserted(
          chatId: 'c1',
          block: ChatBlock.agentMessage(
            id: 'b2',
            sequence: 2,
            createdAt: now,
            markdown: 'On it.',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('On it.', findRichText: true), findsOneWidget);
      expect(repo.getAttachmentCalls, <String>['picture', 'gone']);
    });

    testWidgets('Ctrl+V attaches copied files and reports a failed read', (
      tester,
    ) async {
      final repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{'c1': makeDetail()},
      );
      final inputSource = FakeAttachmentInputSource()
        ..clipboardFiles = <RunAttachmentCandidate>[
          for (final name in <String>['a.txt', 'b.txt'])
            RunAttachmentCandidate(
              fileName: name,
              sizeBytes: txtBytes.length,
              bytes: txtBytes,
            ),
        ];
      addTearDown(repo.dispose);
      addTearDown(inputSource.dispose);
      await mountPage(tester, chatRepo: repo, inputSource: inputSource);
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('chat_composer_input')),
          matching: find.byType(TextField),
        ),
      );
      await tester.pump();

      Future<void> paste() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
      }

      await paste();
      expect(find.text('a.txt'), findsOneWidget);
      expect(find.text('b.txt'), findsOneWidget);

      inputSource.clipboardFailure = const UnexpectedFailure('busy');
      await paste();
      expect(
        find.text("Couldn't read the clipboard. Copy it again and paste."),
        findsOneWidget,
      );
      expect(find.text('a.txt'), findsOneWidget);
    });

    testWidgets(
      'drop events show drop zone, add chips, and ignore when dialog is open',
      (tester) async {
        final repo = FakeChatRepository(
          initialDetails: <String, ChatDetail>{'c1': makeDetail()},
        );
        final inputSource = FakeAttachmentInputSource();
        addTearDown(repo.dispose);
        addTearDown(inputSource.dispose);

        await mountPage(tester, chatRepo: repo, inputSource: inputSource);

        inputSource.emit(AttachmentDragEntered());
        await tester.pump();
        expect(find.text('Drop files to attach'), findsOneWidget);

        inputSource.emit(
          AttachmentFilesDropped(<RunAttachmentCandidate>[
            RunAttachmentCandidate(
              fileName: 'shot.png',
              sizeBytes: pngBytes.length,
              bytes: pngBytes,
            ),
          ]),
        );
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('shot.png'), findsOneWidget);

        // Push a modal dialog on top; drop events should be ignored.
        showDialog<void>(
          context: tester.element(find.byType(ChatPage)),
          builder: (_) => const AlertDialog(title: Text('Modal')),
        );
        await tester.pumpAndSettle();

        inputSource.emit(
          AttachmentFilesDropped(<RunAttachmentCandidate>[
            RunAttachmentCandidate(
              fileName: 'ignored.txt',
              sizeBytes: txtBytes.length,
              bytes: txtBytes,
            ),
          ]),
        );
        await tester.pumpAndSettle();
        expect(find.text('ignored.txt'), findsNothing);
      },
    );

    testWidgets(
      'accepts any file type, shows ADR 0050 error banners, sends disk files '
      'as path, and disables attach offline',
      (tester) async {
        final repo = FakeChatRepository(
          initialDetails: <String, ChatDetail>{'c1': makeDetail()},
        );
        final inputSource = FakeAttachmentInputSource();
        addTearDown(repo.dispose);
        addTearDown(inputSource.dispose);

        await mountPage(tester, chatRepo: repo, inputSource: inputSource);

        // unreadable
        inputSource.emit(
          AttachmentFilesDropped(const <RunAttachmentCandidate>[
            RunAttachmentCandidate(
              fileName: 'missing.png',
              sizeBytes: 0,
              bytes: null,
            ),
          ]),
        );
        await tester.pumpAndSettle();
        expect(find.text("Couldn't read the selected file."), findsOneWidget);

        // tooLarge (11 MiB text)
        final over10 = Uint8List(11 * 1024 * 1024)
          ..fillRange(0, 11 * 1024 * 1024, 0x61);
        inputSource.emit(
          AttachmentFilesDropped(<RunAttachmentCandidate>[
            RunAttachmentCandidate(
              fileName: 'huge.txt',
              sizeBytes: over10.length,
              bytes: over10,
              path: '/tmp/huge.txt',
            ),
          ]),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Images, PDF and text files must be 10 MiB or smaller.'),
          findsOneWidget,
        );

        // otherTooLarge (101 MiB video)
        inputSource.emit(
          AttachmentFilesDropped(const <RunAttachmentCandidate>[
            RunAttachmentCandidate(
              fileName: 'huge.mp4',
              sizeBytes: 101 * 1024 * 1024,
              bytes: null,
              path: '/tmp/huge.mp4',
            ),
          ]),
        );
        await tester.pumpAndSettle();
        expect(find.text('Files must be 100 MiB or smaller.'), findsOneWidget);

        // Any binary file (invalid UTF-8) and 50 MiB video are accepted.
        inputSource.emit(
          AttachmentFilesDropped(<RunAttachmentCandidate>[
            RunAttachmentCandidate(
              fileName: 'data.bin',
              sizeBytes: 2,
              bytes: Uint8List.fromList(<int>[0xC3, 0x28]),
              path: '/tmp/data.bin',
            ),
            const RunAttachmentCandidate(
              fileName: 'clip.mp4',
              sizeBytes: 50 * 1024 * 1024,
              bytes: null,
              path: '/tmp/clip.mp4',
            ),
          ]),
        );
        await tester.pumpAndSettle();
        expect(find.text('data.bin'), findsOneWidget);
        expect(find.text('clip.mp4'), findsOneWidget);
        expect(find.byType(HiveVideoAttachmentCard), findsOneWidget);
        expect(find.byType(HiveFileAttachmentCard), findsOneWidget);

        // Send sends disk files by path (no base64 data).
        final sendFinder = find.byWidgetPredicate(
          (w) => w is HiveIconButton && w.semanticLabel == 'Send',
        );
        await tester.tap(sendFinder);
        await tester.pumpAndSettle();
        expect(repo.sendAttachmentsCalls.single, const <ChatAttachmentPayload>[
          ChatAttachmentPayload(fileName: 'data.bin', path: '/tmp/data.bin'),
          ChatAttachmentPayload(fileName: 'clip.mp4', path: '/tmp/clip.mp4'),
        ]);

        // Finish the fake turn so the composer returns from Stop to Send.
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

        // limits (11th file)
        inputSource.emit(
          AttachmentFilesDropped(<RunAttachmentCandidate>[
            for (var i = 0; i < 11; i++)
              RunAttachmentCandidate(
                fileName: '$i.txt',
                sizeBytes: txtBytes.length,
                bytes: txtBytes,
              ),
          ]),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Up to 10 attachments per message '
            '(25 MiB total for images, PDF and text).',
          ),
          findsOneWidget,
        );

        // Backend validation error is displayed clearly.
        repo.sendResult = const FailureResult<ChatTurn>(
          BackendFailure(
            'Attachment 1 exceeds the 10 MiB limit for images, PDF and text '
            'files.',
            code: ApiErrorCode.badRequest,
            statusCode: 400,
          ),
        );
        await tester.tap(sendFinder);
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Attachment 1 exceeds the 10 MiB limit for images, PDF and text '
            'files.',
          ),
          findsOneWidget,
        );

        // Offline disables attach button (fresh ProviderScope).
        await tester.pumpWidget(const SizedBox.shrink());
        await mountPage(
          tester,
          chatRepo: repo,
          inputSource: inputSource,
          offline: true,
        );
        final attachButton = tester.widget<HiveIconButton>(
          find.byKey(const Key('chat_attach_button')),
        );
        expect(attachButton.onPressed, isNull);
      },
    );

    testWidgets('Enter on focused Model chip opens menu and does not send', (
      tester,
    ) async {
      final repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{'c1': makeDetail()},
      );
      final inputSource = FakeAttachmentInputSource();
      addTearDown(repo.dispose);
      addTearDown(inputSource.dispose);

      await mountPage(tester, chatRepo: repo, inputSource: inputSource);

      final inputFinder = find.descendant(
        of: find.byKey(const Key('chat_composer_input')),
        matching: find.byType(TextField),
      );
      await tester.enterText(inputFinder, 'Draft text');
      await tester.pump();

      final modelChip = tester.widget<HiveToolChip>(
        find.byKey(const Key('chat_model_chip')),
      );
      modelChip.focusNode!.requestFocus();
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(find.text('MODEL'), findsOneWidget);
      expect(repo.sendCalls, isEmpty);
    });

    testWidgets('Escape closes submenu first, then menu, and refocuses chip', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{'c1': makeDetail()},
      );
      final inputSource = FakeAttachmentInputSource();
      addTearDown(repo.dispose);
      addTearDown(inputSource.dispose);

      await mountPage(tester, chatRepo: repo, inputSource: inputSource);

      final modelChipFinder = find.byKey(const Key('chat_model_chip'));
      await tester.tap(modelChipFinder);
      await tester.pumpAndSettle();
      expect(find.text('MODEL'), findsOneWidget);

      await tester.tap(find.text('Model'));
      await tester.pumpAndSettle();
      expect(find.text('Search models'), findsOneWidget);
      await tester.tap(find.byType(TextField).last);
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Search models'), findsNothing);
      expect(find.text('MODEL'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('MODEL'), findsNothing);
      expect(
        tester.widget<HiveToolChip>(modelChipFinder).focusNode!.hasFocus,
        isTrue,
      );
    });

    testWidgets(
      'focus traversal order is attachment remove -> input -> Attach -> '
      'Model -> Effort -> Agent -> Workspace -> Send',
      (tester) async {
        final repo = FakeChatRepository();
        final inputSource = FakeAttachmentInputSource()
          ..pickedFiles = <RunAttachmentCandidate>[
            RunAttachmentCandidate(
              fileName: 'note.txt',
              sizeBytes: txtBytes.length,
              bytes: txtBytes,
            ),
          ];
        addTearDown(repo.dispose);
        addTearDown(inputSource.dispose);

        await mountPage(
          tester,
          chatRepo: repo,
          inputSource: inputSource,
          chatId: null,
        );

        await tester.tap(find.byKey(const Key('chat_attach_button')));
        await tester.pumpAndSettle();

        final inputFinder = find.descendant(
          of: find.byKey(const Key('chat_composer_input')),
          matching: find.byType(TextField),
        );
        await tester.tap(inputFinder);
        await tester.pump();

        FocusNode? focusedNode() => FocusManager.instance.primaryFocus;

        // Input -> attachment remove button above it, and back
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        expect(
          find.ancestor(
            of: find.byElementPredicate(
              (e) => e.widget == focusedNode()?.context?.widget,
            ),
            matching: find.bySemanticsLabel('Remove note.txt'),
          ),
          findsWidgets,
        );

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);

        // -> Attach chip
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(
          find.ancestor(
            of: find.byElementPredicate(
              (e) => e.widget == focusedNode()?.context?.widget,
            ),
            matching: find.byKey(const Key('chat_attach_button')),
          ),
          findsWidgets,
        );

        // -> Model chip
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(
          tester
              .widget<HiveToolChip>(find.byKey(const Key('chat_model_chip')))
              .focusNode!
              .hasFocus,
          isTrue,
        );

        // -> Effort and Agent buttons
        for (final key in const <String>[
          'chat_effort_chip',
          'chat_agent_chip',
        ]) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          expect(
            tester
                .widget<HiveToolChip>(find.byKey(Key(key)))
                .focusNode!
                .hasFocus,
            isTrue,
          );
        }

        // -> Send button
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(
          find.ancestor(
            of: find.byElementPredicate(
              (e) => e.widget == focusedNode()?.context?.widget,
            ),
            matching: find.byWidgetPredicate(
              (w) => w is HiveIconButton && w.semanticLabel == 'Send',
            ),
          ),
          findsWidgets,
        );

        // -> Workspace button below the composer
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(
          tester
              .widget<HiveWorkspaceButton>(
                find.byKey(const Key('chat_workspace_chip')),
              )
              .focusNode!
              .hasFocus,
          isTrue,
        );
      },
    );

    testWidgets('1.5x text at 1024x720 keeps toolbar on one row and meets a11y '
        'guidelines', (tester) async {
      tester.view.physicalSize = const Size(1024, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = FakeChatRepository();
      final inputSource = FakeAttachmentInputSource();
      addTearDown(repo.dispose);
      addTearDown(inputSource.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            backendClientProvider.overrideWithValue(
              const _FakeBackendClient(offline: false),
            ),
            chatRepositoryProvider.overrideWithValue(repo),
            attachmentInputSourceProvider.overrideWithValue(inputSource),
            workspaceRepositoryProvider.overrideWithValue(_FakeWorkspaceRepo()),
            harnessRepositoryProvider.overrideWithValue(_FakeHarnessRepo()),
            modelCatalogRepositoryProvider.overrideWithValue(
              _FakeModelCatalogRepo(),
            ),
            agentRepositoryProvider.overrideWithValue(_FakeAgentRepo()),
          ],
          child: MaterialApp(
            theme: HiveTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: const Scaffold(body: ChatPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final attachY = tester
          .getCenter(find.byKey(const Key('chat_attach_button')))
          .dy;
      final modelY = tester
          .getCenter(find.byKey(const Key('chat_model_chip')))
          .dy;
      final wsTop = tester
          .getTopLeft(find.byKey(const Key('chat_workspace_chip')))
          .dy;
      final attachBottom = tester
          .getBottomLeft(find.byKey(const Key('chat_attach_button')))
          .dy;
      expect((attachY - modelY).abs(), lessThan(1.0));
      expect(wsTop, greaterThan(attachBottom));

      final handle = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('IME composing plus Enter does not send', (tester) async {
      final repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{'c1': makeDetail()},
      );
      final inputSource = FakeAttachmentInputSource();
      addTearDown(repo.dispose);
      addTearDown(inputSource.dispose);

      await mountPage(tester, chatRepo: repo, inputSource: inputSource);

      final textField = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const Key('chat_composer_input')),
          matching: find.byType(TextField),
        ),
      );
      textField.controller!.value = const TextEditingValue(
        text: 'nihao',
        selection: TextSelection.collapsed(offset: 5),
        composing: TextRange(start: 0, end: 5),
      );
      textField.focusNode!.requestFocus();
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(repo.sendCalls, isEmpty);
    });
  });
}

final class _FakeBackendClient implements BackendClient {
  const new({required this.offline});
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

final class _FakeWorkspaceRepo implements WorkspaceRepository {
  @override
  Future<Result<List<Workspace>>> listWorkspaces() async =>
      const Success<List<Workspace>>(<Workspace>[]);

  @override
  Future<Result<List<Worktree>>> listWorktrees(String workspaceId) async =>
      const Success<List<Worktree>>(<Worktree>[]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeHarnessRepo implements HarnessRepository {
  @override
  Future<Result<List<HarnessInfo>>> getHarnesses() async =>
      Success<List<HarnessInfo>>(<HarnessInfo>[
        HarnessInfo(
          id: HarnessId.claudeCode,
          displayName: 'Claude Code',
          status: HarnessStatus.ready,
          adapterStatus: HarnessAdapterStatus.acpInUse,
          checkedAt: DateTime.utc(2026, 12, 7),
        ),
      ]);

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
        models: <CatalogModel>[],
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
  @override
  Future<Result<List<AgentSummary>>> listAgents({
    DefinitionScope? scope,
  }) async => const Success<List<AgentSummary>>(<AgentSummary>[]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
