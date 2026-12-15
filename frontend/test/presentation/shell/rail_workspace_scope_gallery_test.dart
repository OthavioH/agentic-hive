import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/core/shell/chats_section_expanded_store.dart';
import 'package:agentic_hive_frontend/core/shell/side_rail_expanded_store.dart';
import 'package:agentic_hive_frontend/core/shell/side_rail_pin_store.dart';
import 'package:agentic_hive_frontend/data/chats/chat_providers.dart';
import 'package:agentic_hive_frontend/data/harnesses/harness_repository_impl.dart';
import 'package:agentic_hive_frontend/data/pauses/pause_providers.dart';
import 'package:agentic_hive_frontend/data/runs/run_providers.dart';
import 'package:agentic_hive_frontend/data/skills/file_outdated_banner_store.dart';
import 'package:agentic_hive_frontend/data/skills/skill_notice_repository_impl.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_providers.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_tree_changes_providers.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_frontend/domain/pauses/pause_event.dart';
import 'package:agentic_hive_frontend/domain/pauses/pause_repository.dart';
import 'package:agentic_hive_frontend/domain/runs/run_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_selection_store.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_tree_changes_source.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_list_controller.dart';
import 'package:agentic_hive_frontend/presentation/shell/widgets/app_shell.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/side_rail_tree_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_backend_session.dart';
import '../../support/fake_chat_repository.dart';
import '../harnesses/scripted_harness_repository.dart';
import '../skills/memory_outdated_banner_store.dart';
import '../skills/scripted_skill_notice_repository.dart';
import '../workspace/fake_workspace_repository.dart';

final class _FakePinStore implements SideRailPinStore {
  @override
  Future<bool> load() async => false;

  @override
  Future<void> save(bool next) async {}
}

final class _FakeExpandedStore implements SideRailExpandedStore {
  new({required this.expanded});

  final bool expanded;

  @override
  Future<bool> load() async => expanded;

  @override
  Future<void> save(bool next) async {}
}

final class _FakeChatsExpandedStore implements ChatsSectionExpandedStore {
  new({required this.expanded});

  final bool expanded;

  @override
  Future<bool> load() async => expanded;

  @override
  Future<void> save(bool next) async {}
}

final class _FakeSelectionStore implements WorkspaceSelectionStore {
  new([this.savedId]);

  String? savedId;

  @override
  Future<String?> load() async => savedId;

  @override
  Future<void> save(String? workspaceId) async {
    savedId = workspaceId;
  }
}

final class _NoChangesSource implements WorkspaceTreeChangesSource {
  @override
  Stream<WorkspaceTreeChange> get changes =>
      const Stream<WorkspaceTreeChange>.empty();
}

final class _FakeRunsRepo implements RunRepository {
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
  Stream<PauseEvent> watchPauseEvents() => const Stream<PauseEvent>.empty();

