@Tags(<String>['skip_very_good_optimization'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:agentic_hive_frontend/core/backend/backend_client.dart';
import 'package:agentic_hive_frontend/core/backend/backend_client_provider.dart';
import 'package:agentic_hive_frontend/core/backend/backend_web_socket_session.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/core/shell/side_rail_expanded_store.dart';
import 'package:agentic_hive_frontend/core/shell/side_rail_pin_store.dart';
import 'package:agentic_hive_frontend/data/agents/agent_providers.dart';
import 'package:agentic_hive_frontend/data/chats/chat_providers.dart';
import 'package:agentic_hive_frontend/data/harnesses/harness_repository_impl.dart';
import 'package:agentic_hive_frontend/data/harnesses/model_catalog_repository_impl.dart';
import 'package:agentic_hive_frontend/data/pauses/pause_providers.dart';
import 'package:agentic_hive_frontend/data/runs/run_providers.dart';
import 'package:agentic_hive_frontend/data/settings/settings_repository_impl.dart';
import 'package:agentic_hive_frontend/data/skills/file_outdated_banner_store.dart';
import 'package:agentic_hive_frontend/data/skills/skill_notice_repository_impl.dart';
import 'package:agentic_hive_frontend/data/workflows/workflow_providers.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_providers.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_tree_changes_providers.dart';
import 'package:agentic_hive_frontend/domain/agents/agent_repository.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_attachment_drafts.dart';
import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_frontend/domain/harnesses/model_catalog_repository.dart';
import 'package:agentic_hive_frontend/domain/pauses/pause_event.dart';
import 'package:agentic_hive_frontend/domain/pauses/pause_repository.dart';
import 'package:agentic_hive_frontend/domain/runs/run_repository.dart';
import 'package:agentic_hive_frontend/domain/settings/settings_repository.dart';
import 'package:agentic_hive_frontend/domain/workflows/workflow_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_selection_store.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_tree_changes_source.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_composer_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/pages/chat_page.dart';
import 'package:agentic_hive_frontend/presentation/runs/controllers/run_detail_controller.dart';
import 'package:agentic_hive_frontend/presentation/runs/widgets/run_output_panel.dart';
import 'package:agentic_hive_frontend/presentation/shell/widgets/app_shell.dart';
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
import '../../support/reduced_motion.dart';
import '../skills/memory_outdated_banner_store.dart';
import '../skills/scripted_skill_notice_repository.dart';

const String _captureDir = String.fromEnvironment('HIVE_CAPTURE_DIR');
const ValueKey<String> _boundaryKey = ValueKey<String>('chat_gallery_boundary');
final DateTime _now = DateTime.utc(2026, 12, 7, 10);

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

/// A small login form mockup.
final Uint8List _mockupPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAJAAAABgAgMAAACPuhMyAAAADFBMVEX29/cfJiLG707IzcpU'
  '1JBVAAAAQ0lEQVR42mMMZSAMmBhGFY0qGgWDEjAimOh5+fWB0ZQ5CsgF/7GAA6PF4WgaH01P'
  'o+lpWNWcq7BIXmsYTSqjyXfIAwA9nC4XMZP9/wAAAABJRU5ErkJggg==',
);

ChatAttachmentDraft _draft(String fileName, String mimeType) =>
    ChatAttachmentDraft(
      fileName: fileName,
      mimeType: mimeType,
      bytes: _mockupPng,
    );

Future<void> _capture(WidgetTester tester, String fileName) async {
  if (_captureDir.isEmpty) return;
  // Images decode outside the fake clock.
  await tester.runAsync(() async {
    for (final image in find.byType(Image).evaluate()) {
      await precacheImage(
        (image.widget as Image).image,
        image,
        onError: (_, _) {},
      );
    }
  });
  await tester.pump();
  Directory(_captureDir).createSync(recursive: true);
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_boundaryKey),
  );
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  });
  File(p.join(_captureDir, '$fileName.png')).writeAsBytesSync(bytes!);
}

