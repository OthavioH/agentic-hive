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
import 'package:agentic_hive_frontend/domain/chats/chat_attachment_drafts.dart';
import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_selection_store.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_composer_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/new_chat_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/pages/chat_page.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_composer_bar.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_workspace_menu.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/new_chat_welcome.dart';
import 'package:agentic_hive_frontend/presentation/workflows/controllers/model_catalog_controller.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/workspace_registry_controller.dart';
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

const String _defaultGalleryDir =
    'test/presentation/chats/gallery_composer_styled';
const String _envCaptureDir = String.fromEnvironment('HIVE_CAPTURE_DIR');
const ValueKey<String> _boundaryKey = ValueKey<String>(
  'composer_gallery_boundary',
);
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

Future<void> _capture(WidgetTester tester, String fileName) async {
  final dir = _envCaptureDir.isNotEmpty ? _envCaptureDir : _defaultGalleryDir;
  Directory(dir).createSync(recursive: true);
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_boundaryKey),
  );
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  });
  File(p.join(dir, '$fileName.png')).writeAsBytesSync(bytes!);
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

  List<Workspace> defaultWorkspaces({String? firstName}) => <Workspace>[
    Workspace(
      id: 'ws-1',
      name: firstName ?? 'agentic-hive',
      rootPath: '/Users/ots/src/agentic-hive',
      isGit: true,
      createdAt: _now,
      updatedAt: _now,
    ),
    Workspace(
      id: 'ws-2',
      name: 'docs-site',
      rootPath: '/Users/ots/src/docs-site',
      isGit: true,
      createdAt: _now,
      updatedAt: _now,
    ),
  ];

  List<HarnessInfo> defaultHarnesses() => <HarnessInfo>[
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
    HarnessInfo(
      id: HarnessId.geminiCli,
      displayName: 'Gemini CLI',
      status: HarnessStatus.ready,
      checkedAt: _now,
      adapterStatus: HarnessAdapterStatus.acpInUse,
    ),
  ];

  Future<ProviderContainer> mountScene(
    WidgetTester tester, {
    required Size size,
    required ThemeData theme,
    double textScale = 1.0,
    Widget? home,
    bool offline = false,
    FakeChatRepository? chatRepo,
    FakeModelCatalogRepository? catalogRepo,
    List<Workspace>? workspaces,
    String? initialWorkspaceId = 'ws-1',
    List<Worktree>? worktrees,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final container = ProviderContainer(
      overrides: [
        backendClientProvider.overrideWithValue(
          _FakeBackendClient(offline: offline),
        ),
        chatRepositoryProvider.overrideWithValue(
          chatRepo ?? FakeChatRepository(),
        ),
        attachmentInputSourceProvider.overrideWithValue(
          FakeAttachmentInputSource(),
        ),
        workspaceRepositoryProvider.overrideWithValue(
          _FakeWorkspaceRepo(
            workspaces ?? defaultWorkspaces(),
            worktrees:
                worktrees ??
                const <Worktree>[
                  Worktree(
                    id: primaryWorktreeId,
                    name: 'agentic-hive',
                    path: '/Users/ots/src/agentic-hive',
                    branch: 'main',
                    isPrimary: true,
                    hasUncommittedChanges: false,
                  ),
                  Worktree(
                    id: 'wt-1',
                    name: 'wt-1',
                    path: '/tmp/wt-1',
                    branch: 'feat/composer',
                    isPrimary: false,
                    hasUncommittedChanges: false,
                  ),
                  Worktree(
                    id: 'wt-2',
                    name: 'wt-2',
                    path: '/tmp/wt-2',
                    branch: 'fix/tokens',
                    isPrimary: false,
                    hasUncommittedChanges: false,
                  ),
                ],
          ),
        ),
        workspaceSelectionStoreProvider.overrideWithValue(
          _FakeSelectionStore(initialWorkspaceId),
        ),
        harnessRepositoryProvider.overrideWithValue(
          _FakeHarnessRepo(defaultHarnesses()),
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
          catalogRepo ?? FakeModelCatalogRepository(),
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
            home: Scaffold(body: home ?? const ChatPage()),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(HiveMotionTokens.standard.short);
    return container;
  }

  Future<void> openSubmenu(WidgetTester tester, String label) async {
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    await gesture.moveTo(tester.getCenter(find.text(label)));
    await tester.pumpAndSettle();
    await gesture.removePointer();
    await tester.pumpAndSettle();
  }

  group('Composer menus wireframe gallery', () {
    for (final vp in viewports) {
      testWidgets('captures all 23 states at ${vp.label}', (tester) async {
        // 01 new_chat_default_workspace
        await mountScene(tester, size: vp.size, theme: vp.theme());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '01_new_chat_default_workspace_${vp.label}');

        // 02 new_chat_global
        var c = await mountScene(tester, size: vp.size, theme: vp.theme());
        await tester.pumpAndSettle();
        await c
            .read(workspaceRegistryControllerProvider.notifier)
            .selectGlobal();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '02_new_chat_global_${vp.label}');

        // 03 new_chat_loading (draft null, controls disabled)
        await mountScene(
          tester,
          size: vp.size,
          theme: vp.theme(),
          home: NewChatWelcome(draft: null, offline: false, onStart: (_, _) {}),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '03_new_chat_loading_${vp.label}');

        // 04 new_chat_invalid_attachment
        c = await mountScene(tester, size: vp.size, theme: vp.theme());
        await tester.pumpAndSettle();
        c
            .read(chatComposerControllerProvider('new').notifier)
            .setAttachmentError(ChatAttachmentRejection.otherTooLarge);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '04_new_chat_invalid_attachment_${vp.label}');

        // 05 new_chat_sending
        await mountScene(
          tester,
          size: vp.size,
          theme: vp.theme(),
          home: NewChatWelcome(
            draft: const NewChatDraft(
              workspaceId: 'ws-1',
              targetKind: NewChatTargetKind.primary,
              harnessId: HarnessId.claudeCode,
              model: 'claude-sonnet-4-6',
              fullPermissions: false,
              isStarting: true,
            ),
            offline: false,
            onStart: (_, _) {},
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        await _capture(tester, '05_new_chat_sending_${vp.label}');

        // 06 new_chat_create_error
        await mountScene(
          tester,
          size: vp.size,
          theme: vp.theme(),
          home: NewChatWelcome(
            draft: const NewChatDraft(
              workspaceId: 'ws-1',
              targetKind: NewChatTargetKind.primary,
              harnessId: HarnessId.claudeCode,
              model: 'claude-sonnet-4-6',
              fullPermissions: false,
              startError: NetworkFailure('Backend unreachable'),
            ),
            offline: false,
            onStart: (_, _) {},
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '06_new_chat_create_error_${vp.label}');

        // 07 new_chat_offline
        await mountScene(
          tester,
          size: vp.size,
          theme: vp.theme(),
          offline: true,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '07_new_chat_offline_${vp.label}');

        // 08 model_menu_open
        await mountScene(tester, size: vp.size, theme: vp.theme());
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('chat_model_chip')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '08_model_menu_open_${vp.label}');

        // 09 model_menu_locked
        await mountScene(
          tester,
          size: vp.size,
          theme: vp.theme(),
          home: Center(
            child: ChatComposerBar(
              chatKey: 'c1',
              workspaceId: 'ws-1',
              harnessId: HarnessId.claudeCode,
              model: 'claude-sonnet-4-6',
              effort: 'high',
              agentId: null,
              fullPermissions: false,
              locked: true,
              isTurnActive: true,
              isSending: false,
              isStopping: false,
              offline: false,
              readOnly: false,
              hintText: 'Message…',
              onHarnessChanged: (_) {},
              onModelEffortChanged: (_, _) {},
              onAgentChanged: (_) {},
              onFullPermissionsChanged: (_) {},
              onSend: (_, _) async => true,
              onStop: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('chat_model_chip')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '09_model_menu_locked_${vp.label}');

        // 10 model_submenu_loading
        await mountScene(
          tester,
          size: vp.size,
          theme: vp.theme(),
          catalogRepo: FakeModelCatalogRepository(
            pendingCompleters: <String, Completer<ModelCatalogResponse>>{
              NodeTypeId.claudeCode: Completer<ModelCatalogResponse>(),
            },
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('chat_model_chip')));
        await tester.pumpAndSettle();
        await tester.pump(HiveMotionTokens.standard.short);
        await tester.tap(find.text('Model'));
        await tester.pump();
        await tester.pump(HiveMotionTokens.standard.short);
        expect(tester.takeException(), isNull);
        await _capture(tester, '10_model_submenu_loading_${vp.label}');

        // 11 model_submenu_no_catalog
        await mountScene(
          tester,
          size: vp.size,
          theme: vp.theme(),
          chatRepo: FakeChatRepository(
            initialPreset: const ChatPreset(
              harnessId: HarnessId.codex,
              fullPermissions: false,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('chat_model_chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Model'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '11_model_submenu_no_catalog_${vp.label}');

        // 12 model_submenu_empty_search
        await mountScene(tester, size: vp.size, theme: vp.theme());
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('chat_model_chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Model'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).last, 'zzz');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '12_model_submenu_empty_search_${vp.label}');

        // 13 effort_submenu_short (<= 5)
        await mountScene(
          tester,
          size: vp.size,
          theme: vp.theme(),
          chatRepo: FakeChatRepository(
            initialPreset: const ChatPreset(
              harnessId: HarnessId.claudeCode,
              effort: 'high',
              fullPermissions: false,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('chat_effort_chip')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '13_effort_submenu_short_${vp.label}');

        // 14 effort_submenu (> 5)
        await mountScene(
          tester,
          size: vp.size,
          theme: vp.theme(),
          catalogRepo: FakeModelCatalogRepository(
            responses: <String, ModelCatalogResponse>{
              NodeTypeId.claudeCode: const ModelCatalogResponse.available(
                catalog: ModelCatalog(
                  nodeType: NodeTypeId.claudeCode,
                  defaultModelId: 'claude-sonnet-4-6',
                  models: <CatalogModel>[
                    CatalogModel(
                      id: 'claude-sonnet-4-6',
                      label: 'Claude Sonnet 4.6',
                      levels: <EffortLevel>[
                        EffortLevel(id: 'l1', label: 'Minimal'),
                        EffortLevel(id: 'l2', label: 'Low'),
                        EffortLevel(id: 'l3', label: 'Medium'),
                        EffortLevel(id: 'l4', label: 'High'),
                        EffortLevel(id: 'l5', label: 'Max'),
                      ],
                    ),
                  ],
                ),
              ),
            },
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('chat_effort_chip')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '14_effort_submenu_${vp.label}');

        // 15 effort_unsupported (Gemini CLI)
        await mountScene(
          tester,
          size: vp.size,
          theme: vp.theme(),
          chatRepo: FakeChatRepository(
            initialPreset: const ChatPreset(
              harnessId: HarnessId.geminiCli,
              fullPermissions: false,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('chat_model_chip')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '15_effort_unsupported_${vp.label}');

        // 16 effort_not_offered
        await mountScene(
          tester,
          size: vp.size,
          theme: vp.theme(),
          chatRepo: FakeChatRepository(
            initialPreset: const ChatPreset(
              harnessId: HarnessId.claudeCode,
              model: 'claude-sonnet-4-6',
              effort: 'ultra',
              fullPermissions: false,
            ),
          ),
          catalogRepo: FakeModelCatalogRepository(
            responses: <String, ModelCatalogResponse>{
              NodeTypeId.claudeCode: const ModelCatalogResponse.available(
                catalog: ModelCatalog(
                  nodeType: NodeTypeId.claudeCode,
                  defaultModelId: 'claude-sonnet-4-6',
                  models: <CatalogModel>[
                    CatalogModel(
                      id: 'claude-sonnet-4-6',
                      label: 'Claude Sonnet 4.6',
                      levels: <EffortLevel>[
                        EffortLevel(id: 'l1', label: 'Low'),
                        EffortLevel(id: 'l2', label: 'Medium'),
                        EffortLevel(id: 'l3', label: 'High'),
                        EffortLevel(id: 'l4', label: 'XHigh'),
                        EffortLevel(id: 'l5', label: 'Max'),
                      ],
                    ),
                  ],
                ),
              ),
            },
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('chat_effort_chip')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '16_effort_not_offered_${vp.label}');

        // 17 workspace_menu_open
        await mountScene(tester, size: vp.size, theme: vp.theme());
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('chat_workspace_chip')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '17_workspace_menu_open_${vp.label}');

        // 18 workspace_menu_global
        c = await mountScene(tester, size: vp.size, theme: vp.theme());
        await tester.pumpAndSettle();
        await c
            .read(workspaceRegistryControllerProvider.notifier)
            .selectGlobal();
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('chat_workspace_chip')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '18_workspace_menu_global_${vp.label}');

        // 19 existing_worktree_submenu
        await mountScene(tester, size: vp.size, theme: vp.theme());
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('chat_workspace_chip')));
        await tester.pumpAndSettle();
        await openSubmenu(tester, 'Existing worktree');
        expect(tester.takeException(), isNull);
        await _capture(tester, '19_existing_worktree_submenu_${vp.label}');

        // 20 worktrees_none_available
        await mountScene(
          tester,
          size: vp.size,
          theme: vp.theme(),
          worktrees: const <Worktree>[],
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('chat_workspace_chip')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '20_worktrees_none_available_${vp.label}');

        // 21 new_worktree_dialog
        await mountScene(tester, size: vp.size, theme: vp.theme());
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('chat_workspace_chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('New worktree'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '21_new_worktree_dialog_${vp.label}');

        // 22 workspace_chip_read_only
        await mountScene(
          tester,
          size: vp.size,
          theme: vp.theme(),
          home: Center(
            child: ChatComposerBar(
              chatKey: 'c1',
              workspaceId: 'ws-1',
              harnessId: HarnessId.claudeCode,
              model: 'claude-sonnet-4-6',
              effort: null,
              agentId: null,
              fullPermissions: false,
              locked: false,
              isTurnActive: false,
              isSending: false,
              isStopping: false,
              offline: false,
              readOnly: false,
              hintText: 'Message…',
              workspaceRow: const ChatWorkspaceMenu.readOnly(
                workspaceId: 'ws-1',
                workspaceName: 'agentic-hive',
                isGit: true,
                targetPath:
                    '/Users/ots/development/organizations/acme/projects/'
                    'agentic-hive',
              ),
              onHarnessChanged: (_) {},
              onModelEffortChanged: (_, _) {},
              onAgentChanged: (_) {},
              onFullPermissionsChanged: (_) {},
              onSend: (_, _) async => true,
              onStop: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '22_workspace_chip_read_only_${vp.label}');

        // 23 chips_truncated
        await mountScene(
          tester,
          size: vp.size,
          theme: vp.theme(),
          workspaces: defaultWorkspaces(
            firstName:
                'Very Long Workspace Name That Must Truncate At 200 Pixels',
          ),
          chatRepo: FakeChatRepository(
            initialPreset: const ChatPreset(
              harnessId: HarnessId.claudeCode,
              model: 'claude-sonnet-4-6-very-long-model-identifier',
              effort: 'high',
              fullPermissions: false,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '23_chips_truncated_${vp.label}');
      });
    }

    testWidgets('captures 01, 08, and 09 at 1.5x text scale on 1024x720 dark', (
      tester,
    ) async {
      await mountScene(
        tester,
        size: const Size(1024, 720),
        theme: HiveTheme.dark(),
        textScale: 1.5,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _capture(
        tester,
        '01_new_chat_default_workspace_1024x720_dark_1_5x',
      );

      await mountScene(
        tester,
        size: const Size(1024, 720),
        theme: HiveTheme.dark(),
        textScale: 1.5,
        workspaces: defaultWorkspaces(
          firstName:
              'Very Long Workspace Name That Must Truncate At 200 Pixels',
        ),
        chatRepo: FakeChatRepository(
          initialPreset: const ChatPreset(
            harnessId: HarnessId.claudeCode,
            model: 'claude-sonnet-4-6-very-long-model-identifier',
            effort: 'high',
            fullPermissions: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chat_model_chip')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _capture(tester, '08_model_menu_open_1024x720_dark_1_5x');

      await mountScene(
        tester,
        size: const Size(1024, 720),
        theme: HiveTheme.dark(),
        textScale: 1.5,
        home: Center(
          child: ChatComposerBar(
            chatKey: 'c1',
            workspaceId: 'ws-1',
            harnessId: HarnessId.claudeCode,
            model: 'claude-sonnet-4-6',
            effort: 'high',
            agentId: null,
            fullPermissions: false,
            locked: true,
            isTurnActive: true,
            isSending: false,
            isStopping: false,
            offline: false,
            readOnly: false,
            hintText: 'Message…',
            onHarnessChanged: (_) {},
            onModelEffortChanged: (_, _) {},
            onAgentChanged: (_) {},
            onFullPermissionsChanged: (_) {},
            onSend: (_, _) async => true,
            onStop: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chat_model_chip')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _capture(tester, '09_model_menu_locked_1024x720_dark_1_5x');
    });

    testWidgets('New Chat toolbar stays one row at 1.5x with long names', (
      tester,
    ) async {
      await mountScene(
        tester,
        size: const Size(1024, 720),
        theme: HiveTheme.dark(),
        textScale: 1.5,
        workspaces: defaultWorkspaces(
          firstName:
              'Very Long Workspace Name That Must Truncate At 200 Pixels',
        ),
        chatRepo: FakeChatRepository(
          initialPreset: const ChatPreset(
            harnessId: HarnessId.claudeCode,
            model: 'claude-sonnet-4-6-very-long-model-identifier',
            effort: 'high',
            fullPermissions: false,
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
      final sendY = tester.getCenter(find.byType(HiveIconButton).last).dy;
      final sendBottom = tester
          .getBottomLeft(find.byType(HiveIconButton).last)
          .dy;
      expect((attachY - modelY).abs(), lessThan(1.0));
      expect((modelY - sendY).abs(), lessThan(1.0));
      expect(wsTop, greaterThan(sendBottom));

      for (final chipKey in const <Key>[
        Key('chat_model_chip'),
        Key('chat_workspace_chip'),
      ]) {
        final labelText = tester.widget<Text>(
          find
              .descendant(of: find.byKey(chipKey), matching: find.byType(Text))
              .first,
        );
        expect(labelText.maxLines, 1);
        expect(labelText.overflow, TextOverflow.ellipsis);
      }

      await tester.tap(find.byKey(const Key('chat_model_chip')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final handle = tester.ensureSemantics();
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    for (final entry in <(String, ThemeData)>[
      ('dark', HiveTheme.dark()),
      ('light', HiveTheme.light()),
    ]) {
      testWidgets('workspace row states ${entry.$1}', (tester) async {
        // 32: new worktree showing branch and "from <base>"
        final c = await mountScene(
          tester,
          size: const Size(1280, 800),
          theme: entry.$2,
        );
        await tester.pumpAndSettle();
        c
            .read(newChatControllerProvider.notifier)
            .setNewWorktreeBranch('feat/workspace-row');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '32_workspace_row_new_worktree_${entry.$1}');

        // 33: non-git workspace (no branch)
        await mountScene(
          tester,
          size: const Size(1280, 800),
          theme: entry.$2,
          workspaces: <Workspace>[
            Workspace(
              id: 'ws-1',
              name: 'plain-notes',
              rootPath: '/Users/ots/Documents/plain-notes',
              isGit: false,
              createdAt: _now,
              updatedAt: _now,
            ),
          ],
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '33_workspace_row_no_git_${entry.$1}');

        // 34: narrow viewport with long path cut at start
        await mountScene(
          tester,
          size: const Size(640, 720),
          theme: entry.$2,
          home: Center(
            child: Padding(
              padding: EdgeInsets.all(HiveSpacing.standard.space2),
              child: ChatComposerBar(
                chatKey: 'c1',
                workspaceId: 'ws-1',
                harnessId: HarnessId.claudeCode,
                model: 'claude-sonnet-4-6',
                effort: 'high',
                agentId: null,
                fullPermissions: false,
                locked: false,
                isTurnActive: false,
                isSending: false,
                isStopping: false,
                offline: false,
                readOnly: false,
                hintText: 'Message…',
                workspaceRow: const ChatWorkspaceMenu.readOnly(
                  workspaceId: 'ws-1',
                  workspaceName: 'agentic-hive',
                  isGit: true,
                  targetPath:
                      '/Users/ots/development/organizations/acme/projects/'
                      'agentic-hive',
                ),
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
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _capture(tester, '34_workspace_row_narrow_${entry.$1}');
      });
    }

    for (final entry in <(String, ThemeData)>[
      ('dark', HiveTheme.dark()),
      ('light', HiveTheme.light()),
    ]) {
      for (final (width, size) in const <(String, Size)>[
        ('wide', Size(1024, 720)),
        ('narrow', Size(560, 720)),
      ]) {
        final suffix = '${width}_${entry.$1}';
        testWidgets('chosen effort and agent $suffix', (tester) async {
          await mountScene(
            tester,
            size: size,
            theme: entry.$2,
            chatRepo: FakeChatRepository(
              initialPreset: const ChatPreset(
                harnessId: HarnessId.claudeCode,
                model: 'claude-sonnet-4-6',
                effort: 'high',
                agentId: 'a-1',
                fullPermissions: false,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await _capture(tester, '30_effort_agent_chosen_$suffix');

          await tester.tap(find.byKey(const Key('chat_agent_chip')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await _capture(tester, '31_agent_menu_open_$suffix');
        });
      }

      for (final scale in <double>[1, 1.5]) {
        final suffix = '${entry.$1}_1024x720_${scale == 1 ? '1x' : '1_5x'}';
        testWidgets('model submenu matrix states $suffix', (tester) async {
          Future<void> openSubmenu(String rowLabel) async {
            await tester.tap(find.byKey(const Key('chat_model_chip')));
            await tester.pump();
            await tester.pump(HiveMotionTokens.standard.short);
            await tester.tap(find.text(rowLabel));
            await tester.pump();
            await tester.pump(HiveMotionTokens.standard.short);
          }

          // 1. Fresh
          await mountScene(
            tester,
            size: const Size(1024, 720),
            theme: entry.$2,
            textScale: scale,
          );
          await tester.pumpAndSettle();
          await openSubmenu('Model');
          expect(tester.takeException(), isNull);
          await _capture(tester, '24_model_submenu_fresh_$suffix');

          // 2. Updating
          await mountScene(
            tester,
            size: const Size(1024, 720),
            theme: entry.$2,
            textScale: scale,
            catalogRepo: FakeModelCatalogRepository(
              responses: <String, ModelCatalogResponse>{
                NodeTypeId.claudeCode: const ModelCatalogResponse.available(
                  stale: true,
                  refreshing: true,
                  catalog: ModelCatalog(
                    nodeType: NodeTypeId.claudeCode,
                    defaultModelId: 'claude-sonnet-4-6',
                    models: <CatalogModel>[
                      CatalogModel(
                        id: 'claude-sonnet-4-6',
                        label: 'Claude Sonnet 4.6',
                      ),
                    ],
                  ),
                ),
              },
            ),
          );
          await tester.pump();
          await tester.pump(HiveMotionTokens.standard.short);
          await openSubmenu('Model');
          expect(tester.takeException(), isNull);
          await _capture(tester, '25_model_submenu_updating_$suffix');

          // 3. Listing
          await mountScene(
            tester,
            size: const Size(1024, 720),
            theme: entry.$2,
            textScale: scale,
            catalogRepo: FakeModelCatalogRepository(
              responses: <String, ModelCatalogResponse>{
                NodeTypeId.claudeCode: const ModelCatalogResponse.listing(
                  nodeType: NodeTypeId.claudeCode,
                ),
              },
            ),
          );
          await tester.pump();
          await tester.pump(HiveMotionTokens.standard.short);
          await openSubmenu('Model');
          expect(tester.takeException(), isNull);
          await _capture(tester, '26_model_submenu_listing_$suffix');

          // 4. Failed with nothing saved
          await mountScene(
            tester,
            size: const Size(1024, 720),
            theme: entry.$2,
            textScale: scale,
            catalogRepo: FakeModelCatalogRepository(
              responses: <String, ModelCatalogResponse>{
                NodeTypeId.claudeCode: const ModelCatalogResponse.unavailable(
                  nodeType: NodeTypeId.claudeCode,
                  reason: ModelCatalogUnavailableReason.probeFailed,
                ),
              },
            ),
          );
          await tester.pumpAndSettle();
          await openSubmenu('Model');
          expect(tester.takeException(), isNull);
          await _capture(tester, '27_model_submenu_failed_$suffix');

          // 5. Refresh failed with saved catalog
          final container = await mountScene(
            tester,
            size: const Size(1024, 720),
            theme: entry.$2,
            textScale: scale,
          );
          await tester.pumpAndSettle();
          container
              .read(
                modelCatalogControllerProvider(NodeTypeId.claudeCode).notifier,
              )
              .applyChange(
                const ModelCatalogResponse.unavailable(
                  nodeType: NodeTypeId.claudeCode,
                  reason: ModelCatalogUnavailableReason.probeFailed,
                ),
              );
          await tester.pump();
          await openSubmenu('Model');
          expect(tester.takeException(), isNull);
          await _capture(tester, '28_model_submenu_refresh_failed_$suffix');

          // 6. Unknown levels (Effort loading)
          final effortsCompleter = Completer<ModelEffortsResponse>();
          await mountScene(
            tester,
            size: const Size(1024, 720),
            theme: entry.$2,
            textScale: scale,
            chatRepo: FakeChatRepository(
              initialPreset: const ChatPreset(
                harnessId: HarnessId.codex,
                model: 'gpt-5',
                fullPermissions: false,
              ),
            ),
            catalogRepo: FakeModelCatalogRepository(
              responses: <String, ModelCatalogResponse>{
                NodeTypeId.codex: const ModelCatalogResponse.available(
                  catalog: ModelCatalog(
                    nodeType: NodeTypeId.codex,
                    defaultModelId: 'gpt-5',
                    models: <CatalogModel>[
                      CatalogModel(
                        id: 'gpt-5',
                        label: 'GPT-5',
                        levelsKnown: false,
                      ),
                    ],
                  ),
                ),
              },
              effortsCompleters:
                  <(String, String), Completer<ModelEffortsResponse>>{
                    (NodeTypeId.codex, 'gpt-5'): effortsCompleter,
                  },
            ),
          );
          await tester.pump();
          await tester.pump(HiveMotionTokens.standard.short);
          await tester.tap(find.byKey(const Key('chat_effort_chip')));
          await tester.pump();
          await tester.pump(HiveMotionTokens.standard.short);
          expect(tester.takeException(), isNull);
          await _capture(tester, '29_effort_submenu_loading_$suffix');
        });
      }
    }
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
  bool get isClosed => false;

  @override
  Future<Result<void>> send(WsEnvelope envelope) async =>
      const Success<void>(null);

  @override
  Future<void> close([int? code, String? reason]) async {}
}

final class _FakeWorkspaceRepo implements WorkspaceRepository {
  new(this._workspaces, {required this.worktrees});
  final List<Workspace> _workspaces;
  final List<Worktree> worktrees;

  @override
  Future<Result<List<Workspace>>> listWorkspaces() async =>
      Success<List<Workspace>>(_workspaces);

  @override
  Future<Result<List<Worktree>>> listWorktrees(String workspaceId) async =>
      Success<List<Worktree>>(worktrees);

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
