import 'dart:async';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/core/shell/chats_section_expanded_store.dart';
import 'package:agentic_hive_frontend/data/chats/chat_providers.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_providers.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_selection_store.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chats_rail_section.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/side_rail_tree_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_chat_repository.dart';

void main() {
  final now = DateTime.utc(2026, 12, 7, 10);

  Chat makeChat(
    String id, {
    String title = 'Chat',
    String? workspaceId,
    ChatTurnStatus? status,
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
      createdAt: now,
      updatedAt: now,
      lastUsedAt: now,
    );
  }

  Future<void> mountSection(
    WidgetTester tester, {
    required FakeChatRepository chatRepo,
    String currentLocation = '/overview',
    String? selectionId = 'ws-1',
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          chatRepositoryProvider.overrideWithValue(chatRepo),
          sideRailTreeClockProvider.overrideWithValue(() => now),
          chatsSectionExpandedStoreProvider.overrideWithValue(
            _FakeChatsExpandedStore(),
          ),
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
            _FakeSelectionStore(selectionId),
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
          home: Scaffold(
            body: SizedBox(
              width: HiveSpacing.standard.space8 * 10,
              height: HiveSpacing.standard.space8 * 16,
              child: ChatsRailSection(currentLocation: currentLocation),
            ),
          ),
        ),
      ),
    );
  }

  group('ChatsRailSection', () {
    testWidgets(
      'renders empty, error+retry, status dots, and stopping spinner',
      (tester) async {
        final repo = FakeChatRepository();
        addTearDown(repo.dispose);
        await tester.pumpWidget(const SizedBox.shrink());
        await mountSection(
          tester,
          chatRepo: repo,
          selectionId: globalWorkspaceSelection,
        );
        await tester.pumpAndSettle();
        expect(find.text('No chats yet'), findsOneWidget);

        repo.listResult = const FailureResult<List<Chat>>(
          NetworkFailure('offline'),
        );
        await mountSection(tester, chatRepo: repo);
        await tester.pump();
        await tester.pump(HiveMotionTokens.standard.short);
        expect(find.byType(HiveBanner), findsOneWidget);
        expect(find.text("Couldn't load chats"), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(HiveBanner),
            matching: find.text('Retry'),
          ),
          findsNothing,
        );
        expect(
          tester.getSize(find.byType(HiveBanner)).width,
          lessThan(tester.getSize(find.byType(ChatsRailSection)).width),
        );
        expect(find.byType(HiveRailCollapsibleSection), findsOneWidget);
        expect(find.text('Chats'), findsOneWidget);
        // When listChats fails, retry button is shown.
        repo.listResult = null;
        repo.chats.addAll(<Chat>[
          makeChat('c1', title: 'Running', status: ChatTurnStatus.running),
          makeChat('c2', title: 'Waiting', status: ChatTurnStatus.waiting),
          makeChat(
            'c3',
            title: 'Interrupted',
            status: ChatTurnStatus.interrupted,
          ),
        ]);

        await tester.pumpWidget(const SizedBox.shrink());
        await mountSection(
          tester,
          chatRepo: repo,
          selectionId: globalWorkspaceSelection,
        );
        await tester.pumpAndSettle();

        final dots = tester.widgetList<HiveStatusDot>(
          find.byType(HiveStatusDot),
        );
        expect(dots.map((d) => d.semanticLabel).toList(), <String>[
          'Chat turn running',
          'Chat waiting for input',
          'Chat turn interrupted or failed',
        ]);

        final completer = Completer<Result<void>>();
        repo.deleteCompleter = completer;

        await tester.tap(
          find.byKey(const ValueKey<String>('chat_rail_delete_c1')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Delete chat?'), findsOneWidget);

        await tester.tap(find.text('Delete chat'));
        await tester.pump();

        expect(find.byType(HiveSpinner), findsOneWidget);
        final spinner = tester.widget<HiveSpinner>(find.byType(HiveSpinner));
        expect(spinner.size, HiveSpacing.standard.space2);

        completer.complete(const Success<void>(null));
        await tester.pumpAndSettle();
        expect(find.text('Running'), findsNothing);
      },
    );

    testWidgets(
      'Global shows "<ws> · 2h" and "Global · Dec 1"; no filter dropdown',
      (tester) async {
        final repo = FakeChatRepository(
          initialChats: <Chat>[
            Chat(
              id: 'c1',
              title: 'Ws Chat',
              workspaceId: 'ws-1',
              targetKind: ChatTargetKind.primaryCheckout,
              targetPath: '/tmp/c1',
              harnessId: HarnessId.claudeCode,
              fullPermissions: false,
              createdAt: DateTime.utc(2026, 12, 7, 8),
              updatedAt: DateTime.utc(2026, 12, 7, 8),
              lastUsedAt: DateTime.utc(2026, 12, 7, 8),
            ),
            Chat(
              id: 'c2',
              title: 'Global Chat',
              targetKind: ChatTargetKind.scratch,
              targetPath: '/tmp/c2',
              harnessId: HarnessId.claudeCode,
              fullPermissions: false,
              createdAt: DateTime.utc(2026, 11, 28, 12),
              updatedAt: DateTime.utc(2026, 11, 28, 12),
              lastUsedAt: DateTime.utc(2026, 11, 28, 12),
            ),
          ],
        );
        addTearDown(repo.dispose);

        await mountSection(
          tester,
          chatRepo: repo,
          selectionId: globalWorkspaceSelection,
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('chats_rail_workspace_filter')),
          findsNothing,
        );
        expect(find.text('Workspace One · 2h'), findsOneWidget);
        expect(find.text('Global · Nov 28'), findsOneWidget);
        final subtitleText = tester.widget<Text>(
          find.text('Workspace One · 2h'),
        );
        expect(subtitleText.style?.color, HiveColors.dark.onSurfaceMuted);
      },
    );

    testWidgets('loading state shows skeleton without HiveInsetPanel', (
      tester,
    ) async {
      final repo = FakeChatRepository();
      addTearDown(repo.dispose);

      await mountSection(tester, chatRepo: repo);

      expect(find.byKey(const Key('chats_rail_skeleton')), findsOneWidget);
      expect(find.byType(HiveInsetPanel), findsNothing);

      await tester.pumpAndSettle();
    });

    testWidgets('workspace scope shows relative time only', (tester) async {
      final repo = FakeChatRepository(
        initialChats: <Chat>[
          makeChat('c1', title: 'Scoped Chat', workspaceId: 'ws-1'),
        ],
      );
      addTearDown(repo.dispose);

      await mountSection(tester, chatRepo: repo);
      await tester.pumpAndSettle();

      expect(find.text('now'), findsOneWidget);
      expect(find.text('Workspace One · now'), findsNothing);
    });
  });
}

final class _FakeChatsExpandedStore implements ChatsSectionExpandedStore {
  @override
  Future<bool> load() async => true;

  @override
  Future<void> save(bool expanded) async {}
}

final class _FakeWorkspaceRepo implements WorkspaceRepository {
  new(this._workspaces);
  final List<Workspace> _workspaces;

  @override
  Future<Result<List<Workspace>>> listWorkspaces() async =>
      Success<List<Workspace>>(_workspaces);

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
