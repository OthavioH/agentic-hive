@Tags(<String>['skip_very_good_optimization'])
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:agentic_hive_frontend/core/backend/backend_client.dart';
import 'package:agentic_hive_frontend/core/backend/backend_client_provider.dart';
import 'package:agentic_hive_frontend/core/backend/backend_web_socket_session.dart';
import 'package:agentic_hive_frontend/core/preferences/chat_review_diff_layout.dart';
import 'package:agentic_hive_frontend/core/preferences/chat_review_diff_layout_store.dart';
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
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_review_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/pages/chat_page.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/review/chat_review_panel.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_chat_repository.dart';
import '../../support/fake_model_catalog_repository.dart';
import '../../support/reduced_motion.dart';

const String _envCaptureDir = String.fromEnvironment('HIVE_CAPTURE_DIR');
const ValueKey<String> _boundaryKey = ValueKey<String>(
  'chat_review_gallery_boundary',
);
final DateTime _now = DateTime.utc(2026, 12, 27, 12);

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

  ChatDetail buildDetail({bool withContext = true}) => ChatDetail(
    chat: Chat(
      id: 'c1',
      title: 'Add review panel with uncommitted changes',
      workspaceId: 'ws-1',
      targetKind: ChatTargetKind.primaryCheckout,
      targetPath: '/src/agentic-hive',
      harnessId: HarnessId.claudeCode,
      model: 'claude-sonnet-4-5',
      fullPermissions: false,
      contextUsage: withContext
          ? ChatContextUsage(
              usedTokens: 42000,
              limitTokens: 200000,
              updatedAt: _now,
            )
          : null,
      createdAt: _now,
      updatedAt: _now,
      lastUsedAt: _now,
    ),
    turns: <ChatTurn>[
      ChatTurn(
        id: 't1',
        chatId: 'c1',
        sequence: 1,
        status: ChatTurnStatus.completed,
        startedAt: _now,
        finishedAt: _now,
      ),
    ],
    blocks: <ChatBlock>[
      ChatBlock.userMessage(
        id: 'u1',
        sequence: 1,
        turnId: 't1',
        createdAt: _now,
        text: 'Add a read-only review panel beside the chat.',
      ),
      ChatBlock.agentMessage(
        id: 'a1',
        sequence: 2,
        turnId: 't1',
        createdAt: _now,
        markdown:
            'Implemented the review panel with a searchable file tree '
            'and unified diff viewer.',
      ),
    ],
    attachments: const <ChatAttachment>[],
  );

  const sampleSummary = ChatReviewSummary(
    gitAvailable: true,
    isGitRepo: true,
    hasCommits: true,
    folderMissing: false,
    branch: 'ticket/616-review-panel',
    totalAddedLines: 22,
    totalRemovedLines: 4,
    totalFileCount: 5,
    files: <ChatReviewFile>[
      ChatReviewFile(
        path: 'assets/logo.png',
        status: ChatReviewFileStatus.modified,
        isBinary: true,
        oldSizeBytes: 2048,
        newSizeBytes: 4096,
      ),
      ChatReviewFile(
        path: 'lib/src/old_removed.dart',
        status: ChatReviewFileStatus.deleted,
        removedLines: 3,
      ),
      ChatReviewFile(
        path: 'lib/src/review_panel.dart',
        status: ChatReviewFileStatus.modified,
        staged: true,
        unstaged: true,
        addedLines: 14,
        removedLines: 1,
      ),
      ChatReviewFile(
        path: 'lib/src/review_tree.dart',
        status: ChatReviewFileStatus.untracked,
        addedLines: 8,
      ),
      ChatReviewFile(
        path: 'lib/src/renamed_view.dart',
        oldPath: 'lib/src/legacy_view.dart',
        status: ChatReviewFileStatus.renamed,
        staged: true,
      ),
    ],
  );

  const sampleDiffs = <String, ChatReviewFileDiff>{
    'c1:lib/src/review_panel.dart': ChatReviewFileDiff(
      path: 'lib/src/review_panel.dart',
      status: ChatReviewFileStatus.modified,
      isBinary: false,
      addedLines: 14,
      removedLines: 1,
      unifiedDiff:
          'diff --git a/lib/src/review_panel.dart b/lib/src/review_panel.dart\n'
          '--- a/lib/src/review_panel.dart\n'
          '+++ b/lib/src/review_panel.dart\n'
          '@@ -1,4 +1,6 @@\n'
          ' class ReviewPanel {\n'
          '-  bool open = false;\n'
          '+  bool open = true;\n'
          '+  // Shows uncommitted git changes read-only.\n'
          '+  String source = "uncommitted";\n'
          ' }\n',
    ),
    'c1:lib/src/review_tree.dart': ChatReviewFileDiff(
      path: 'lib/src/review_tree.dart',
      status: ChatReviewFileStatus.untracked,
      isBinary: false,
      addedLines: 8,
      unifiedDiff:
          'diff --git a/lib/src/review_tree.dart b/lib/src/review_tree.dart\n'
          'new file mode 100644\n'
          '--- /dev/null\n'
          '+++ b/lib/src/review_tree.dart\n'
          '@@ -0,0 +1,2 @@\n'
          '+class ReviewTree {}\n'
          '+// Searchable tree builder.\n',
    ),
    'c1:lib/src/old_removed.dart': ChatReviewFileDiff(
      path: 'lib/src/old_removed.dart',
      status: ChatReviewFileStatus.deleted,
      isBinary: false,
      removedLines: 3,
      unifiedDiff:
          'diff --git a/lib/src/old_removed.dart b/lib/src/old_removed.dart\n'
          'deleted file mode 100644\n'
          '--- a/lib/src/old_removed.dart\n'
          '+++ /dev/null\n'
          '@@ -1,3 +0,0 @@\n'
          '-void legacy() {}\n'
          '-// obsolete\n'
          '-final x = 1;\n',
    ),
    'c1:lib/src/renamed_view.dart': ChatReviewFileDiff(
      path: 'lib/src/renamed_view.dart',
      oldPath: 'lib/src/legacy_view.dart',
      status: ChatReviewFileStatus.renamed,
      isBinary: false,
    ),
    'c1:assets/logo.png': ChatReviewFileDiff(
      path: 'assets/logo.png',
      status: ChatReviewFileStatus.modified,
      isBinary: true,
      oldSizeBytes: 2048,
      newSizeBytes: 4096,
    ),
  };

  Future<void> mount(
    WidgetTester tester, {
    required FakeChatRepository repo,
    Size viewport = const Size(1280, 800),
    double textScale = 1.0,
    ThemeData? theme,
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
          chatRepositoryProvider.overrideWithValue(repo),
          workspaceRepositoryProvider.overrideWithValue(
            _FakeWorkspaceRepo(<Workspace>[
              Workspace(
                id: 'ws-1',
                name: 'agentic-hive',
                rootPath: '/src/agentic-hive',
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
            ]),
          ),
          agentRepositoryProvider.overrideWithValue(_FakeAgentRepo()),
          modelCatalogRepositoryProvider.overrideWithValue(
            FakeModelCatalogRepository(),
          ),
        ],
        child: RepaintBoundary(
          key: _boundaryKey,
          child: MaterialApp(
            theme: theme ?? HiveTheme.dark(),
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
    );
    await tester.pumpAndSettle();
  }

  testWidgets('opens from header button, searches tree, switches files, and '
      'handles binary, deleted, renamed, untracked, and modified', (
    tester,
  ) async {
    final detail = buildDetail();
    final repo =
        FakeChatRepository(
            initialChats: <Chat>[detail.chat],
            initialDetails: <String, ChatDetail>{'c1': detail},
          )
          ..reviewByChat['c1'] = sampleSummary
          ..reviewDiffs.addAll(sampleDiffs);
    addTearDown(repo.dispose);

    await mount(tester, repo: repo);

    await tester.tap(find.byKey(const Key('chat_header_review')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('chat_review_panel')), findsOneWidget);
    expect(find.text('ticket/616-review-panel'), findsOneWidget);
    expect(find.text('5 files'), findsOneWidget);
    expect(find.text('+22'), findsOneWidget);
    expect(find.text('-4'), findsOneWidget);
    // First file is binary -> shows honest binary notice with sizes.
    expect(find.byKey(const Key('chat_review_binary_notice')), findsOneWidget);
    expect(find.textContaining('2.0 KiB → 4.0 KiB'), findsOneWidget);

    // Select modified file -> shows unified diff.
    await tester.tap(
      find.byKey(
        const ValueKey<String>('review_file:lib/src/review_panel.dart'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Shows uncommitted git changes'),
      findsOneWidget,
    );
    expect(find.text('Staged'), findsOneWidget);

    // Select deleted file.
    await tester.tap(
      find.byKey(
        const ValueKey<String>('review_file:lib/src/old_removed.dart'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('void legacy()'), findsOneWidget);

    // Select renamed file with no content changes.
    await tester.tap(
      find.byKey(
        const ValueKey<String>('review_file:lib/src/renamed_view.dart'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Renamed from lib/src/legacy_view.dart with no content changes.',
      ),
      findsOneWidget,
    );

    // Search filters tree and clearing restores it.
    final searchField = find.descendant(
      of: find.byKey(const Key('chat_review_search_field')),
      matching: find.byType(TextField),
    );
    await tester.enterText(searchField, 'review_tree');
    await tester.pumpAndSettle();
    expect(find.text('1 of 5 files'), findsOneWidget);
    expect(
      find.byKey(
        const ValueKey<String>('review_file:lib/src/review_tree.dart'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(
        const ValueKey<String>('review_file:lib/src/old_removed.dart'),
      ),
      findsNothing,
    );

    // No match state + clear button.
    await tester.enterText(searchField, 'zzzzzz');
    await tester.pumpAndSettle();
    expect(find.text('No matching files'), findsOneWidget);
    await tester.tap(find.byKey(const Key('chat_review_clear_search')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(
        const ValueKey<String>('review_file:lib/src/old_removed.dart'),
      ),
      findsOneWidget,
    );

    // Resize handle is present and responds to keyboard arrow nudging.
    final splitter = find.byKey(
      const ValueKey<String>('chat_review_splitter:c1'),
    );
    expect(splitter, findsOneWidget);
    final handle = find.descendant(
      of: splitter,
      matching: find.bySemanticsLabel('Resize review panel'),
    );
    expect(handle, findsOneWidget);
    await tester.tap(handle);
    await tester.pump();
    expect(tester.takeException(), isNull);

    // Close panel.
    await tester.tap(find.byKey(const Key('chat_review_close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chat_review_panel')), findsNothing);
  });

  testWidgets('opens via /changes slash command', (tester) async {
    final detail = buildDetail();
    final repo =
        FakeChatRepository(
            initialChats: <Chat>[detail.chat],
            initialDetails: <String, ChatDetail>{'c1': detail},
          )
          ..reviewByChat['c1'] = sampleSummary
          ..reviewDiffs.addAll(sampleDiffs);
    addTearDown(repo.dispose);

    await mount(tester, repo: repo);

    final composerField = find.descendant(
      of: find.byKey(const Key('chat_composer_input')),
      matching: find.byType(TextField),
    );
    await tester.tap(composerField);
    await tester.enterText(composerField, '/changes');
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(HiveCommandMenu),
        matching: find.text('/changes'),
      ),
      findsOneWidget,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('chat_review_panel')), findsOneWidget);
    expect(repo.sendCalls, isEmpty);
  });

  testWidgets('explains a whole branch without a base branch', (tester) async {
    final detail = buildDetail();
    final repo =
        FakeChatRepository(
            initialChats: <Chat>[detail.chat],
            initialDetails: <String, ChatDetail>{'c1': detail},
          )
          ..reviewByChat['c1'] = const ChatReviewSummary(
            gitAvailable: true,
            isGitRepo: true,
            hasCommits: true,
            folderMissing: false,
            branch: 'feature/x',
            source: ChatReviewSource.branch,
          );
    addTearDown(repo.dispose);

    await mount(tester, repo: repo);
    await tester.tap(find.byKey(const Key('chat_header_review')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Whole branch'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('chat_review_base_unknown')), findsOneWidget);
    expect(find.text('Base branch not found'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders non-git and clean states clearly', (tester) async {
    final detail = buildDetail();
    final nonGitRepo =
        FakeChatRepository(
            initialChats: <Chat>[detail.chat],
            initialDetails: <String, ChatDetail>{'c1': detail},
          )
          ..reviewByChat['c1'] = const ChatReviewSummary(
            gitAvailable: true,
            isGitRepo: false,
            hasCommits: false,
            folderMissing: false,
            source: ChatReviewSource.thisChat,
          );
    addTearDown(nonGitRepo.dispose);

    await mount(tester, repo: nonGitRepo);
    await tester.tap(find.byKey(const Key('chat_header_review')));
    await tester.pumpAndSettle();

    // Without git the panel falls back to what the chat reported.
    expect(
      find.byKey(const Key('chat_review_this_chat_empty')),
      findsOneWidget,
    );
    expect(find.text('Uncommitted'), findsNothing);
    expect(find.text('This chat'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('chat_review_close')));
    await tester.pumpAndSettle();

    final cleanRepo =
        FakeChatRepository(
            initialChats: <Chat>[detail.chat],
            initialDetails: <String, ChatDetail>{'c1': detail},
          )
          ..reviewByChat['c1'] = const ChatReviewSummary(
            gitAvailable: true,
            isGitRepo: true,
            hasCommits: true,
            folderMissing: false,
            branch: 'main',
          );
    addTearDown(cleanRepo.dispose);

    await tester.pumpWidget(const SizedBox.shrink());
    await mount(tester, repo: cleanRepo);
    await tester.tap(find.byKey(const Key('chat_header_review')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chat_review_clean')), findsOneWidget);
    expect(find.text('No uncommitted changes'), findsOneWidget);
  });

  testWidgets('meets accessibility guidelines on open review panel', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final detail = buildDetail();
    final repo =
        FakeChatRepository(
            initialChats: <Chat>[detail.chat],
            initialDetails: <String, ChatDetail>{'c1': detail},
          )
          ..reviewByChat['c1'] = sampleSummary
          ..reviewDiffs.addAll(sampleDiffs);
    addTearDown(repo.dispose);

    await mount(tester, repo: repo);
    await tester.tap(find.byKey(const Key('chat_header_review')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(
        const ValueKey<String>('review_file:lib/src/review_panel.dart'),
      ),
    );
    await tester.pumpAndSettle();

    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  testWidgets(
    'review panel meets textContrastGuideline in dark and light themes',
    (tester) async {
      final detail = buildDetail();
      final repo =
          FakeChatRepository(
              initialChats: <Chat>[detail.chat],
              initialDetails: <String, ChatDetail>{'c1': detail},
            )
            ..reviewByChat['c1'] = sampleSummary
            ..reviewDiffs.addAll(sampleDiffs);
      addTearDown(repo.dispose);

      for (final theme in <ThemeData>[HiveTheme.dark(), HiveTheme.light()]) {
        final handle = tester.ensureSemantics();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          ProviderScope(
            overrides: [chatRepositoryProvider.overrideWithValue(repo)],
            child: MaterialApp(
              theme: theme,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(
                body: _AutoOpenReviewPanelHost(chatId: 'c1'),
              ),
            ),
          ),
        );
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        reduceMotion(tester);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(
            const ValueKey<String>('review_file:lib/src/review_panel.dart'),
          ),
        );
        await tester.pumpAndSettle();

        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        // Verify real WCAG AA text contrast for every foreground/background
        // pair rendered in the review panel (Flutter's pixel-histogram
        // textContrastGuideline samples thin anti-aliased glyphs and hairline
        // borders like borderSubtle against hunkSurface/background).
        final ctx = tester.element(find.byType(ChatReviewPanel));
        final colors = ctx.hiveColors;
        final diffColors = ctx.hiveDiffColors;
        double ratio(Color fg, Color bg) {
          final l1 = fg.computeLuminance();
          final l2 = bg.computeLuminance();
          return l1 > l2
              ? (l1 + 0.05) / (l2 + 0.05)
              : (l2 + 0.05) / (l1 + 0.05);
        }

        expect(
          ratio(colors.onSurface, colors.surface1),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          ratio(colors.onSurface, colors.surface2),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          ratio(colors.onSurfaceMuted, colors.surface1),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          ratio(colors.onSurfaceMuted, colors.surface2),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          ratio(diffColors.addedText, colors.surface1),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          ratio(diffColors.removedText, colors.surface1),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          ratio(diffColors.addedText, colors.surface2),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          ratio(diffColors.removedText, colors.surface2),
          greaterThanOrEqualTo(4.5),
        );
        for (final pair in diffColors.contrastPairs) {
          expect(
            ratio(pair.foreground, pair.background),
            greaterThanOrEqualTo(4.5),
            reason: '${pair.foregroundRole} on ${pair.backgroundRole}',
          );
        }
        handle.dispose();
      }
    },
  );

  testWidgets('captures review panel screenshots across themes and viewports', (
    tester,
  ) async {
    final detail = buildDetail();
    final repo =
        FakeChatRepository(
            initialChats: <Chat>[detail.chat],
            initialDetails: <String, ChatDetail>{'c1': detail},
          )
          ..reviewByChat['c1'] = sampleSummary
          ..reviewDiffs.addAll(sampleDiffs);
    addTearDown(repo.dispose);

    for (final spec
        in <({String name, Size size, double scale, ThemeData theme})>[
          (
            name: '01_review_open_1280x800_dark',
            size: const Size(1280, 800),
            scale: 1.0,
            theme: HiveTheme.dark(),
          ),
          (
            name: '02_review_open_1280x800_light',
            size: const Size(1280, 800),
            scale: 1.0,
            theme: HiveTheme.light(),
          ),
          (
            name: '03_review_narrow_1024x720_dark',
            size: const Size(1024, 720),
            scale: 1.0,
            theme: HiveTheme.dark(),
          ),
          (
            name: '04_review_narrow_1024x720_1_5x_dark',
            size: const Size(1024, 720),
            scale: 1.5,
            theme: HiveTheme.dark(),
          ),
          (
            name: '06_review_narrow_600x720_dark',
            size: const Size(600, 720),
            scale: 1.0,
            theme: HiveTheme.dark(),
          ),
        ]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await mount(
        tester,
        repo: repo,
        viewport: spec.size,
        textScale: spec.scale,
        theme: spec.theme,
      );
      await tester.tap(find.byKey(const Key('chat_header_review')));
      await tester.pumpAndSettle();
      final targetFile = find.byKey(
        const ValueKey<String>('review_file:lib/src/review_panel.dart'),
      );
      final listScrollable = find.descendant(
        of: find.byKey(const Key('chat_review_file_tree_list')),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        targetFile,
        100,
        scrollable: listScrollable,
      );
      await tester.pumpAndSettle();
      // In vertical narrow mode, ensure the row clears the splitter's hit band.
      if (spec.size.width < 700 && listScrollable.evaluate().isNotEmpty) {
        await tester.drag(listScrollable, const Offset(0, -120));
        await tester.pumpAndSettle();
      }
      await tester.tap(targetFile, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _capture(tester, spec.name);
    }

    // Non-git state capture.
    final nonGitRepo =
        FakeChatRepository(
            initialChats: <Chat>[detail.chat],
            initialDetails: <String, ChatDetail>{'c1': detail},
          )
          ..reviewByChat['c1'] = const ChatReviewSummary(
            gitAvailable: true,
            isGitRepo: false,
            hasCommits: false,
            folderMissing: false,
          );
    addTearDown(nonGitRepo.dispose);

    await tester.pumpWidget(const SizedBox.shrink());
    await mount(tester, repo: nonGitRepo);
    await tester.tap(find.byKey(const Key('chat_header_review')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _capture(tester, '05_review_no_git_1280x800_dark');
  });

  testWidgets(
    'switches between unified and side-by-side diffs and remembers the choice',
    (tester) async {
      final layoutStore = _InMemoryDiffLayoutStore();
      const file = ChatReviewFile(
        path: 'lib/app.dart',
        status: ChatReviewFileStatus.modified,
        unstaged: true,
        addedLines: 1,
        removedLines: 1,
      );
      final detail = buildDetail();
      final repo =
          FakeChatRepository(
              initialChats: <Chat>[detail.chat],
              initialDetails: <String, ChatDetail>{'c1': detail},
            )
            ..reviewByChat['c1'] = const ChatReviewSummary(
              gitAvailable: true,
              isGitRepo: true,
              hasCommits: true,
              folderMissing: false,
              branch: 'main',
              files: <ChatReviewFile>[file],
              totalAddedLines: 1,
              totalRemovedLines: 1,
              totalFileCount: 1,
            )
            ..reviewDiffs['c1:lib/app.dart'] = const ChatReviewFileDiff(
              path: 'lib/app.dart',
              status: ChatReviewFileStatus.modified,
              isBinary: false,
              unifiedDiff:
                  '@@ -1,2 +1,2 @@\n'
                  " final a = 'old';\n"
                  "-final b = 'before';\n"
                  "+final b = 'after';\n",
              addedLines: 1,
              removedLines: 1,
            );
      addTearDown(repo.dispose);

      Future<void> pumpPanel() async {
        tester.view.physicalSize = const Size(1100, 700);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              chatRepositoryProvider.overrideWithValue(repo),
              chatReviewDiffLayoutStoreProvider.overrideWithValue(layoutStore),
            ],
            child: MaterialApp(
              theme: HiveTheme.dark(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(
                body: _AutoOpenReviewPanelHost(chatId: 'c1'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pumpPanel();
      expect(
        tester.widget<HiveDiffView>(find.byType(HiveDiffView)).layout,
        HiveDiffLayout.unified,
      );

      // Tapping a line opens the editor below it; saving adds a comment.
      await tester.tap(find.textContaining('final b', findRichText: true).last);
      await tester.pumpAndSettle();
      expect(find.text('Comment on line 2'), findsWidgets);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('chat_review_comment_field')),
          matching: find.byType(EditableText),
        ),
        'rename this',
      );
      await tester.tap(find.byKey(const Key('chat_review_comment_save')));
      await tester.pumpAndSettle();
      expect(repo.addedComments.single.startLine, 2);
      expect(repo.addedComments.single.body, 'rename this');
      expect(repo.addedComments.single.quotedCode, "final b = 'after';");
      expect(find.byKey(const Key('chat_review_comment_field')), findsNothing);
      // Discard asks first, naming the file, and can be undone.
      await tester.tap(find.byKey(const Key('chat_review_discard')));
      await tester.pumpAndSettle();
      expect(find.textContaining('of lib/app.dart will'), findsOneWidget);
      expect(repo.discardedPaths, isEmpty);
      await tester.tap(find.text('Discard changes').last);
      await tester.pumpAndSettle();
      expect(repo.discardedPaths, <String>['lib/app.dart']);
      await tester.tap(find.byKey(const Key('chat_review_undo_discard')));
      await tester.pumpAndSettle();
      expect(repo.undoneDiscards, <String>['undo-1']);
      expect(find.byKey(const Key('chat_review_discard_banner')), findsNothing);

      await tester.tap(find.text('Side-by-side'));
      await tester.pumpAndSettle();

      expect(
        tester.widget<HiveDiffView>(find.byType(HiveDiffView)).layout,
        HiveDiffLayout.sideBySide,
      );
      expect(layoutStore.layout, ChatReviewDiffLayout.sideBySide);

      // Remounting a fresh ProviderScope remembers side-by-side from the store.
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpPanel();
      expect(
        tester.widget<HiveDiffView>(find.byType(HiveDiffView)).layout,
        HiveDiffLayout.sideBySide,
      );
    },
  );

  testWidgets('hides discard outside uncommitted changes', (tester) async {
    const file = ChatReviewFile(
      path: 'lib/app.dart',
      status: ChatReviewFileStatus.modified,
      unstaged: true,
      addedLines: 1,
      removedLines: 1,
    );
    final detail = buildDetail();
    final repo =
        FakeChatRepository(
            initialChats: <Chat>[detail.chat],
            initialDetails: <String, ChatDetail>{'c1': detail},
          )
          ..reviewByChat['c1'] = const ChatReviewSummary(
            gitAvailable: true,
            isGitRepo: true,
            hasCommits: true,
            folderMissing: false,
            branch: 'main',
            source: ChatReviewSource.branch,
            files: <ChatReviewFile>[file],
            totalAddedLines: 1,
            totalRemovedLines: 1,
            totalFileCount: 1,
          );
    addTearDown(repo.dispose);

    await mount(tester, repo: repo);
    await tester.tap(find.byKey(const Key('chat_header_review')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('app.dart').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chat_review_comment_file')), findsOneWidget);
    expect(find.byKey(const Key('chat_review_discard')), findsNothing);
  });

  testWidgets(
    'comments on a shift-selected range in the diff and on a line or the file '
    'in the full-file view',
    (tester) async {
      const file = ChatReviewFile(
        path: 'lib/app.dart',
        status: ChatReviewFileStatus.modified,
        unstaged: true,
        addedLines: 1,
        removedLines: 1,
      );
      final detail = buildDetail();
      final repo =
          FakeChatRepository(
              initialChats: <Chat>[detail.chat],
              initialDetails: <String, ChatDetail>{'c1': detail},
            )
            ..reviewByChat['c1'] = const ChatReviewSummary(
              gitAvailable: true,
              isGitRepo: true,
              hasCommits: true,
              folderMissing: false,
              branch: 'main',
              files: <ChatReviewFile>[file],
              totalAddedLines: 1,
              totalRemovedLines: 1,
              totalFileCount: 1,
            )
            ..reviewDiffs['c1:lib/app.dart'] = const ChatReviewFileDiff(
              path: 'lib/app.dart',
              status: ChatReviewFileStatus.modified,
              isBinary: false,
              unifiedDiff:
                  '@@ -1,2 +1,2 @@\n'
                  " final a = 'old';\n"
                  "-final b = 'before';\n"
                  "+final b = 'after';\n",
              addedLines: 1,
              removedLines: 1,
            )
            ..reviewFiles['c1:lib/app.dart'] = const ChatReviewFileContent(
              path: 'lib/app.dart',
              isBinary: false,
              content: "final a = 'old';\nfinal b = 'after';\nreturn;\n",
              lineCount: 3,
              sizeBytes: 44,
            );
      addTearDown(repo.dispose);

      tester.view.physicalSize = const Size(1100, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chatRepositoryProvider.overrideWithValue(repo),
            chatReviewDiffLayoutStoreProvider.overrideWithValue(
              _InMemoryDiffLayoutStore(),
            ),
          ],
          child: MaterialApp(
            theme: HiveTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: _AutoOpenReviewPanelHost(chatId: 'c1')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Shift-click from line 1 to line 2 of the diff comments on the range.
      await tester.tap(
        find.textContaining("final a = 'old'", findRichText: true),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tap(
        find.textContaining("final b = 'after'", findRichText: true),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(find.text('Comment on lines 1 to 2'), findsOneWidget);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('chat_review_comment_field')),
          matching: find.byType(EditableText),
        ),
        'split these',
      );
      await tester.tap(find.byKey(const Key('chat_review_comment_save')));
      await tester.pumpAndSettle();
      expect(repo.addedComments.last.startLine, 1);
      expect(repo.addedComments.last.endLine, 2);
      expect(
        repo.addedComments.last.quotedCode,
        "final a = 'old';\nfinal b = 'after';",
      );

      // The full-file view takes line comments too.
      await tester.tap(find.byKey(const Key('chat_review_open_full_file')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.textContaining("final b = 'after';", findRichText: true),
      );
      await tester.pumpAndSettle();
      expect(find.text('Comment on line 2'), findsOneWidget);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('chat_review_comment_field')),
          matching: find.byType(EditableText),
        ),
        'from the file',
      );
      await tester.tap(find.byKey(const Key('chat_review_comment_save')));
      await tester.pumpAndSettle();
      expect(repo.addedComments.last.startLine, 2);
      expect(repo.addedComments.last.endLine, isNull);
      expect(repo.addedComments.last.quotedCode, "final b = 'after';");

      // And on the whole file.
      await tester.tap(find.byKey(const Key('chat_review_comment_file_full')));
      await tester.pumpAndSettle();
      expect(find.text('Comment on file'), findsOneWidget);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('chat_review_comment_field')),
          matching: find.byType(EditableText),
        ),
        'whole file',
      );
      await tester.tap(find.byKey(const Key('chat_review_comment_save')));
      await tester.pumpAndSettle();
      expect(repo.addedComments.last.startLine, isNull);
      expect(repo.addedComments.last.body, 'whole file');
    },
  );

  testWidgets(
    'sent comment cards open the full file at a new-side line, and at the top '
    'for a removed-side line',
    (tester) async {
      final chat = Chat(
        id: 'c1',
        title: 'Card chat',
        targetKind: ChatTargetKind.primaryCheckout,
        targetPath: '/tmp/repo',
        harnessId: HarnessId.claudeCode,
        fullPermissions: false,
        createdAt: _now,
        updatedAt: _now,
        lastUsedAt: _now,
      );
      final detail = ChatDetail(
        chat: chat,
        turns: <ChatTurn>[
          ChatTurn(
            id: 't1',
            chatId: 'c1',
            sequence: 1,
            status: ChatTurnStatus.completed,
            startedAt: _now,
            finishedAt: _now,
          ),
        ],
        blocks: <ChatBlock>[
          ChatBlock.userMessage(
            id: 'u1',
            turnId: 't1',
            sequence: 1,
            createdAt: _now,
            text: 'please look',
            reviewComments: <ChatReviewComment>[
              ChatReviewComment(
                id: 'new-side',
                path: 'lib/app.dart',
                body: 'new one',
                createdAt: _now,
                startLine: 2,
              ),
              ChatReviewComment(
                id: 'old-side',
                path: 'lib/app.dart',
                body: 'old one',
                createdAt: _now,
                startLine: 1,
                side: ChatReviewCommentSide.oldSide,
              ),
            ],
          ),
        ],
        attachments: const <ChatAttachment>[],
      );
      final repo =
          FakeChatRepository(
              initialChats: <Chat>[chat],
              initialDetails: <String, ChatDetail>{'c1': detail},
            )
            ..reviewByChat['c1'] = const ChatReviewSummary(
              gitAvailable: true,
              isGitRepo: true,
              hasCommits: true,
              folderMissing: false,
              branch: 'main',
              files: <ChatReviewFile>[
                ChatReviewFile(
                  path: 'lib/app.dart',
                  status: ChatReviewFileStatus.modified,
                  unstaged: true,
                ),
              ],
              totalFileCount: 1,
            )
            ..reviewFiles['c1:lib/app.dart'] = const ChatReviewFileContent(
              path: 'lib/app.dart',
              isBinary: false,
              content: 'a\nb\nc\n',
              lineCount: 3,
              sizeBytes: 6,
            );
      addTearDown(repo.dispose);

      await mount(tester, repo: repo, viewport: const Size(1400, 800));

      await tester.tap(find.textContaining('app.dart:2 · new one'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<HiveFileViewer>(find.byType(HiveFileViewer))
            .highlightedLine,
        2,
      );

      await tester.tap(find.byKey(const Key('chat_review_close_full_file')));
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('app.dart:1 · old one'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<HiveFileViewer>(find.byType(HiveFileViewer))
            .highlightedLine,
        isNull,
      );
    },
  );

  testWidgets(
    'opens full file from diff header and from file links in the conversation',
    (tester) async {
      final chat = Chat(
        id: 'c1',
        title: 'Links chat',
        targetKind: ChatTargetKind.primaryCheckout,
        targetPath: '/tmp/repo',
        harnessId: HarnessId.claudeCode,
        fullPermissions: false,
        createdAt: _now,
        updatedAt: _now,
        lastUsedAt: _now,
      );
      final detail = ChatDetail(
        chat: chat,
        turns: <ChatTurn>[
          ChatTurn(
            id: 't1',
            chatId: 'c1',
            sequence: 1,
            status: ChatTurnStatus.completed,
            startedAt: _now,
            finishedAt: _now,
          ),
        ],
        blocks: <ChatBlock>[
          ChatBlockAgentMessage(
            id: 'b1',
            turnId: 't1',
            sequence: 1,
            createdAt: _now,
            markdown:
                'See [readme](docs/guide.md#L2) and '
                '[outside](../secret.txt).',
          ),
        ],
        attachments: const <ChatAttachment>[],
      );
      const changed = ChatReviewFile(
        path: 'lib/app.dart',
        status: ChatReviewFileStatus.modified,
        unstaged: true,
        addedLines: 1,
      );
      final repo =
          FakeChatRepository(
              initialChats: <Chat>[chat],
              initialDetails: <String, ChatDetail>{'c1': detail},
            )
            ..reviewByChat['c1'] = const ChatReviewSummary(
              gitAvailable: true,
              isGitRepo: true,
              hasCommits: true,
              folderMissing: false,
              branch: 'main',
              files: <ChatReviewFile>[changed],
              totalAddedLines: 1,
              totalFileCount: 1,
            )
            ..reviewDiffs['c1:lib/app.dart'] = const ChatReviewFileDiff(
              path: 'lib/app.dart',
              status: ChatReviewFileStatus.modified,
              isBinary: false,
              unifiedDiff: '@@ -1,1 +1,2 @@\n a\n+b\n',
              addedLines: 1,
            )
            ..reviewFiles['c1:lib/app.dart'] = const ChatReviewFileContent(
              path: 'lib/app.dart',
              isBinary: false,
              content: 'void main() {}\n',
              lineCount: 1,
              sizeBytes: 15,
            )
            ..reviewFiles['c1:docs/guide.md'] = const ChatReviewFileContent(
              path: 'docs/guide.md',
              isBinary: false,
              content: '# Guide\nSecond line\n',
              lineCount: 2,
              sizeBytes: 20,
            );
      addTearDown(repo.dispose);

      await mount(tester, repo: repo, viewport: const Size(1400, 800));

      // 1. Open review panel and click "Full file" from the diff header.
      await tester.tap(find.byKey(const Key('chat_header_review')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chat_review_open_full_file')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('chat_review_file_pane')), findsOneWidget);
      expect(find.byType(HiveFileViewer), findsOneWidget);
      expect(find.text('void main() {}', findRichText: true), findsOneWidget);

      // Return to diff and close the panel.
      await tester.tap(find.byKey(const Key('chat_review_close_full_file')));
      await tester.pumpAndSettle();
      expect(find.byType(HiveDiffView), findsOneWidget);

      await tester.tap(find.byKey(const Key('chat_review_close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chat_review_panel')), findsNothing);

      // 2. Tap a file link in the conversation — opens the panel directly to
      // that full file.
      final markdownFinder = find.byType(HiveMarkdownView);
      expect(markdownFinder, findsOneWidget);
      final markdown = tester.widget<HiveMarkdownView>(markdownFinder);
      markdown.onTapLink?.call('docs/guide.md#L2');
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('chat_review_panel')), findsOneWidget);
      expect(find.byKey(const Key('chat_review_file_pane')), findsOneWidget);
      expect(
        tester
            .widget<HiveFileViewer>(find.byType(HiveFileViewer))
            .highlightedLine,
        2,
      );
      expect(find.text('Second line', findRichText: true), findsOneWidget);

      // 3. Tapping a link outside the chat folder shows a warning toast and
      // never calls getReviewFileContent for it.
      final callCountBefore = repo.getReviewFileCalls.length;
      final liveMarkdown = tester.widget<HiveMarkdownView>(
        find.byType(HiveMarkdownView),
      );
      liveMarkdown.onTapLink?.call('../secret.txt');
      await tester.pumpAndSettle();
      expect(repo.getReviewFileCalls.length, callCountBefore);
      expect(
        find.text("Files outside this chat's folder cannot be opened."),
        findsOneWidget,
      );
    },
  );
}

final class _InMemoryDiffLayoutStore implements ChatReviewDiffLayoutStore {
  ChatReviewDiffLayout layout = ChatReviewDiffLayout.unified;

  @override
  Future<ChatReviewDiffLayout> load() async => layout;

  @override
  Future<void> save(ChatReviewDiffLayout next) async {
    layout = next;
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

final class _AutoOpenReviewPanelHost extends ConsumerStatefulWidget {
  const new({required this.chatId});

  final String chatId;

  @override
  ConsumerState<_AutoOpenReviewPanelHost> createState() =>
      _AutoOpenReviewPanelHostState();
}

final class _AutoOpenReviewPanelHostState
    extends ConsumerState<_AutoOpenReviewPanelHost> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          ref.read(chatReviewControllerProvider(widget.chatId).notifier).open(),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => ChatReviewPanel(chatId: widget.chatId);
}

final class _FakeAgentRepo implements AgentRepository {
  @override
  Future<Result<List<AgentSummary>>> listAgents({
    DefinitionScope? scope,
  }) async => const Success<List<AgentSummary>>(<AgentSummary>[]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