void main() {
  setUpAll(_loadFonts);

  final viewports =
      <({String label, Size size, double textScale, String theme})>[
        (
          label: '1280x800_dark',
          size: const Size(1280, 800),
          textScale: 1.0,
          theme: 'dark',
        ),
        (
          label: '1280x800_light',
          size: const Size(1280, 800),
          textScale: 1.0,
          theme: 'light',
        ),
        (
          label: '1600x960_dark',
          size: const Size(1600, 960),
          textScale: 1.0,
          theme: 'dark',
        ),
        (
          label: '1600x960_light',
          size: const Size(1600, 960),
          textScale: 1.0,
          theme: 'light',
        ),
        (
          label: '1024x720_dark',
          size: const Size(1024, 720),
          textScale: 1.0,
          theme: 'dark',
        ),
        (
          label: '1024x720_light',
          size: const Size(1024, 720),
          textScale: 1.0,
          theme: 'light',
        ),
        (
          label: '1024x720_large-text_dark',
          size: const Size(1024, 720),
          textScale: 1.5,
          theme: 'dark',
        ),
      ];

  Chat makeChat(
    String id, {
    required String title,
    String? workspaceId = 'ws-1',
    ChatTurnStatus? status,
    bool folderMissing = false,
  }) {
    return Chat(
      id: id,
      title: title,
      workspaceId: workspaceId,
      targetKind: workspaceId == null
          ? ChatTargetKind.scratch
          : ChatTargetKind.primaryCheckout,
      targetPath: '/tmp/$id',
      harnessId: HarnessId.claudeCode,
      fullPermissions: false,
      latestTurnStatus: status,
      folderMissing: folderMissing,
      createdAt: _now,
      updatedAt: _now,
      lastUsedAt: _now,
    );
  }

  Future<ProviderContainer> mountWidget(
    WidgetTester tester, {
    required FakeChatRepository chatRepo,
    required Size size,
    required double textScale,
    required ThemeData theme,
    required Widget child,
  }) async {
    tester.view.physicalSize = size;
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
          sideRailExpandedStoreProvider.overrideWithValue(_FakeExpandedStore()),
          sideRailPinStoreProvider.overrideWithValue(_FakePinStore()),
          workspaceRepositoryProvider.overrideWithValue(
            _FakeWorkspaceRepo(<Workspace>[
              Workspace(
                id: 'ws-1',
                name: 'Agentic Hive',
                rootPath: '/tmp/hive',
                isGit: true,
                createdAt: _now,
                updatedAt: _now,
              ),
            ]),
          ),
          workspaceSelectionStoreProvider.overrideWithValue(
            _FakeSelectionStore(),
          ),
          runRepositoryProvider.overrideWithValue(_FakeRunRepo()),
          pauseRepositoryProvider.overrideWithValue(_FakePauseRepo()),
          workflowRepositoryProvider.overrideWithValue(_FakeWorkflowRepo()),
          settingsRepositoryProvider.overrideWithValue(_FakeSettingsRepo()),
          workspaceTreeChangesSourceProvider.overrideWithValue(
            _NoChangesSource(),
          ),
          harnessRepositoryProvider.overrideWithValue(
            _FakeHarnessRepo(<HarnessInfo>[
              HarnessInfo(
                id: HarnessId.claudeCode,
                displayName: 'Claude Code',
                status: HarnessStatus.ready,
                checkedAt: _now,
                adapterStatus: HarnessAdapterStatus.acpInUse,
              ),
              HarnessInfo(
                id: HarnessId.codex,
                displayName: 'Codex',
                status: HarnessStatus.ready,
                checkedAt: _now,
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
                updatedAt: _now,
              ),
            ]),
          ),
          skillNoticeRepositoryProvider.overrideWithValue(
            ScriptedSkillNoticeRepository(),
          ),
          outdatedBannerStoreProvider.overrideWithValue(
            MemoryOutdatedBannerStore(),
          ),
        ],
        child: RepaintBoundary(
          key: _boundaryKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, inner) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: inner!,
            ),
            home: child is Scaffold ? child : Scaffold(body: child),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(HiveMotionTokens.standard.short);
    await tester.pump(HiveMotionTokens.standard.short);
    return ProviderScope.containerOf(tester.element(find.byKey(_boundaryKey)));
  }

  for (final vp in viewports) {
    final theme = vp.theme == 'light' ? HiveTheme.light() : HiveTheme.dark();

    testWidgets('gallery ${vp.label}', (tester) async {
      // Group 1a: Side nav populated
      final c1Chat = makeChat(
        'c1',
        title:
            'Implement chat screen wireframe with long title for '
            'ellipsis check',
        status: ChatTurnStatus.running,
      );
      final g1Repo = FakeChatRepository(
        initialChats: <Chat>[
          c1Chat,
          makeChat(
            'c2',
            title: 'Review PR #512',
            status: ChatTurnStatus.waiting,
          ),
          makeChat(
            'c3',
            title: 'Fix test flake',
            status: ChatTurnStatus.interrupted,
          ),
        ],
        initialDetails: <String, ChatDetail>{
          'c1': ChatDetail(
            chat: c1Chat,
            turns: const <ChatTurn>[],
            blocks: const <ChatBlock>[],
            attachments: const <ChatAttachment>[],
          ),
        },
      );
      addTearDown(g1Repo.dispose);
      await mountWidget(
        tester,
        chatRepo: g1Repo,
        size: vp.size,
        textScale: vp.textScale,
        theme: theme,
        child: const AppShell(
          location: '/chats/c1',
          child: ChatPage(chatId: 'c1'),
        ),
      );
      await _capture(tester, 'g1_side_nav_populated_${vp.label}');

      // Group 1b: Side nav empty
      final g1EmptyRepo = FakeChatRepository();
      addTearDown(g1EmptyRepo.dispose);
      await mountWidget(
        tester,
        chatRepo: g1EmptyRepo,
        size: vp.size,
        textScale: vp.textScale,
        theme: theme,
        child: const AppShell(location: '/chats/new', child: ChatPage()),
      );
      await _capture(tester, 'g1_side_nav_empty_${vp.label}');

      // Group 2: New Chat welcome
      await mountWidget(
        tester,
        chatRepo: g1EmptyRepo,
        size: vp.size,
        textScale: vp.textScale,
        theme: theme,
        child: const ChatPage(),
      );
      await _capture(tester, 'g2_new_chat_welcome_${vp.label}');

      // Group 3: Active history
      final historyDetail = ChatDetail(
        chat: makeChat('c3', title: 'Active history chat'),
        turns: <ChatTurn>[
          ChatTurn(
            id: 't1',
            chatId: 'c3',
            sequence: 1,
            status: ChatTurnStatus.completed,
            startedAt: _now,
            finishedAt: _now,
          ),
        ],
        blocks: <ChatBlock>[
          ChatBlock.userMessage(
            id: 'b1',
            sequence: 1,
            createdAt: _now,
            turnId: 't1',
            text: 'Update `app.dart` and summarize.',
          ),
          ChatBlock.thought(
            id: 'b2',
            sequence: 2,
            createdAt: _now,
            turnId: 't1',
            text: 'Checking existing routes first.',
          ),
          ChatBlock.toolCall(
            id: 'b3',
            sequence: 3,
            createdAt: _now,
            turnId: 't1',
            toolCallId: 'tc-1',
            title: 'Edit lib/app.dart',
            kind: 'edit',
            status: 'completed',
            paths: const <String>['lib/app.dart'],
            diffs: const <ChatFileDiff>[
              ChatFileDiff(
                path: 'lib/app.dart',
                oldText: 'oldLine();',
                newText: 'newLine();',
              ),
            ],
          ),
          ChatBlock.plan(
            id: 'b4',
            sequence: 4,
            createdAt: _now,
            turnId: 't1',
            items: const <ChatPlanItem>[
              ChatPlanItem(
                content: 'Update route',
                status: ChatPlanItemStatus.completed,
              ),
              ChatPlanItem(
                content: 'Verify tests',
                status: ChatPlanItemStatus.inProgress,
              ),
            ],
          ),
          ChatBlock.agentMessage(
            id: 'b5',
            sequence: 5,
            createdAt: _now,
            turnId: 't1',
            markdown:
                '| File | Status |\n|---|---|\n| `app.dart` | Updated |'
                '\n\n```dart\nprint("ok");\n```',
          ),
          ChatBlock.editedFiles(
            id: 'b6',
            sequence: 6,
            createdAt: _now,
            turnId: 't1',
            paths: const <String>['lib/app.dart'],
          ),
          ChatBlock.divider(
            id: 'b7',
            sequence: 7,
            createdAt: _now,
            turnId: 't1',
            kind: ChatDividerKind.harnessChanged,
            label: 'Claude Code',
          ),
          ChatBlock.divider(
            id: 'b8',
            sequence: 8,
            createdAt: _now,
            turnId: 't1',
            kind: ChatDividerKind.sessionRestored,
          ),
        ],
        attachments: const <ChatAttachment>[],
      );
      final g3Repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{'c3': historyDetail},
      );
      addTearDown(g3Repo.dispose);
      await mountWidget(
        tester,
        chatRepo: g3Repo,
        size: vp.size,
        textScale: vp.textScale,
        theme: theme,
        child: const ChatPage(chatId: 'c3'),
      );
      await _capture(tester, 'g3_active_history_${vp.label}');

      // Group 4: Running turn
      final runningDetail = ChatDetail(
        chat: makeChat(
          'c4',
          title: 'Running turn',
          status: ChatTurnStatus.running,
        ),
        turns: <ChatTurn>[
          ChatTurn(
            id: 't1',
            chatId: 'c4',
            sequence: 1,
            status: ChatTurnStatus.running,
            startedAt: _now,
          ),
        ],
        blocks: <ChatBlock>[
          ChatBlock.userMessage(
            id: 'b1',
            sequence: 1,
            createdAt: _now,
            turnId: 't1',
            text: 'Stream response',
          ),
          ChatBlock.agentMessage(
            id: 'b2',
            sequence: 2,
            createdAt: _now,
            turnId: 't1',
            markdown: 'Streaming tokens from harness...',
          ),
        ],
        attachments: const <ChatAttachment>[],
      );
      final g4Repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{'c4': runningDetail},
      );
      addTearDown(g4Repo.dispose);
      await mountWidget(
        tester,
        chatRepo: g4Repo,
        size: vp.size,
        textScale: vp.textScale,
        theme: theme,
        child: const ChatPage(chatId: 'c4'),
      );
      await _capture(tester, 'g4_running_turn_${vp.label}');

      // Group 5: Permission + question cards
      g4Repo.eventsController.add(
        const ChatEventPayload.permissionRequested(
          chatId: 'c4',
          turnId: 't1',
          requestId: 'p1',
          toolTitle: 'Edit lib/routes/app_routes.dart',
          options: <ChatPermissionOption>[
            ChatPermissionOption(
              optionId: 'allow',
              name: 'Allow once',
              kind: 'allow_once',
            ),
            ChatPermissionOption(
              optionId: 'deny',
              name: 'Deny',
              kind: 'reject_once',
            ),
          ],
        ),
      );
      g4Repo.eventsController.add(
        const ChatEventPayload.questionRequested(
          chatId: 'c4',
          turnId: 't1',
          questionId: 'q1',
          questions: <Question>[
            Question(
              question: 'Which branch should we target?',
              suggestions: <String>['spec/496', 'master'],
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump(HiveMotionTokens.standard.short);
      await _capture(tester, 'g5_permission_and_question_${vp.label}');

      // Group 6: Attachment cards + drop zone active
      final g6Repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{
          'c6': ChatDetail(
            chat: makeChat('c6', title: 'Attachments'),
            turns: const <ChatTurn>[],
            blocks: const <ChatBlock>[],
            attachments: const <ChatAttachment>[],
          ),
        },
      );
      addTearDown(g6Repo.dispose);
      final c6Container = await mountWidget(
        tester,
        chatRepo: g6Repo,
        size: vp.size,
        textScale: vp.textScale,
        theme: theme,
        child: const ChatPage(chatId: 'c6'),
      );
      c6Container.read(chatComposerControllerProvider('c6').notifier)
        ..setAttachments(<ChatAttachmentDraft>[
          _draft('wireframe.png', 'image/png'),
          _draft('architecture-spec.pdf', 'application/pdf'),
          _draft(
            'very_long_attachment_filename_that_should_truncate_cleanly'
                '_in_card.txt',
            'text/plain',
          ),
        ])
        ..setDropActive(true);
      await tester.pump();
      await _capture(tester, 'g6_attachments_drop_zone_${vp.label}');

      // Group 7: Harness error + Retry, and folder-gone banner
      final g7Repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{
          'c7': ChatDetail(
            chat: makeChat('c7', title: 'Folder missing', folderMissing: true),
            turns: <ChatTurn>[
              ChatTurn(
                id: 't1',
                chatId: 'c7',
                sequence: 1,
                status: ChatTurnStatus.failed,
                errorMessage: 'Harness exited with error.',
                startedAt: _now,
              ),
            ],
            blocks: const <ChatBlock>[],
            attachments: const <ChatAttachment>[],
          ),
        },
      );
      addTearDown(g7Repo.dispose);
      await mountWidget(
        tester,
        chatRepo: g7Repo,
        size: vp.size,
        textScale: vp.textScale,
        theme: theme,
        child: const ChatPage(chatId: 'c7'),
      );
      await _capture(tester, 'g7_error_and_folder_gone_${vp.label}');

      // Group 8: Run Detail tool calls collapsed + expanded
      final run = Run(
        id: 'r1',
        workflowId: 'wf1',
        workflowName: 'Ticket Workflow',
        workspaceId: 'ws-1',
        status: RunStatus.running,
        workspaceRoot: '/tmp/hive',
        startedAt: _now,
        workflowDefinition: Workflow(
          id: 'wf1',
          name: 'Ticket Workflow',
          entryNodeId: 'n1',
          createdAt: _now,
          updatedAt: _now,
          nodes: const <WorkflowNode>[
            WorkflowNode(
              id: 'n1',
              type: NodeTypeId.claudeCode,
              label: 'Claude',
              position: WorkflowPosition(x: 0, y: 0),
            ),
          ],
          edges: const <WorkflowEdge>[],
        ),
      );
      final runState = RunDetailState(
        run: run,
        events: const <RunEvent>[],
        checkpoints: const <Checkpoint>[],
        activeNodeId: 'n1',
        inspectedNodeId: 'n1',
        availableAttempts: const <int>[1],
        selectedAttempt: 1,
        transcriptEntries: const <TranscriptEntry>[
          TranscriptToolCall(
            id: 'tc1',
            firstOffset: 0,
            lastOffset: 1,
            name: 'Edit',
            input: <String, Object?>{
              'file_path': 'lib/app.dart',
              'old_string': 'oldCall()',
              'new_string': 'newCall()',
            },
          ),
        ],
      );
      await mountWidget(
        tester,
        chatRepo: g1EmptyRepo,
        size: vp.size,
        textScale: vp.textScale,
        theme: theme,
        child: Scaffold(
          body: RunOutputPanel(runId: 'r1', detailState: runState),
        ),
      );
      await _capture(tester, 'g8_run_detail_collapsed_${vp.label}');
      await tester.tap(find.text('Edit'));
      await tester.pump();
      await tester.pump(HiveMotionTokens.standard.short);
      await _capture(tester, 'g8_run_detail_expanded_${vp.label}');

      // Group 9: Attachment error banner
      final g9Repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{
          'c9': ChatDetail(
            chat: makeChat('c9', title: 'Attachment error'),
            turns: const <ChatTurn>[],
            blocks: const <ChatBlock>[],
            attachments: const <ChatAttachment>[],
          ),
        },
      );
      addTearDown(g9Repo.dispose);
      final c9Container = await mountWidget(
        tester,
        chatRepo: g9Repo,
        size: vp.size,
        textScale: vp.textScale,
        theme: theme,
        child: const ChatPage(chatId: 'c9'),
      );
      c9Container
          .read(chatComposerControllerProvider('c9').notifier)
          .setAttachmentError(ChatAttachmentRejection.limits);
      await tester.pump();
      await _capture(tester, 'g9_attachment_error_banner_${vp.label}');

      // Group 10: Attachment-only user message + text+attachment block
      final g10Repo = FakeChatRepository(
        initialDetails: <String, ChatDetail>{
          'c10': ChatDetail(
            chat: makeChat('c10', title: 'Attachment history'),
            turns: <ChatTurn>[
              ChatTurn(
                id: 't10',
                chatId: 'c10',
                sequence: 1,
                status: ChatTurnStatus.completed,
                startedAt: _now,
                finishedAt: _now,
              ),
            ],
            blocks: <ChatBlock>[
              ChatBlock.userMessage(
                id: 'b10-1',
                sequence: 1,
                turnId: 't10',
                createdAt: _now,
                text: '',
                attachmentIds: const <String>['att-1', 'att-2', 'att-4'],
              ),
              ChatBlock.userMessage(
                id: 'b10-2',
                sequence: 2,
                turnId: 't10',
                createdAt: _now,
                text: 'Please compare these two.',
                attachmentIds: const <String>['att-3'],
              ),
            ],
            attachments: <ChatAttachment>[
              ChatAttachment(
                id: 'att-1',
                chatId: 'c10',
                blockId: 'b10-1',
                fileName: 'before.png',
                mimeType: 'image/png',
                sizeBytes: 1200,
                kind: ChatAttachmentKind.image,
                createdAt: _now,
              ),
              ChatAttachment(
                id: 'att-4',
                chatId: 'c10',
                blockId: 'b10-1',
                fileName: 'login-bug.mp4',
                mimeType: 'video/mp4',
                sizeBytes: 5200,
                kind: ChatAttachmentKind.document,
                createdAt: _now,
              ),
              ChatAttachment(
                id: 'att-2',
                chatId: 'c10',
                blockId: 'b10-1',
                fileName: 'spec.pdf',
                mimeType: 'application/pdf',
                sizeBytes: 4200,
                kind: ChatAttachmentKind.document,
                createdAt: _now,
              ),
              ChatAttachment(
                id: 'att-3',
                chatId: 'c10',
                blockId: 'b10-2',
                fileName: 'notes.txt',
                mimeType: 'text/plain',
                sizeBytes: 310,
                kind: ChatAttachmentKind.document,
                createdAt: _now,
              ),
            ],
          ),
        },
      )..attachmentBytes['att-1'] = _mockupPng;
      addTearDown(g10Repo.dispose);
      final c10Container = await mountWidget(
        tester,
        chatRepo: g10Repo,
        size: vp.size,
        textScale: vp.textScale,
        theme: theme,
        child: const ChatPage(chatId: 'c10'),
      );
      await _capture(tester, 'g10_attachment_only_history_${vp.label}');

      // Group 16: the most attachments a message takes.
      c10Container
          .read(chatComposerControllerProvider('c10').notifier)
          .setAttachments(<ChatAttachmentDraft>[
            for (var i = 1; i <= 4; i++) _draft('mockup-$i.png', 'image/png'),
            _draft('login-bug.mp4', 'video/mp4'),
            _draft('spec.md', 'text/plain'),
            for (var i = 1; i <= 4; i++)
              _draft('release-readiness-checklist-$i.pdf', 'application/pdf'),
          ]);
      await tester.pump();
      await _capture(tester, 'g16_attachments_overflowing_${vp.label}');
    });

    testWidgets('g11_permission_cards_${vp.label}', (tester) async {
      const permNoDetails = ChatEventPermissionRequested(
        chatId: 'c11',
        turnId: 't11',
        requestId: 'req-1',
        toolTitle: 'Read README.md',
        toolKind: 'read',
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
      const permLongJson = ChatEventPermissionRequested(
        chatId: 'c11',
        turnId: 't11',
        requestId: 'req-2',
        toolTitle: 'Write lib/main.dart',
        toolKind: 'edit',
        details: '{\n  "path": "lib/main.dart",\n  "content": "void main() => runApp(const App());",\n  "lineCount": 42\n}',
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
      final g11Chat = Chat(
        id: 'c11',
        title: 'Permissions',
        targetKind: ChatTargetKind.scratch,
        targetPath: '/tmp/c11',
        harnessId: HarnessId.claudeCode,
        fullPermissions: false,
        latestTurnStatus: ChatTurnStatus.waiting,
        createdAt: _now,
        updatedAt: _now,
        lastUsedAt: _now,
      );
      final g11Repo = FakeChatRepository(
        initialChats: <Chat>[g11Chat],
        initialDetails: <String, ChatDetail>{
          'c11': ChatDetail(
            chat: g11Chat,
            turns: <ChatTurn>[
              ChatTurn(
                id: 't11',
                chatId: 'c11',
                sequence: 1,
                status: ChatTurnStatus.waiting,
                startedAt: _now,
              ),
            ],
            blocks: <ChatBlock>[
              ChatBlock.userMessage(
                id: 'b11-1',
                sequence: 1,
                turnId: 't11',
                createdAt: _now,
                text: 'Please edit',
              ),
            ],
            attachments: const [],
            pendingRequests: const [permNoDetails, permLongJson],
          ),
        },
      );
      addTearDown(g11Repo.dispose);

      await mountWidget(
        tester,
        chatRepo: g11Repo,
        size: vp.size,
        textScale: vp.textScale,
        theme: theme,
        child: const ChatPage(chatId: 'c11'),
      );
      await _capture(tester, 'g11_permission_cards_${vp.label}');

      g11Repo.answerPermissionCompleter = Completer<Result<void>>();
      await tester.tap(
        find.byKey(
          const ValueKey<String>('chat_permission_option_req-2_opt-allow'),
        ),
      );
      await tester.pump();
      await _capture(tester, 'g12_permission_answering_${vp.label}');

      g11Repo.answerPermissionCompleter!.complete(
        const FailureResult<void>(ConflictFailure('Answer failed')),
      );
      await tester.pumpAndSettle();
      await _capture(tester, 'g13_permission_error_${vp.label}');
    });

    testWidgets('g14_question_cards_${vp.label}', (tester) async {
      const qSingle = ChatEventQuestionRequested(
        chatId: 'c12',
        turnId: 't12',
        questionId: 'q-1',
        questions: [
          Question(
            question: 'Which environment?',
            suggestions: ['Staging', 'Production'],
          ),
        ],
      );
      final g12Chat = Chat(
        id: 'c12',
        title: 'Questions',
        targetKind: ChatTargetKind.scratch,
        targetPath: '/tmp/c12',
        harnessId: HarnessId.claudeCode,
        fullPermissions: true,
        latestTurnStatus: ChatTurnStatus.waiting,
        createdAt: _now,
        updatedAt: _now,
        lastUsedAt: _now,
      );
      final g12Repo = FakeChatRepository(
        initialChats: <Chat>[g12Chat],
        initialDetails: <String, ChatDetail>{
          'c12': ChatDetail(
            chat: g12Chat,
            turns: <ChatTurn>[
              ChatTurn(
                id: 't12',
                chatId: 'c12',
                sequence: 1,
                status: ChatTurnStatus.waiting,
                startedAt: _now,
              ),
            ],
            blocks: <ChatBlock>[
              ChatBlock.userMessage(
                id: 'b12-1',
                sequence: 1,
                turnId: 't12',
                createdAt: _now,
                text: 'Please ask',
              ),
            ],
            attachments: const [],
            pendingRequests: const [qSingle],
          ),
        },
      );
      addTearDown(g12Repo.dispose);

      await mountWidget(
        tester,
        chatRepo: g12Repo,
        size: vp.size,
        textScale: vp.textScale,
        theme: theme,
        child: const ChatPage(chatId: 'c12'),
      );
      await _capture(tester, 'g14_question_card_${vp.label}');

      g12Repo.answerQuestionCompleter = Completer<Result<void>>();
      await tester.ensureVisible(find.text('Staging'));
      await tester.tap(find.text('Staging'), warnIfMissed: false);
      await tester.pump();
      final submitBtnFinder = find.byKey(
        const ValueKey<String>('chat_question_submit_q-1'),
      );
      await tester.ensureVisible(submitBtnFinder);
      await tester.tap(submitBtnFinder, warnIfMissed: false);
      await tester.pump();
      await _capture(tester, 'g15_question_submitting_${vp.label}');
      g12Repo.answerQuestionCompleter!.complete(const Success<void>(null));
      await tester.pumpAndSettle();
    });
  }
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

final class _FakeExpandedStore implements SideRailExpandedStore {
  @override
  Future<bool> load() async => true;

  @override
  Future<void> save(bool expanded) async {}
}

final class _FakePinStore implements SideRailPinStore {
  @override
  Future<bool> load() async => true;

  @override
  Future<void> save(bool pinned) async {}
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
  @override
  Future<String?> load() async => 'ws-1';

  @override
  Future<void> save(String? workspaceId) async {}
}

final class _FakeRunRepo implements RunRepository {
  @override
  Future<Result<RunsListResponse>> listRuns({
    RunStatus? status,
    String? workflowId,
    String? workspaceId,
    int? limit,
    int? offset,
  }) async => const Success<RunsListResponse>(
    RunsListResponse(items: <RunSummary>[], total: 0),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakePauseRepo implements PauseRepository {
  @override
  Future<Result<List<Pause>>> listPendingPauses() async =>
      const Success<List<Pause>>(<Pause>[]);

  @override
  Stream<int> watchPendingPausesCount() => Stream<int>.value(0);

  @override
  Stream<PauseEvent> watchPauseEvents() => const Stream<PauseEvent>.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeWorkflowRepo implements WorkflowRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeSettingsRepo implements SettingsRepository {
  @override
  Stream<AppSettings> watchSettingsUpdates() =>
      const Stream<AppSettings>.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _NoChangesSource implements WorkspaceTreeChangesSource {
  @override
  Stream<WorkspaceTreeChange> get changes =>
      const Stream<WorkspaceTreeChange>.empty();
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