  @override
  Stream<int> watchPendingPausesCount() => Stream<int>.value(0);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _GatedChatRepository implements ChatRepository {
  new(this._inner, {this.listGate});

  final FakeChatRepository _inner;
  final Completer<void>? listGate;

  @override
  Future<Result<List<Chat>>> listChats({String? workspaceId}) {
    final gate = listGate;
    if (gate != null) {
      return gate.future.then(
        (_) => _inner.listChats(workspaceId: workspaceId),
      );
    }
    return _inner.listChats(workspaceId: workspaceId);
  }

  @override
  Stream<ChatEventPayload> watchEvents() => _inner.watchEvents();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _loadFonts() async {
  const fonts = <String, String>{
    'BricolageGrotesque':
        'assets/fonts/bricolage_grotesque/BricolageGrotesque-Variable.ttf',
    'Geist': 'assets/fonts/geist/Geist-Variable.ttf',
    'GeistMono': 'assets/fonts/geist_mono/GeistMono-Variable.ttf',
  };
  for (final entry in fonts.entries) {
    final candidates = <String>[
      'design_system/${entry.value}',
      '../design_system/${entry.value}',
    ];
    for (final path in candidates) {
      final file = File(path);
      if (!file.existsSync()) continue;
      final bytes = await file.readAsBytes();
      final loader = FontLoader('packages/design_system/${entry.key}')
        ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
      await loader.load();
      break;
    }
  }
}

String _galleryPath(String name) {
  final inFrontend = Directory('test/presentation/shell').existsSync();
  final dir = inFrontend
      ? 'test/presentation/shell/gallery_rail_scope'
      : 'frontend/test/presentation/shell/gallery_rail_scope';
  Directory(dir).createSync(recursive: true);
  return '$dir/$name.png';
}

Future<void> _capture(
  WidgetTester tester, {
  required String name,
  required Size size,
  required ThemeData theme,
  required bool railExpanded,
  required FakeWorkspaceRepository workspaceRepo,
  required ChatRepository chatRepo,
  required DateTime fixedNow,
  bool chatsExpanded = true,
  double textScale = 1.0,
  String? savedSelection = 'ws-1',
  bool offline = false,
  Future<void> Function(WidgetTester tester, ProviderContainer container)?
  before,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));

  final boundaryKey = GlobalKey();
  final harnessRepo = ScriptedHarnessRepository();
  final noticeRepo = ScriptedSkillNoticeRepository();
  final session = FakeBackendSession();
  if (offline) {
    await session.close();
  }
  final connection = FakeBackendConnection(session);
  addTearDown(harnessRepo.dispose);
  addTearDown(noticeRepo.dispose);
  addTearDown(session.close);

  final container = ProviderContainer.test(
    overrides: [
      sideRailPinStoreProvider.overrideWithValue(_FakePinStore()),
      sideRailExpandedStoreProvider.overrideWithValue(
        _FakeExpandedStore(expanded: railExpanded),
      ),
      chatsSectionExpandedStoreProvider.overrideWithValue(
        _FakeChatsExpandedStore(expanded: chatsExpanded),
      ),
      workspaceRepositoryProvider.overrideWithValue(workspaceRepo),
      workspaceSelectionStoreProvider.overrideWithValue(
        _FakeSelectionStore(savedSelection),
      ),
      runRepositoryProvider.overrideWithValue(_FakeRunsRepo()),
      pauseRepositoryProvider.overrideWithValue(_FakePauseRepo()),
      sideRailTreeClockProvider.overrideWithValue(() => fixedNow),
      workspaceTreeChangesSourceProvider.overrideWithValue(_NoChangesSource()),
      sideRailTreeDebounceProvider.overrideWithValue(Duration.zero),
      harnessRepositoryProvider.overrideWithValue(harnessRepo),
      skillNoticeRepositoryProvider.overrideWithValue(noticeRepo),
      chatRepositoryProvider.overrideWithValue(chatRepo),
      outdatedBannerStoreProvider.overrideWithValue(
        MemoryOutdatedBannerStore(),
      ),
      backendConnectionProvider.overrideWith(() => connection),
    ],
  );

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(
        key: boundaryKey,
        child: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(textScale),
          ),
          child: MaterialApp(
            key: ValueKey<String>(name),
            debugShowCheckedModeBanner: false,
            theme: theme,
            themeAnimationDuration: Duration.zero,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: const AppShell(
              location: '/overview',
              child: Center(child: Text('Overview')),
            ),
          ),
        ),
      ),
    ),
  );

  await tester.pump();
  await tester.pump(HiveMotionTokens.standard.long);
  await tester.pump();

  if (before != null) {
    await before(tester, container);
  }

  expect(tester.takeException(), isNull);

  if (const bool.fromEnvironment('HIVE_UPDATE_GALLERY')) {
    await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData!.buffer.asUint8List();
      File(_galleryPath(name)).writeAsBytesSync(bytes);
    });
  }
}

