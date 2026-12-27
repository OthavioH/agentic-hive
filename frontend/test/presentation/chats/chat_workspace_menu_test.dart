import 'dart:async';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/agents/agent_providers.dart';
import 'package:agentic_hive_frontend/data/chats/chat_providers.dart';
import 'package:agentic_hive_frontend/data/harnesses/harness_repository_impl.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_providers.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_tree_changes_providers.dart';
import 'package:agentic_hive_frontend/domain/agents/agent_repository.dart';
import 'package:agentic_hive_frontend/domain/harnesses/harness_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_selection_store.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_tree_changes_source.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/new_chat_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_workspace_menu.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/workspace_registry_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_chat_repository.dart';

void main() {
  final now = DateTime.utc(2026, 12, 7, 10);

  List<Workspace> defaultWorkspaces({
    String? longName,
    String rootPath = '/tmp/repo-alpha',
    bool firstIsGit = true,
  }) => <Workspace>[
    Workspace(
      id: 'ws-1',
      name: longName ?? 'Repo Alpha',
      rootPath: rootPath,
      isGit: firstIsGit,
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

  Future<
    ({
      ProviderContainer container,
      _FakeWorkspaceRepo workspaceRepo,
      _FakeTreeChangesSource changes,
    })
  >
  mountMenu(
    WidgetTester tester, {
    List<Workspace>? workspaces,
    String? initialWorkspaceId = 'ws-1',
    List<Worktree>? worktrees,
    Failure? worktreesFailure,
    bool readOnly = false,
    String? readOnlyWorkspaceId,
    String? readOnlyWorkspaceName,
    bool readOnlyIsGit = false,
    ChatTargetKind readOnlyTargetKind = ChatTargetKind.primaryCheckout,
    String? readOnlyWorktreeId,
    String? readOnlyTargetPath,
    bool nullDraft = false,
    Size viewport = const Size(1280, 800),
    double? width,
  }) async {
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final workspaceRepo = _FakeWorkspaceRepo(
      workspaces ?? defaultWorkspaces(),
      worktrees: worktrees ?? const <Worktree>[],
      worktreesFailure: worktreesFailure,
    );
    final changes = _FakeTreeChangesSource();
    addTearDown(changes.dispose);

    final container = ProviderContainer(
      overrides: [
        chatRepositoryProvider.overrideWithValue(FakeChatRepository()),
        workspaceRepositoryProvider.overrideWithValue(workspaceRepo),
        workspaceSelectionStoreProvider.overrideWithValue(
          _FakeSelectionStore(initialWorkspaceId),
        ),
        workspaceTreeChangesSourceProvider.overrideWithValue(changes),
        harnessRepositoryProvider.overrideWithValue(_FakeHarnessRepo()),
        agentRepositoryProvider.overrideWithValue(_FakeAgentRepo()),
      ],
    );
    addTearDown(container.dispose);

    final child = readOnly
        ? ChatWorkspaceMenu.readOnly(
            workspaceId: readOnlyWorkspaceId,
            workspaceName: readOnlyWorkspaceName,
            isGit: readOnlyIsGit,
            targetKind: readOnlyTargetKind,
            worktreeId: readOnlyWorktreeId,
            targetPath: readOnlyTargetPath,
          )
        : Consumer(
            builder: (context, ref, _) {
              final draft = nullDraft
                  ? null
                  : ref.watch(newChatControllerProvider).value;
              return ChatWorkspaceMenu(draft: draft);
            },
          );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: HiveTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: SizedBox(width: width ?? 768, child: child),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (
      container: container,
      workspaceRepo: workspaceRepo,
      changes: changes,
    );
  }

  group('ChatWorkspaceMenu', () {
    testWidgets(
      'choosing workspace B keeps panel open and resets target to primary',
      (tester) async {
        final env = await mountMenu(tester);

        await tester.tap(find.byKey(const Key('chat_workspace_chip')));
        await tester.pumpAndSettle();
        expect(find.text('TARGET'), findsOneWidget);

        await tester.tap(find.text('Repo Beta'));
        await tester.pumpAndSettle();

        // Panel stays open and TARGET header is still visible.
        expect(find.text('TARGET'), findsOneWidget);
        final draft = env.container
            .read(newChatControllerProvider)
            .requireValue;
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
      'Existing worktree shows count, selects worktree, and updates branch '
      'and path',
      (tester) async {
        final env = await mountMenu(
          tester,
          worktrees: const <Worktree>[
            Worktree(
              id: primaryWorktreeId,
              name: 'repo-alpha',
              path: '/tmp/repo-alpha',
              branch: 'main',
              isPrimary: true,
              hasUncommittedChanges: false,
            ),
            Worktree(
              id: 'wt-1',
              name: 'wt-1',
              path: '/tmp/wt-1',
              branch: 'feat/one',
              isPrimary: false,
              hasUncommittedChanges: false,
            ),
            Worktree(
              id: 'wt-2',
              name: 'wt-2',
              path: '/tmp/wt-2',
              branch: 'feat/two',
              isPrimary: false,
              hasUncommittedChanges: false,
            ),
          ],
        );

        expect(find.text('main'), findsOneWidget);
        expect(find.text('/tmp/repo-alpha'), findsOneWidget);

        await tester.tap(find.byKey(const Key('chat_workspace_chip')));
        await tester.pumpAndSettle();
        expect(find.text('3 available'), findsOneWidget);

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
        final draft = env.container
            .read(newChatControllerProvider)
            .requireValue;
        expect(draft.targetKind, NewChatTargetKind.existingWorktree);
        expect(draft.worktreeId, 'wt-2');
        expect(find.text('feat/two'), findsOneWidget);
        expect(find.text('/tmp/wt-2'), findsOneWidget);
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
      'New worktree opens dialog, shows branch and from <base>, and Cancel '
      'keeps target',
      (tester) async {
        final env = await mountMenu(
          tester,
          worktrees: const <Worktree>[
            Worktree(
              id: primaryWorktreeId,
              name: 'repo-alpha',
              path: '/tmp/repo-alpha',
              branch: 'develop',
              isPrimary: true,
              hasUncommittedChanges: false,
            ),
          ],
        );

        await tester.tap(find.byKey(const Key('chat_workspace_chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('New worktree'));
        await tester.pumpAndSettle();

        expect(find.byType(TextField), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(
          env.container.read(newChatControllerProvider).requireValue.targetKind,
          NewChatTargetKind.primary,
        );

        await tester.tap(find.byKey(const Key('chat_workspace_chip')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('New worktree'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'feat/row');
        await tester.tap(find.text('Create'));
        await tester.pumpAndSettle();

        final draft = env.container
            .read(newChatControllerProvider)
            .requireValue;
        expect(draft.targetKind, NewChatTargetKind.newWorktree);
        expect(draft.newWorktreeBranch, 'feat/row');
        expect(find.text('feat/row'), findsOneWidget);
        expect(find.text('from develop'), findsOneWidget);

        // Blank branch falls back to "New branch from <base>".
        env.container
            .read(newChatControllerProvider.notifier)
            .setNewWorktreeBranch(null);
        await tester.pumpAndSettle();
        expect(find.text('New branch'), findsOneWidget);
        expect(find.text('from develop'), findsOneWidget);
      },
    );

    testWidgets('Global selected shows Global, No repository, and no TARGET', (
      tester,
    ) async {
      final env = await mountMenu(tester, initialWorkspaceId: null);
      await env.container
          .read(workspaceRegistryControllerProvider.notifier)
          .selectGlobal();
      await tester.pumpAndSettle();

      final buttonFinder = find.byKey(const Key('chat_workspace_chip'));
      final button = tester.widget<HiveWorkspaceButton>(buttonFinder);
      expect(button.workspaceName, 'Global');
      expect(button.branch, isNull);
      expect(find.text('No repository'), findsOneWidget);

      await tester.tap(buttonFinder);
      await tester.pumpAndSettle();
      expect(find.text('WORKSPACE'), findsOneWidget);
      expect(find.text('TARGET'), findsNothing);
    });

    testWidgets('non-git workspace shows no branch and no TARGET section', (
      tester,
    ) async {
      await mountMenu(tester, workspaces: defaultWorkspaces(firstIsGit: false));

      final button = tester.widget<HiveWorkspaceButton>(
        find.byKey(const Key('chat_workspace_chip')),
      );
      expect(button.workspaceName, 'Repo Alpha');
      expect(button.branch, isNull);
      expect(find.text('/tmp/repo-alpha'), findsOneWidget);

      await tester.tap(find.byKey(const Key('chat_workspace_chip')));
      await tester.pumpAndSettle();
      expect(find.text('WORKSPACE'), findsOneWidget);
      expect(find.text('TARGET'), findsNothing);
    });

    testWidgets('branch follows live worktrees.changed events while open', (
      tester,
    ) async {
      final env = await mountMenu(
        tester,
        readOnly: true,
        readOnlyWorkspaceId: 'ws-1',
        readOnlyWorkspaceName: 'Repo Alpha',
        readOnlyIsGit: true,
        readOnlyTargetKind: ChatTargetKind.worktree,
        readOnlyWorktreeId: 'wt-1',
        readOnlyTargetPath: '/tmp/wt-1',
        worktrees: const <Worktree>[
          Worktree(
            id: 'wt-1',
            name: 'wt-1',
            path: '/tmp/wt-1',
            branch: 'feat/initial',
            isPrimary: false,
            hasUncommittedChanges: false,
          ),
        ],
      );

      expect(find.text('feat/initial'), findsOneWidget);
      expect(find.text('/tmp/wt-1'), findsOneWidget);

      env.workspaceRepo.worktrees = const <Worktree>[
        Worktree(
          id: 'wt-1',
          name: 'wt-1',
          path: '/tmp/wt-1',
          branch: 'feat/renamed',
          isPrimary: false,
          hasUncommittedChanges: false,
        ),
      ];
      env.changes.emit(WorkspaceTreeChange.worktree);
      await tester.pumpAndSettle();

      expect(find.text('feat/renamed'), findsOneWidget);
      expect(find.text('feat/initial'), findsNothing);

      // Detached HEAD hides the branch.
      env.workspaceRepo.worktrees = const <Worktree>[
        Worktree(
          id: 'wt-1',
          name: 'wt-1',
          path: '/tmp/wt-1',
          isPrimary: false,
          hasUncommittedChanges: false,
        ),
      ];
      env.changes.emit(WorkspaceTreeChange.worktree);
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<HiveWorkspaceButton>(
              find.byKey(const Key('chat_workspace_chip')),
            )
            .branch,
        isNull,
      );
    });

    testWidgets('readOnly mode has no menu, tooltip, and semantics set', (
      tester,
    ) async {
      await mountMenu(
        tester,
        readOnly: true,
        readOnlyWorkspaceId: 'ws-1',
        readOnlyWorkspaceName: 'Repo Alpha',
        readOnlyIsGit: true,
        readOnlyTargetPath: '/tmp/repo-alpha',
        worktrees: const <Worktree>[
          Worktree(
            id: primaryWorktreeId,
            name: 'repo-alpha',
            path: '/tmp/repo-alpha',
            branch: 'main',
            isPrimary: true,
            hasUncommittedChanges: false,
          ),
        ],
      );

      final buttonFinder = find.byKey(const Key('chat_workspace_chip'));
      final button = tester.widget<HiveWorkspaceButton>(buttonFinder);
      expect(button.onPressed, isNull);
      expect(button.tooltip, 'A chat stays in its folder');
      expect(button.branch, 'main');

      await tester.tap(buttonFinder);
      await tester.pumpAndSettle();
      expect(find.text('WORKSPACE'), findsNothing);
    });

    testWidgets('readOnly scratch chat shows Global and target path', (
      tester,
    ) async {
      await mountMenu(
        tester,
        readOnly: true,
        readOnlyTargetKind: ChatTargetKind.scratch,
        readOnlyTargetPath: '/tmp/hive/chats/c1',
      );

      final button = tester.widget<HiveWorkspaceButton>(
        find.byKey(const Key('chat_workspace_chip')),
      );
      expect(button.workspaceName, 'Global');
      expect(button.workspaceIcon, HiveIcons.global);
      expect(button.branch, isNull);
      expect(find.text('/tmp/hive/chats/c1'), findsOneWidget);
    });

    testWidgets('keyboard opens menu with Enter and closes with Escape', (
      tester,
    ) async {
      await mountMenu(tester);

      final button = tester.widget<HiveWorkspaceButton>(
        find.byKey(const Key('chat_workspace_chip')),
      );
      button.focusNode!.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('WORKSPACE'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('WORKSPACE'), findsNothing);
    });

    testWidgets('long path truncates at start with full path tooltip', (
      tester,
    ) async {
      const longPath =
          '/Users/developer/very-long-organization/nested/projects/repo-alpha';
      await mountMenu(
        tester,
        width: 380,
        workspaces: defaultWorkspaces(rootPath: longPath),
        worktrees: const <Worktree>[
          Worktree(
            id: primaryWorktreeId,
            name: 'repo-alpha',
            path: longPath,
            branch: 'main',
            isPrimary: true,
            hasUncommittedChanges: false,
          ),
        ],
      );

      final renderedPath = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '')
          .last;
      expect(renderedPath, startsWith('…'));
      expect(renderedPath, endsWith('repo-alpha'));

      final tooltips = tester
          .widgetList<HiveTooltip>(find.byType(HiveTooltip))
          .map((t) => t.message)
          .toList();
      expect(tooltips, contains(longPath));
      expect(tester.takeException(), isNull);
    });
  });
}

final class _FakeTreeChangesSource implements WorkspaceTreeChangesSource {
  final StreamController<WorkspaceTreeChange> _controller =
      StreamController<WorkspaceTreeChange>.broadcast();

  @override
  Stream<WorkspaceTreeChange> get changes => _controller.stream;

  void emit(WorkspaceTreeChange change) => _controller.add(change);

  void dispose() => unawaited(_controller.close());
}

final class _FakeWorkspaceRepo implements WorkspaceRepository {
  new(this._workspaces, {required this.worktrees, this.worktreesFailure});

  final List<Workspace> _workspaces;
  List<Worktree> worktrees;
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
