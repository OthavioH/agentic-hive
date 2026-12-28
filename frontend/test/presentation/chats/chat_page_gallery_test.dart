@Tags(<String>['skip_very_good_optimization'])
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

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
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_selection_store.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/pages/chat_page.dart';
import 'package:agentic_hive_frontend/presentation/workflows/node_visuals.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_attachment_input_source.dart';
import '../../support/fake_chat_repository.dart';
import '../../support/fake_model_catalog_repository.dart';
import '../../support/reduced_motion.dart';

const String _envCaptureDir = String.fromEnvironment('HIVE_CAPTURE_DIR');
const ValueKey<String> _boundaryKey = ValueKey<String>(
  'chat_page_gallery_boundary',
);
final DateTime _now = DateTime.utc(2026, 12, 7, 10, 15);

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

  const viewports = <({String label, Size size, ThemeData Function() theme})>[
    (label: '1280x800_dark', size: Size(1280, 800), theme: HiveTheme.dark),
    (label: '1280x800_light', size: Size(1280, 800), theme: HiveTheme.light),
    (label: '1440x900_dark', size: Size(1440, 900), theme: HiveTheme.dark),
    (label: '1440x900_light', size: Size(1440, 900), theme: HiveTheme.light),
    (label: '1024x720_dark', size: Size(1024, 720), theme: HiveTheme.dark),
    (label: '1024x720_light', size: Size(1024, 720), theme: HiveTheme.light),
  ];

  ChatDetail makeDetail({
    String title = 'Test chat',
    bool folderMissing = false,
    List<ChatTurn> turns = const <ChatTurn>[],
    List<ChatBlock> blocks = const <ChatBlock>[],
    List<ChatEventPayload> pendingRequests = const <ChatEventPayload>[],
  }) {
    return ChatDetail(
      chat: Chat(
        id: 'c1',
        title: title,
        workspaceId: 'ws-1',
        targetKind: ChatTargetKind.primaryCheckout,
        targetPath: '/Users/ots/src/agentic-hive',
        harnessId: HarnessId.claudeCode,
        model: 'claude-opus-5-5',
        effort: 'high',
        fullPermissions: false,
        folderMissing: folderMissing,
        createdAt: _now,
        updatedAt: _now,
        lastUsedAt: _now,
      ),
      turns: turns,
      blocks: blocks,
      attachments: const <ChatAttachment>[],
      pendingRequests: pendingRequests,
    );
  }

  Future<void> mountChat(
    WidgetTester tester, {
    required Size size,
    required ThemeData theme,
    required ChatRepository chatRepo,
    double textScale = 1.0,
    bool offline = false,
    bool settle = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    reduceMotion(tester);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final container = ProviderContainer(
      overrides: [
        backendClientProvider.overrideWithValue(
          _FakeBackendClient(offline: offline),
        ),
        chatRepositoryProvider.overrideWithValue(chatRepo),
        attachmentInputSourceProvider.overrideWithValue(
          FakeAttachmentInputSource(),
        ),
        workspaceRepositoryProvider.overrideWithValue(
          _FakeWorkspaceRepo(<Workspace>[
            Workspace(
              id: 'ws-1',
              name: 'agentic-hive',
              rootPath: '/Users/ots/src/agentic-hive',
              isGit: true,
              createdAt: _now,
              updatedAt: _now,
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
              checkedAt: _now,
              adapterStatus: HarnessAdapterStatus.acpInUse,
            ),
            HarnessInfo(
              id: HarnessId.codex,
              displayName: 'Codex',
              status: HarnessStatus.ready,
              checkedAt: _now,
              adapterStatus: HarnessAdapterStatus.acpInUse,
            ),
          ]),
        ),
        agentRepositoryProvider.overrideWithValue(
          _FakeAgentRepo(<AgentSummary>[
            AgentSummary(
              id: 'a-1',
              name: 'Planner',
              contentHash: 'h1',
              updatedAt: _now,
            ),
          ]),
        ),
        modelCatalogRepositoryProvider.overrideWithValue(
          FakeModelCatalogRepository(),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: RepaintBoundary(
          key: _boundaryKey,
          child: NodeVisualScope(
            registry: createNodeVisualRegistry(),
            child: MaterialApp(
              theme: theme,
              debugShowCheckedModeBanner: false,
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
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(HiveMotionTokens.standard.short);
    }
  }

  ChatDetail successNewAndLegacyDetail() => makeDetail(
    title:
        'Refactor the chat transcript canvas and header layout for '
        'consistent desktop reading width',
    turns: <ChatTurn>[
      ChatTurn(
        id: 't-legacy',
        chatId: 'c1',
        sequence: 1,
        status: ChatTurnStatus.completed,
        startedAt: _now,
        finishedAt: DateTime.utc(2026, 12, 7, 10, 15, 12),
      ),
      ChatTurn(
        id: 't-new',
        chatId: 'c1',
        sequence: 2,
        status: ChatTurnStatus.completed,
        harnessId: HarnessId.claudeCode,
        model: 'claude-opus-5-5',
        effort: 'high',
        startedAt: DateTime.utc(2026, 12, 7, 10, 16),
        finishedAt: DateTime.utc(2026, 12, 7, 10, 16, 18),
      ),
    ],
    blocks: <ChatBlock>[
      ChatBlock.userMessage(
        id: 'b1',
        sequence: 1,
        turnId: 't-legacy',
        createdAt: _now,
        text: 'Summarize the legacy turn format.',
      ),
      ChatBlock.agentMessage(
        id: 'b2',
        sequence: 2,
        turnId: 't-legacy',
        createdAt: DateTime.utc(2026, 12, 7, 10, 15, 10),
        markdown: 'Legacy turns omit the model settings summary.',
      ),
      ChatBlock.userMessage(
        id: 'b3',
        sequence: 3,
        turnId: 't-new',
        createdAt: DateTime.utc(2026, 12, 7, 10, 16),
        text: 'Now show a new turn with per-turn attribution.',
      ),
      ChatBlock.agentMessage(
        id: 'b4',
        sequence: 4,
        turnId: 't-new',
        createdAt: DateTime.utc(2026, 12, 7, 10, 16, 18),
        markdown:
            'Each turn renders its own `Harness · Model · Effort` header '
            'and footer copy action.',
      ),
    ],
  );

  ChatDetail toolCallsDetail() {
    var sequence = 0;
    ChatBlock call(
      String title, {
      String kind = 'execute',
      String status = 'completed',
      String? toolName,
      String? mcpTool,
      String? parent,
      int? exitCode,
      String? input,
      String output = '',
      List<String> paths = const <String>[],
    }) => ChatBlock.toolCall(
      id: 'b${++sequence}',
      sequence: sequence,
      turnId: 't1',
      createdAt: _now,
      toolCallId: 'tc$sequence',
      title: title,
      kind: kind,
      status: status,
      toolName: toolName,
      mcpServer: mcpTool == null ? null : 'context7',
      mcpTool: mcpTool,
      parentToolCallId: parent,
      exitCode: exitCode,
      input: input,
      output: output,
      paths: paths,
    );
    ChatBlock message(String markdown) => ChatBlock.agentMessage(
      id: 'b${++sequence}',
      sequence: sequence,
      turnId: 't1',
      createdAt: _now,
      markdown: markdown,
    );

    return makeDetail(
      title: 'Fix the scheduler test',
      turns: <ChatTurn>[
        ChatTurn(
          id: 't1',
          chatId: 'c1',
          sequence: 1,
          status: ChatTurnStatus.completed,
          harnessId: HarnessId.claudeCode,
          model: 'claude-opus-5-5',
          effort: 'high',
          startedAt: _now,
          finishedAt: _now,
        ),
      ],
      blocks: <ChatBlock>[
        message('I will read the scheduler and its test first.'),
        call(
          'Read scheduler.dart',
          kind: 'read',
          paths: <String>['/src/lib/engine/scheduler.dart'],
        ),
        call(
          'Read scheduler_test.dart',
          kind: 'read',
          paths: <String>['/src/test/engine/scheduler_test.dart'],
        ),
        call('killAndWait', kind: 'search'),
        message('The process tree is not awaited. Fixing that.'),
        call(
          'Edit scheduler.dart',
          kind: 'edit',
          paths: <String>['/src/lib/engine/scheduler.dart'],
        ),
        call(
          'dart test backend',
          status: 'failed',
          exitCode: 1,
          output:
              'Exit code 1\n00:03 +41 -1: stops the tree [E]\n'
              '  Expected: true\n    Actual: false',
        ),
        call(
          'context7: query-docs',
          kind: 'other',
          mcpTool: 'query-docs',
          input: 'libraryId: /dart-lang/sdk\nquery: Process.kill on Windows',
          output: 'Process.kill ends only the process itself.',
        ),
        call('Check the callers', kind: 'think', toolName: 'Agent'),
        call('git grep killTree', parent: 'tc9'),
        call('dart test backend/test/engine --reporter expanded'),
        message('All tests pass now.'),
        call('git status --short'),
      ],
    );
  }

  for (final vp in viewports) {
    testWidgets('01_loading ${vp.label}', (tester) async {
      final repo = _LoadingChatRepository();
      await mountChat(
        tester,
        size: vp.size,
        theme: vp.theme(),
        chatRepo: repo,
        settle: false,
      );
      expect(tester.takeException(), isNull);
      await _capture(tester, '01_loading_${vp.label}');
    });

    testWidgets('02_success_new_and_legacy_turns ${vp.label}', (tester) async {
      final detail = successNewAndLegacyDetail();
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      );
      addTearDown(repo.dispose);
      await mountChat(tester, size: vp.size, theme: vp.theme(), chatRepo: repo);
      expect(tester.takeException(), isNull);
      await _capture(tester, '02_success_new_and_legacy_turns_${vp.label}');
    });

    testWidgets('03_streaming ${vp.label}', (tester) async {
      final detail = makeDetail(
        turns: <ChatTurn>[
          ChatTurn(
            id: 't1',
            chatId: 'c1',
            sequence: 1,
            status: ChatTurnStatus.running,
            harnessId: HarnessId.claudeCode,
            model: 'claude-opus-5-5',
            effort: 'high',
            startedAt: _now,
          ),
        ],
        blocks: <ChatBlock>[
          ChatBlock.userMessage(
            id: 'b1',
            sequence: 1,
            turnId: 't1',
            createdAt: _now,
            text: 'Stream the response.',
          ),
          ChatBlock.agentMessage(
            id: 'b2',
            sequence: 2,
            turnId: 't1',
            createdAt: _now,
            markdown: 'Working through the changes…',
          ),
        ],
      );
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      );
      addTearDown(repo.dispose);
      await mountChat(tester, size: vp.size, theme: vp.theme(), chatRepo: repo);
      expect(tester.takeException(), isNull);
      await _capture(tester, '03_streaming_${vp.label}');
    });

    testWidgets('15_thinking ${vp.label}', (tester) async {
      final detail = makeDetail(
        turns: <ChatTurn>[
          ChatTurn(
            id: 't1',
            chatId: 'c1',
            sequence: 1,
            status: ChatTurnStatus.running,
            harnessId: HarnessId.claudeCode,
            model: 'claude-opus-5-5',
            effort: 'high',
            startedAt: _now,
          ),
        ],
        blocks: <ChatBlock>[
          ChatBlock.userMessage(
            id: 'b1',
            sequence: 1,
            turnId: 't1',
            createdAt: _now,
            text: 'Find why the scheduler test fails.',
          ),
          ChatBlock.thought(
            id: 'b2',
            sequence: 2,
            turnId: 't1',
            createdAt: _now,
            text: 'The user wants the cause, not only a fix.',
            endedAt: DateTime.utc(2026, 12, 7, 10, 15, 7),
          ),
          ChatBlock.agentMessage(
            id: 'b3',
            sequence: 3,
            turnId: 't1',
            createdAt: _now,
            markdown: 'I will start with the test history.',
          ),
          ChatBlock.thought(
            id: 'b4',
            sequence: 4,
            turnId: 't1',
            createdAt: _now,
            text: '**Reading the test history**',
          ),
        ],
      );
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      );
      addTearDown(repo.dispose);
      await mountChat(tester, size: vp.size, theme: vp.theme(), chatRepo: repo);
      expect(tester.takeException(), isNull);
      await _capture(tester, '15_thinking_${vp.label}');
    });

    testWidgets('04_stopping ${vp.label}', (tester) async {
      final detail = makeDetail(
        turns: <ChatTurn>[
          ChatTurn(
            id: 't1',
            chatId: 'c1',
            sequence: 1,
            status: ChatTurnStatus.running,
            harnessId: HarnessId.claudeCode,
            startedAt: _now,
          ),
        ],
        blocks: <ChatBlock>[
          ChatBlock.userMessage(
            id: 'b1',
            sequence: 1,
            turnId: 't1',
            createdAt: _now,
            text: 'Run long task.',
          ),
        ],
      );
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      )..stopCompleter = Completer<Result<ChatTurn>>();
      addTearDown(repo.dispose);
      await mountChat(tester, size: vp.size, theme: vp.theme(), chatRepo: repo);
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is HiveIconButton && w.semanticLabel == 'Stop',
        ),
      );
      await tester.pump();
      await tester.pump(HiveMotionTokens.standard.short);
      expect(tester.takeException(), isNull);
      await _capture(tester, '04_stopping_${vp.label}');
      repo.stopCompleter!.complete(Success<ChatTurn>(detail.turns.single));
      await tester.pumpAndSettle();
    });

    ChatDetail permissionDetail() => makeDetail(
      turns: <ChatTurn>[
        ChatTurn(
          id: 't1',
          chatId: 'c1',
          sequence: 1,
          status: ChatTurnStatus.waiting,
          harnessId: HarnessId.claudeCode,
          model: 'claude-opus-5-5',
          effort: 'high',
          startedAt: _now,
        ),
      ],
      blocks: <ChatBlock>[
        ChatBlock.userMessage(
          id: 'b1',
          sequence: 1,
          turnId: 't1',
          createdAt: _now,
          text: 'Run the test suite.',
        ),
      ],
      pendingRequests: const <ChatEventPayload>[
        ChatEventPermissionRequested(
          chatId: 'c1',
          turnId: 't1',
          requestId: 'req-1',
          toolTitle: 'flutter test',
          toolKind: 'execute',
          details: 'flutter test test/presentation/chats/',
          options: <ChatPermissionOption>[
            ChatPermissionOption(
              optionId: 'allow',
              name: 'Allow once',
              kind: 'allow_once',
            ),
            ChatPermissionOption(
              optionId: 'reject',
              name: 'Reject',
              kind: 'reject_once',
            ),
          ],
        ),
      ],
    );

    testWidgets('05_permission_request ${vp.label}', (tester) async {
      final detail = permissionDetail();
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      );
      addTearDown(repo.dispose);
      await mountChat(tester, size: vp.size, theme: vp.theme(), chatRepo: repo);
      expect(tester.takeException(), isNull);
      await _capture(tester, '05_permission_request_${vp.label}');
    });

    testWidgets('06_error_with_retry ${vp.label}', (tester) async {
      final detail = makeDetail(
        turns: <ChatTurn>[
          ChatTurn(
            id: 't1',
            chatId: 'c1',
            sequence: 1,
            status: ChatTurnStatus.failed,
            harnessId: HarnessId.claudeCode,
            errorMessage: 'Overloaded {"type":"overloaded_error","status":529}',
            startedAt: _now,
          ),
        ],
        blocks: <ChatBlock>[
          ChatBlock.userMessage(
            id: 'b1',
            sequence: 1,
            turnId: 't1',
            createdAt: _now,
            text: 'Check status.',
          ),
        ],
      );
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      );
      addTearDown(repo.dispose);
      await mountChat(tester, size: vp.size, theme: vp.theme(), chatRepo: repo);
      expect(tester.takeException(), isNull);
      await _capture(tester, '06_error_with_retry_${vp.label}');
    });

    testWidgets('19_compaction ${vp.label}', (tester) async {
      ChatTurn turn(String id, int sequence, ChatTurnStatus status) => ChatTurn(
        id: id,
        chatId: 'c1',
        sequence: sequence,
        status: status,
        harnessId: HarnessId.claudeCode,
        startedAt: _now,
      );
      final detail = makeDetail(
        turns: <ChatTurn>[
          turn('t1', 1, ChatTurnStatus.completed),
          turn('t2', 2, ChatTurnStatus.running),
        ],
        blocks: <ChatBlock>[
          ChatBlock.userMessage(
            id: 'b1',
            sequence: 1,
            turnId: 't1',
            createdAt: _now,
            text: '/compact',
          ),
          ChatBlock.compaction(
            id: 'b2',
            sequence: 2,
            turnId: 't1',
            createdAt: _now,
            status: ChatCompactionStatus.completed,
            summary:
                '**Goal:** stop the scheduler from stalling.\n\n'
                '- The backoff cap was too high\n'
                '- `scheduler_test.dart` passes',
          ),
          ChatBlock.userMessage(
            id: 'b3',
            sequence: 3,
            turnId: 't2',
            createdAt: _now,
            text: 'Continue with the docs.',
          ),
          ChatBlock.compaction(
            id: 'b4',
            sequence: 4,
            turnId: 't2',
            createdAt: _now,
            status: ChatCompactionStatus.inProgress,
          ),
        ],
      );
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      );
      addTearDown(repo.dispose);
      await mountChat(tester, size: vp.size, theme: vp.theme(), chatRepo: repo);
      await tester.tap(find.text('Compacted'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _capture(tester, '19_compaction_${vp.label}');
    });

    testWidgets('07_interrupted ${vp.label}', (tester) async {
      final detail = makeDetail(
        turns: <ChatTurn>[
          ChatTurn(
            id: 't1',
            chatId: 'c1',
            sequence: 1,
            status: ChatTurnStatus.interrupted,
            harnessId: HarnessId.claudeCode,
            startedAt: _now,
          ),
        ],
        blocks: <ChatBlock>[
          ChatBlock.userMessage(
            id: 'b1',
            sequence: 1,
            turnId: 't1',
            createdAt: _now,
            text: 'Build project.',
          ),
        ],
      );
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      );
      addTearDown(repo.dispose);
      await mountChat(tester, size: vp.size, theme: vp.theme(), chatRepo: repo);
      expect(tester.takeException(), isNull);
      await _capture(tester, '07_interrupted_${vp.label}');
    });

    testWidgets('08_folder_gone ${vp.label}', (tester) async {
      final detail = makeDetail(folderMissing: true);
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      );
      addTearDown(repo.dispose);
      await mountChat(tester, size: vp.size, theme: vp.theme(), chatRepo: repo);
      expect(tester.takeException(), isNull);
      await _capture(tester, '08_folder_gone_${vp.label}');
    });

    testWidgets('09_offline ${vp.label}', (tester) async {
      final detail = makeDetail();
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      );
      addTearDown(repo.dispose);
      await mountChat(
        tester,
        size: vp.size,
        theme: vp.theme(),
        chatRepo: repo,
        offline: true,
      );
      expect(tester.takeException(), isNull);
      await _capture(tester, '09_offline_${vp.label}');
    });

    testWidgets('10_delete_confirmation ${vp.label}', (tester) async {
      final detail = makeDetail();
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      );
      addTearDown(repo.dispose);
      await mountChat(tester, size: vp.size, theme: vp.theme(), chatRepo: repo);
      await tester.tap(find.byKey(const Key('chat_header_delete')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _capture(tester, '10_delete_confirmation_${vp.label}');
    });

    testWidgets('11_readonly_workspace_chip_tooltip ${vp.label}', (
      tester,
    ) async {
      final detail = makeDetail();
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      );
      addTearDown(repo.dispose);
      await mountChat(tester, size: vp.size, theme: vp.theme(), chatRepo: repo);
      final chip = find.byWidgetPredicate(
        (w) =>
            w is HiveWorkspaceButton &&
            w.tooltip == 'A chat stays in its folder',
      );
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(tester.getCenter(chip));
      await tester.pump(HiveMotionTokens.standard.long);
      await tester.pump(HiveMotionTokens.standard.long);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _capture(tester, '11_readonly_workspace_chip_tooltip_${vp.label}');
    });

    testWidgets('12_copied_toast ${vp.label}', (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final detail = successNewAndLegacyDetail();
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      );
      addTearDown(repo.dispose);
      await mountChat(tester, size: vp.size, theme: vp.theme(), chatRepo: repo);
      final copyButtons = find.byWidgetPredicate(
        (w) => w is HiveIconButton && w.semanticLabel == 'Copy message',
      );
      await tester.tap(copyButtons.first);
      await tester.pump();
      await tester.pump(HiveMotionTokens.standard.short);
      expect(tester.takeException(), isNull);
      await _capture(tester, '12_copied_toast_${vp.label}');
    });

    testWidgets('13_header_rename_focused ${vp.label}', (tester) async {
      final detail = makeDetail();
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      );
      addTearDown(repo.dispose);
      await mountChat(tester, size: vp.size, theme: vp.theme(), chatRepo: repo);

      final renameFinder = find.byKey(const Key('chat_header_rename'));
      var focused = false;
      for (var i = 0; i < 20; i++) {
        final focusContext = FocusManager.instance.primaryFocus?.context;
        if (focusContext != null &&
            find
                .ancestor(
                  of: find.byElementPredicate((e) => e == focusContext),
                  matching: renameFinder,
                )
                .evaluate()
                .isNotEmpty) {
          focused = true;
          break;
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(focused, isTrue);
      await tester.pump(HiveMotionTokens.standard.short);
      expect(tester.takeException(), isNull);
      await _capture(tester, '13_header_rename_focused_${vp.label}');
    });

    testWidgets('14_permission_answering ${vp.label}', (tester) async {
      final detail = permissionDetail();
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      )..answerPermissionCompleter = Completer<Result<void>>();
      addTearDown(repo.dispose);
      await mountChat(tester, size: vp.size, theme: vp.theme(), chatRepo: repo);

      await tester.tap(find.text('Allow once'));
      await tester.pump();
      await tester.pump(HiveMotionTokens.standard.short);
      expect(tester.takeException(), isNull);
      await _capture(tester, '14_permission_answering_${vp.label}');
      repo.answerPermissionCompleter!.complete(const Success<void>(null));
      await tester.pumpAndSettle();
    });

    testWidgets('16_tool_calls ${vp.label}', (tester) async {
      final detail = toolCallsDetail();
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      );
      addTearDown(repo.dispose);
      await mountChat(tester, size: vp.size, theme: vp.theme(), chatRepo: repo);
      await tester.tap(
        find.text(
          'Edited 1 file · Ran 3 commands · Called 1 MCP tool · '
          'Used 1 other tool',
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('context7 · query-docs'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('dart test backend'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _capture(tester, '16_tool_calls_${vp.label}');
    });

    testWidgets('17_edited_files_diff ${vp.label}', (tester) async {
      final detail = makeDetail(
        turns: <ChatTurn>[
          ChatTurn(
            id: 't1',
            chatId: 'c1',
            sequence: 1,
            status: ChatTurnStatus.completed,
            harnessId: HarnessId.claudeCode,
            model: 'claude-opus-5-5',
            effort: 'high',
            startedAt: _now,
            finishedAt: DateTime.utc(2026, 12, 7, 10, 15, 9),
          ),
        ],
        blocks: <ChatBlock>[
          ChatBlock.userMessage(
            id: 'b1',
            sequence: 1,
            turnId: 't1',
            createdAt: _now,
            text:
                'Update the greeter, add a helper, and remove the unused '
                'file.',
          ),
          ChatBlock.toolCall(
            id: 'b2',
            sequence: 2,
            turnId: 't1',
            createdAt: _now,
            toolCallId: 'tc-1',
            title: 'Edit greeter.dart',
            kind: 'edit',
            status: 'completed',
            paths: const <String>['lib/greeter.dart'],
            diffs: const <ChatFileDiff>[
              ChatFileDiff(
                path: 'lib/greeter.dart',
                oldText:
                    "import 'dart:core';\n\n"
                    'class Greeter {\n'
                    "  String greet(String name) => 'Hello, \$name';\n"
                    '  int retries = 2;\n'
                    '}\n',
                newText:
                    "import 'dart:core';\n\n"
                    'class Greeter {\n'
                    "  String greet(String name) => 'Welcome, \$name!';\n"
                    '  int retries = 2;\n'
                    '  bool enabled = true;\n'
                    '}\n',
              ),
            ],
          ),
          ChatBlock.toolCall(
            id: 'b3',
            sequence: 3,
            turnId: 't1',
            createdAt: _now,
            toolCallId: 'tc-2',
            title: 'Write helper.dart',
            kind: 'edit',
            status: 'completed',
            paths: const <String>['lib/helper.dart'],
            diffs: const <ChatFileDiff>[
              ChatFileDiff(
                path: 'lib/helper.dart',
                newText: 'bool isReady() => true;\n',
              ),
            ],
          ),
          ChatBlock.toolCall(
            id: 'b4',
            sequence: 4,
            turnId: 't1',
            createdAt: _now,
            toolCallId: 'tc-3',
            title: 'Delete legacy.dart',
            kind: 'edit',
            status: 'completed',
            paths: const <String>['lib/legacy.dart'],
            diffs: const <ChatFileDiff>[
              ChatFileDiff(
                path: 'lib/legacy.dart',
                oldText: 'void unused() {}\n',
                newText: '',
              ),
            ],
          ),
          ChatBlock.editedFiles(
            id: 'b5',
            sequence: 5,
            turnId: 't1',
            createdAt: _now,
            paths: const <String>[
              'lib/greeter.dart',
              'lib/helper.dart',
              'lib/legacy.dart',
            ],
          ),
        ],
      );
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      );
      addTearDown(repo.dispose);
      await mountChat(tester, size: vp.size, theme: vp.theme(), chatRepo: repo);
      await tester.tap(find.text('lib/greeter.dart'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _capture(tester, '17_edited_files_diff_${vp.label}');
    });

    testWidgets('18_command_output ${vp.label}', (tester) async {
      final longOutput = <String>[
        for (var i = 1; i <= 24; i++)
          '00:${i.toString().padLeft(2, '0')} +$i: running check $i',
        'Expected: <0>',
        '  Actual: <1>',
      ].join('\n');
      final detail = makeDetail(
        turns: <ChatTurn>[
          ChatTurn(
            id: 't1',
            chatId: 'c1',
            sequence: 1,
            status: ChatTurnStatus.completed,
            harnessId: HarnessId.claudeCode,
            model: 'claude-opus-5-5',
            effort: 'high',
            startedAt: _now,
            finishedAt: DateTime.utc(2026, 12, 7, 10, 15, 9),
          ),
        ],
        blocks: <ChatBlock>[
          ChatBlock.agentMessage(
            id: 'b1',
            sequence: 1,
            turnId: 't1',
            createdAt: _now,
            markdown: 'Running checks now.',
          ),
          ChatBlock.toolCall(
            id: 'b2',
            sequence: 2,
            turnId: 't1',
            createdAt: _now,
            toolCallId: 'tc-ok',
            title: 'git status --short',
            kind: 'execute',
            status: 'completed',
            exitCode: 0,
            output: 'M frontend/lib/app.dart',
          ),
          ChatBlock.agentMessage(
            id: 'b3',
            sequence: 3,
            turnId: 't1',
            createdAt: _now,
            markdown: 'Checking analysis next.',
          ),
          ChatBlock.toolCall(
            id: 'b4',
            sequence: 4,
            turnId: 't1',
            createdAt: _now,
            toolCallId: 'tc-fail-closed',
            title: 'dart analyze --fatal-infos',
            kind: 'execute',
            status: 'failed',
            exitCode: 2,
            output: 'info - Unused import.',
          ),
          ChatBlock.agentMessage(
            id: 'b5',
            sequence: 5,
            turnId: 't1',
            createdAt: _now,
            markdown: 'The backend test failed.',
          ),
          ChatBlock.toolCall(
            id: 'b6',
            sequence: 6,
            turnId: 't1',
            createdAt: _now,
            toolCallId: 'tc-fail-open',
            title: 'dart test backend',
            kind: 'execute',
            status: 'failed',
            exitCode: 1,
            output: '\x1b[31m$longOutput\x1b[0m',
          ),
        ],
      );
      final repo = FakeChatRepository(
        initialChats: <Chat>[detail.chat],
        initialDetails: <String, ChatDetail>{'c1': detail},
      );
      addTearDown(repo.dispose);
      await mountChat(tester, size: vp.size, theme: vp.theme(), chatRepo: repo);
      await tester.tap(find.text('dart test backend'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _capture(tester, '18_command_output_${vp.label}');
    });
  }

  testWidgets('02_success_new_and_legacy_turns 1024x720_dark_1_5x', (
    tester,
  ) async {
    final detail = successNewAndLegacyDetail();
    final repo = FakeChatRepository(
      initialChats: <Chat>[detail.chat],
      initialDetails: <String, ChatDetail>{'c1': detail},
    );
    addTearDown(repo.dispose);
    await mountChat(
      tester,
      size: const Size(1024, 720),
      theme: HiveTheme.dark(),
      chatRepo: repo,
      textScale: 1.5,
    );
    expect(tester.takeException(), isNull);
    await _capture(
      tester,
      '02_success_new_and_legacy_turns_1024x720_dark_1_5x',
    );
  });
}

final class _LoadingChatRepository implements ChatRepository {
  @override
  Future<Result<ChatDetail>> getChat(String id) =>
      Completer<Result<ChatDetail>>().future;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
  new(this._agents);
  final List<AgentSummary> _agents;

  @override
  Future<Result<List<AgentSummary>>> listAgents({
    DefinitionScope? scope,
  }) async => Success<List<AgentSummary>>(_agents);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
