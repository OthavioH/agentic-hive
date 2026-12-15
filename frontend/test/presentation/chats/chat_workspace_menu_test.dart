import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/agents/agent_providers.dart';
import 'package:agentic_hive_frontend/data/chats/chat_providers.dart';
import 'package:agentic_hive_frontend/data/harnesses/harness_repository_impl.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_providers.dart';
import 'package:agentic_hive_frontend/domain/agents/agent_repository.dart';
import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_selection_store.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/new_chat_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_workspace_menu.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/workspace_registry_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_chat_repository.dart';

void main() {
  final now = DateTime.utc(2026, 12, 7, 10);

  List<Workspace> defaultWorkspaces({String? longName}) => <Workspace>[
    Workspace(
      id: 'ws-1',
      name: longName ?? 'Repo Alpha',
      rootPath: '/tmp/repo-alpha',
      isGit: true,
      createdAt: now,
      updatedAt: now,
    ),
    Workspace(
      id: 'ws-2',
      name: 'Repo Beta',
      rootPath: '/tmp/repo-beta',
      isGit: true,
      createdAt: now,
      updatedAt: now,
    ),
  ];

  Future<ProviderContainer> mountMenu(
    WidgetTester tester, {
    List<Workspace>? workspaces,
    String? initialWorkspaceId = 'ws-1',
    List<Worktree>? worktrees,
    Failure? worktreesFailure,
    bool readOnly = false,
    String? readOnlyWorkspaceName,
    String? readOnlyRootPath,
    bool nullDraft = false,
  }) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final container = ProviderContainer(
      overrides: [
        chatRepositoryProvider.overrideWithValue(FakeChatRepository()),
        workspaceRepositoryProvider.overrideWithValue(
          _FakeWorkspaceRepo(
            workspaces ?? defaultWorkspaces(),
            worktrees: worktrees ?? const <Worktree>[],
            worktreesFailure: worktreesFailure,
          ),
        ),
        workspaceSelectionStoreProvider.overrideWithValue(
          _FakeSelectionStore(initialWorkspaceId),
        ),
        harnessRepositoryProvider.overrideWithValue(_FakeHarnessRepo()),
        agentRepositoryProvider.overrideWithValue(_FakeAgentRepo()),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: HiveTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: readOnly
                  ? ChatWorkspaceMenu.readOnly(
                      workspaceName: readOnlyWorkspaceName,
                      rootPath: readOnlyRootPath,
                    )
                  : Consumer(
                      builder: (context, ref, _) {
                        final draft = nullDraft
                            ? null
                            : ref.watch(newChatControllerProvider).value;
                        return ChatWorkspaceMenu(draft: draft);
                      },
                    ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  group('ChatWorkspaceMenu', () {
    testWidgets(
      'choosing workspace B keeps panel open and resets target to primary',
      (tester) async {
        final container = await mountMenu(tester);

        await tester.tap(find.byKey(const Key('chat_workspace_chip')));
        await tester.pumpAndSettle();
        expect(find.text('TARGET'), findsOneWidget);

        await tester.tap(find.text('Repo Beta'));
        await tester.pumpAndSettle();

        // Panel stays open and TARGET header is still visible.
        expect(find.text('TARGET'), findsOneWidget);
        final draft = container.read(newChatControllerProvider).requireValue;
        expect(draft.workspaceId, 'ws-2');
        expect(draft.targetKind, NewChatTargetKind.primary);
      },
    );

    testWidgets('choosing Primary checkout closes the panel', (tester) async {
      await mountMenu(tester);

      await tester.tap(find.byKey(const Key('chat_workspace_chip')));
      await tester.pumpAndSettle();
      expect(find.text('TARGET'), findsOneWidget);

      await tester.tap(find.text('Primary checkout'));
      await tester.pumpAndSettle();
      expect(find.text('TARGET'), findsNothing);
    });

    testWidgets(
      'Existing worktree shows count, selects worktree, and closes panel',
      (tester) async {
        final container = await mountMenu(
          tester,
          worktrees: <Worktree>[
            const Worktree(
              id: 'wt-1',
              name: 'wt-1',
              path: '/tmp/wt-1',
              branch: 'feat/one',
              isPrimary: false,
              hasUncommittedChanges: false,
            ),
            const Worktree(
              id: 'wt-2',
              name: 'wt-2',
              path: '/tmp/wt-2',
              branch: 'feat/two',
              isPrimary: false,
              hasUncommittedChanges: false,
            ),
          ],
        );

        await tester.tap(find.byKey(const Key('chat_workspace_chip')));
        await tester.pumpAndSettle();
        expect(find.text('2 available'), findsOneWidget);

        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);
        await gesture.moveTo(tester.getCenter(find.text('Existing worktree')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('feat/two'));
        await tester.pumpAndSettle();

        expect(find.text('TARGET'), findsNothing);
        final draft = container.read(newChatControllerProvider).requireValue;
        expect(draft.targetKind, NewChatTargetKind.existingWorktree);
        expect(draft.worktreeId, 'wt-2');
      },
    );

    testWidgets('0 worktrees or failure shows None available and is disabled', (
      tester,
    ) async {
      await mountMenu(tester, worktreesFailure: const NetworkFailure('boom'));

      await tester.tap(find.byKey(const Key('chat_workspace_chip')));
      await tester.pumpAndSettle();

      expect(find.text('None available'), findsOneWidget);
      final submenu = tester.widget<HiveMenuSubmenu<String>>(
        find.byType(HiveMenuSubmenu<String>),
      );
      expect(submenu.onSelected, isNull);
    });

    testWidgets(
      'New worktree opens dialog, Create sets branch, Cancel keeps target',
      (tester) async {
        final container = await mountMenu(tester);

        await tester.tap(find.byKey(const Key('chat_workspace_chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('New worktree'));
        await tester.pumpAndSettle();

        expect(find.byType(TextField), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(
          container.read(newChatControllerProvider).requireValue.targetKind,
          NewChatTargetKind.primary,
        );

        await tester.tap(find.byKey(const Key('chat_workspace_chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('New worktree'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'feat');
        await tester.tap(find.text('Create'));
        await tester.pumpAndSettle();

        final draft = container.read(newChatControllerProvider).requireValue;
        expect(draft.targetKind, NewChatTargetKind.newWorktree);
        expect(draft.newWorktreeBranch, 'feat');
      },
    );

    testWidgets('Global selected shows Global chip and no TARGET section', (
      tester,
    ) async {
      final container = await mountMenu(tester, initialWorkspaceId: null);
      await container
          .read(workspaceRegistryControllerProvider.notifier)
          .selectGlobal();
      await tester.pumpAndSettle();

      final chip = find.byKey(const Key('chat_workspace_chip'));
      expect(tester.widget<HiveToolChip>(chip).label, 'Global');

      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(find.text('WORKSPACE'), findsOneWidget);
      expect(find.text('TARGET'), findsNothing);
    });

    testWidgets('readOnly mode has no menu, tooltip and semantics set', (
      tester,
    ) async {
      await mountMenu(
        tester,
        readOnly: true,
        readOnlyWorkspaceName: 'Repo Alpha',
        readOnlyRootPath: '/tmp/repo-alpha',
      );

      final chipFinder = find.byKey(const Key('chat_workspace_chip'));
      final chip = tester.widget<HiveToolChip>(chipFinder);
      expect(chip.onPressed, isNull);
      expect(chip.tooltip, 'A chat stays in its folder');

      await tester.tap(chipFinder);
      await tester.pumpAndSettle();
      expect(find.text('WORKSPACE'), findsNothing);
    });

    testWidgets(
      'Long workspace name truncates <= 200px with name+path tooltip',
      (tester) async {
        const longName =
            'Extremely Long Workspace Name That Should Truncate Cleanly';
        await mountMenu(
          tester,
          workspaces: defaultWorkspaces(longName: longName),
        );

        final chipFinder = find.byKey(const Key('chat_workspace_chip'));
        final size = tester.getSize(chipFinder);
        expect(size.width, lessThanOrEqualTo(200));

        final chip = tester.widget<HiveToolChip>(chipFinder);
        expect(chip.tooltip, '$longName\n/tmp/repo-alpha');
      },
    );
  });
}

final class _FakeWorkspaceRepo implements WorkspaceRepository {
  new(this._workspaces, {required this.worktrees, this.worktreesFailure});

  final List<Workspace> _workspaces;
  final List<Worktree> worktrees;
  final Failure? worktreesFailure;

  @override
  Future<Result<List<Workspace>>> listWorkspaces() async =>
      Success<List<Workspace>>(_workspaces);

  @override
  Future<Result<List<Worktree>>> listWorktrees(String workspaceId) async {
    if (worktreesFailure != null) {
      return FailureResult<List<Worktree>>(worktreesFailure!);
    }
    return Success<List<Worktree>>(worktrees);
  }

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
  @override
  Future<Result<List<HarnessInfo>>> getHarnesses() async =>
      const Success<List<HarnessInfo>>(<HarnessInfo>[]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeAgentRepo implements AgentRepository {
  @override
  Future<Result<List<AgentSummary>>> listAgents({
    DefinitionScope? scope,
  }) async => const Success<List<AgentSummary>>(<AgentSummary>[]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