void main() {
  final fixedNow = DateTime.utc(2026, 12, 7, 10);

  setUpAll(_loadFonts);

  List<Workspace> defaultWorkspaces() => <Workspace>[
    makeWorkspace(name: 'Agentic Hive Core Workspace', rootPath: '/repos/hive'),
    makeWorkspace(id: 'ws-2', name: 'Notes App', rootPath: '/repos/notes'),
  ];

  List<Chat> defaultChats() => <Chat>[
    Chat(
      id: 'c1',
      title: 'Refactor side rail workspace selector and long title truncation',
      workspaceId: 'ws-1',
      targetKind: ChatTargetKind.primaryCheckout,
      targetPath: '/repos/hive',
      harnessId: HarnessId.claudeCode,
      fullPermissions: false,
      latestTurnStatus: ChatTurnStatus.running,
      createdAt: DateTime.utc(2026, 12, 7, 8),
      updatedAt: DateTime.utc(2026, 12, 7, 8),
      lastUsedAt: DateTime.utc(2026, 12, 7, 8),
    ),
    Chat(
      id: 'c2',
      title: 'Global architecture notes',
      targetKind: ChatTargetKind.scratch,
      targetPath: '/tmp/scratch',
      harnessId: HarnessId.codex,
      fullPermissions: false,
      latestTurnStatus: ChatTurnStatus.waiting,
      createdAt: DateTime.utc(2026, 12, 1, 10),
      updatedAt: DateTime.utc(2026, 12, 1, 10),
      lastUsedAt: DateTime.utc(2026, 12, 1, 10),
    ),
  ];

  testWidgets(
    'captures rail workspace scope gallery across viewports & themes',
    (tester) async {
      const viewports = <({String label, Size size})>[
        (label: '1280x800', size: Size(1280, 800)),
        (label: '1440x900', size: Size(1440, 900)),
        (label: '1024x720', size: Size(1024, 720)),
      ];
      final themes = <({String label, ThemeData theme})>[
        (label: 'dark', theme: HiveTheme.dark()),
        (label: 'light', theme: HiveTheme.light()),
      ];

      for (final vp in viewports) {
        for (final th in themes) {
          final suffix = '${vp.label}_${th.label}';

          // 01 selector loading
          final wsGate = Completer<void>();
          await _capture(
            tester,
            name: '01_selector_loading_$suffix',
            size: vp.size,
            theme: th.theme,
            railExpanded: true,
            workspaceRepo: FakeWorkspaceRepository(
              workspaces: defaultWorkspaces(),
            )..listWorkspacesGate = wsGate,
            chatRepo: FakeChatRepository(),
            fixedNow: fixedNow,
          );
          wsGate.complete();
          await tester.pumpAndSettle();

          // 02 selector empty open
          await _capture(
            tester,
            name: '02_selector_empty_open_$suffix',
            size: vp.size,
            theme: th.theme,
            railExpanded: true,
            savedSelection: null,
            workspaceRepo: FakeWorkspaceRepository(),
            chatRepo: FakeChatRepository(),
            fixedNow: fixedNow,
            before: (tester, _) async {
              await tester.tap(find.byKey(const Key('rail_workspace_trigger')));
              await tester.pumpAndSettle();
            },
          );

          // 03 selector error
          await _capture(
            tester,
            name: '03_selector_error_$suffix',
            size: vp.size,
            theme: th.theme,
            railExpanded: true,
            workspaceRepo: FakeWorkspaceRepository()
              ..listWorkspacesFailure = const NetworkFailure('offline'),
            chatRepo: FakeChatRepository(),
            fixedNow: fixedNow,
          );

          // 04 selector success open
          await _capture(
            tester,
            name: '04_selector_success_open_$suffix',
            size: vp.size,
            theme: th.theme,
            railExpanded: true,
            workspaceRepo: FakeWorkspaceRepository(
              workspaces: defaultWorkspaces(),
            ),
            chatRepo: FakeChatRepository(initialChats: defaultChats()),
            fixedNow: fixedNow,
            before: (tester, _) async {
              await tester.tap(find.byKey(const Key('rail_workspace_trigger')));
              await tester.pumpAndSettle();
            },
          );

          // 05 selector global open
          await _capture(
            tester,
            name: '05_selector_global_open_$suffix',
            size: vp.size,
            theme: th.theme,
            railExpanded: true,
            savedSelection: globalWorkspaceSelection,
            workspaceRepo: FakeWorkspaceRepository(
              workspaces: defaultWorkspaces(),
            ),
            chatRepo: FakeChatRepository(initialChats: defaultChats()),
            fixedNow: fixedNow,
            before: (tester, _) async {
              await tester.tap(find.byKey(const Key('rail_workspace_trigger')));
              await tester.pumpAndSettle();
            },
          );

          // 06 selector collapsed
          await _capture(
            tester,
            name: '06_selector_collapsed_$suffix',
            size: vp.size,
            theme: th.theme,
            railExpanded: false,
            workspaceRepo: FakeWorkspaceRepository(
              workspaces: defaultWorkspaces(),
            ),
            chatRepo: FakeChatRepository(initialChats: defaultChats()),
            fixedNow: fixedNow,
          );

          // 07 selector collapsed flyout open
          await _capture(
            tester,
            name: '07_selector_collapsed_flyout_$suffix',
            size: vp.size,
            theme: th.theme,
            railExpanded: false,
            workspaceRepo: FakeWorkspaceRepository(
              workspaces: defaultWorkspaces(),
            ),
            chatRepo: FakeChatRepository(initialChats: defaultChats()),
            fixedNow: fixedNow,
            before: (tester, _) async {
              await tester.tap(
                find.bySemanticsLabel('Agentic Hive Core Workspace'),
              );
              await tester.pumpAndSettle();
            },
          );

          // 08 selector offline
          await _capture(
            tester,
            name: '08_selector_offline_$suffix',
            size: vp.size,
            theme: th.theme,
            railExpanded: true,
            offline: true,
            workspaceRepo: FakeWorkspaceRepository(
              workspaces: defaultWorkspaces(),
            ),
            chatRepo: FakeChatRepository(initialChats: defaultChats()),
            fixedNow: fixedNow,
          );

          // 09 chats loading
          final chatGate = Completer<void>();
          await _capture(
            tester,
            name: '09_chats_loading_$suffix',
            size: vp.size,
            theme: th.theme,
            railExpanded: true,
            workspaceRepo: FakeWorkspaceRepository(
              workspaces: defaultWorkspaces(),
            ),
            chatRepo: _GatedChatRepository(
              FakeChatRepository(),
              listGate: chatGate,
            ),
            fixedNow: fixedNow,
          );
          chatGate.complete();
          await tester.pumpAndSettle();

          // 10 chats empty
          await _capture(
            tester,
            name: '10_chats_empty_$suffix',
            size: vp.size,
            theme: th.theme,
            railExpanded: true,
            workspaceRepo: FakeWorkspaceRepository(
              workspaces: defaultWorkspaces(),
            ),
            chatRepo: FakeChatRepository(),
            fixedNow: fixedNow,
          );

          // 11 chats error
          await _capture(
            tester,
            name: '11_chats_error_$suffix',
            size: vp.size,
            theme: th.theme,
            railExpanded: true,
            workspaceRepo: FakeWorkspaceRepository(
              workspaces: defaultWorkspaces(),
            ),
            chatRepo: FakeChatRepository()
              ..listResult = const FailureResult<List<Chat>>(
                NetworkFailure('offline'),
              ),
            fixedNow: fixedNow,
          );

          // 12 chats workspace scope
          await _capture(
            tester,
            name: '12_chats_workspace_scope_$suffix',
            size: vp.size,
            theme: th.theme,
            railExpanded: true,
            workspaceRepo: FakeWorkspaceRepository(
              workspaces: defaultWorkspaces(),
            ),
            chatRepo: FakeChatRepository(initialChats: defaultChats()),
            fixedNow: fixedNow,
          );

          // 13 chats global scope
          await _capture(
            tester,
            name: '13_chats_global_scope_$suffix',
            size: vp.size,
            theme: th.theme,
            railExpanded: true,
            savedSelection: globalWorkspaceSelection,
            workspaceRepo: FakeWorkspaceRepository(
              workspaces: defaultWorkspaces(),
            ),
            chatRepo: FakeChatRepository(initialChats: defaultChats()),
            fixedNow: fixedNow,
          );

          // 14 chats section collapsed
          await _capture(
            tester,
            name: '14_chats_collapsed_$suffix',
            size: vp.size,
            theme: th.theme,
            railExpanded: true,
            chatsExpanded: false,
            workspaceRepo: FakeWorkspaceRepository(
              workspaces: defaultWorkspaces(),
            ),
            chatRepo: FakeChatRepository(initialChats: defaultChats()),
            fixedNow: fixedNow,
          );

          // 15 chats stopping row
          final deleteGate = Completer<Result<void>>();
          await _capture(
            tester,
            name: '15_chats_stopping_$suffix',
            size: vp.size,
            theme: th.theme,
            railExpanded: true,
            workspaceRepo: FakeWorkspaceRepository(
              workspaces: defaultWorkspaces(),
            ),
            chatRepo: FakeChatRepository(initialChats: defaultChats())
              ..deleteCompleter = deleteGate,
            fixedNow: fixedNow,
            before: (tester, container) async {
              unawaited(
                container
                    .read(chatListControllerProvider.notifier)
                    .delete('c1'),
              );
              await tester.pump();
            },
          );
          deleteGate.complete(const Success<void>(null));
          await tester.pumpAndSettle();
        }
      }

      // 16 1.5x text scale on 1280x800 Dark
      await _capture(
        tester,
        name: '16_text_scale_15_1280x800_dark',
        size: const Size(1280, 800),
        theme: HiveTheme.dark(),
        railExpanded: true,
        textScale: 1.5,
        savedSelection: globalWorkspaceSelection,
        workspaceRepo: FakeWorkspaceRepository(workspaces: defaultWorkspaces()),
        chatRepo: FakeChatRepository(initialChats: defaultChats()),
        fixedNow: fixedNow,
      );
    },
  );
}
