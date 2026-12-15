import 'dart:async';

import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/settings/file_picker_repository_impl.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_providers.dart';
import 'package:agentic_hive_frontend/domain/settings/file_picker_repository.dart';
import 'package:agentic_hive_frontend/domain/workspace/workspace_selection_store.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/workspace_registry_controller.dart';
import 'package:agentic_hive_frontend/presentation/workspace/widgets/rail_workspace_selector.dart';
import 'package:agentic_hive_frontend/presentation/workspace/widgets/workspace_registry_dialog.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_backend_session.dart';
import 'fake_workspace_repository.dart';

final class _FakeSelectionStore implements WorkspaceSelectionStore {
  String? savedId;

  @override
  Future<String?> load() async => savedId;

  @override
  Future<void> save(String? workspaceId) async {
    savedId = workspaceId;
  }
}

final class _FakeFilePickerRepository implements FilePickerRepository {
  @override
  Future<String?> pickDirectory({String? initialDirectory}) async => null;

  @override
  Future<String?> pickFile({String? initialDirectory}) async => null;
}

void main() {
  late FakeWorkspaceRepository repo;
  late _FakeSelectionStore selectionStore;
  late _FakeFilePickerRepository filePicker;
  late FakeBackendSession session;
  late FakeBackendConnection connection;

  setUp(() {
    repo = FakeWorkspaceRepository();
    selectionStore = _FakeSelectionStore();
    filePicker = _FakeFilePickerRepository();
    session = FakeBackendSession();
    connection = FakeBackendConnection(session);
  });

  tearDown(() async {
    await session.close();
  });

  Widget wrap(Widget child, {ProviderContainer? container}) {
    final activeContainer =
        container ??
        ProviderContainer.test(
          overrides: [
            workspaceRepositoryProvider.overrideWithValue(repo),
            workspaceSelectionStoreProvider.overrideWithValue(selectionStore),
            filePickerRepositoryProvider.overrideWithValue(filePicker),
            backendConnectionProvider.overrideWith(() => connection),
          ],
        );
    return UncontrolledProviderScope(
      container: activeContainer,
      child: MaterialApp(
        theme: HiveTheme.dark(),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: Center(child: child)),
      ),
    );
  }

  testWidgets('loading state renders disabled chip with Loading workspaces…', (
    tester,
  ) async {
    repo.listWorkspacesGate = Completer<void>();

    await tester.pumpWidget(wrap(const RailWorkspaceSelector()));
    await tester.pump();

    expect(find.text('Loading workspaces…'), findsOneWidget);
    final chip = tester.widget<HiveToolChip>(find.byType(HiveToolChip));
    expect(chip.onPressed, isNull);

    repo.listWorkspacesGate!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('error state shows message and Retry calls refresh', (
    tester,
  ) async {
    repo.listWorkspacesFailure = const NetworkFailure('down');

    await tester.pumpWidget(wrap(const RailWorkspaceSelector()));
    await tester.pumpAndSettle();

    expect(find.byType(HiveBanner), findsOneWidget);
    expect(find.text("Couldn't load workspaces"), findsOneWidget);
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
      lessThan(tester.getSize(find.byType(Scaffold)).width),
    );

    repo
      ..listWorkspacesFailure = null
      ..workspaces = [makeWorkspace(name: 'Alpha')];
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Alpha'), findsOneWidget);
  });

  testWidgets('offline state disables chip with Backend disconnected tooltip', (
    tester,
  ) async {
    repo.workspaces = [makeWorkspace(name: 'Alpha')];
    await session.close();

    await tester.pumpWidget(wrap(const RailWorkspaceSelector()));
    await tester.pumpAndSettle();

    final chip = tester.widget<HiveToolChip>(find.byType(HiveToolChip));
    expect(chip.onPressed, isNull);
    expect(find.byType(HiveTooltip), findsOneWidget);
    final tooltip = tester.widget<HiveTooltip>(find.byType(HiveTooltip));
    expect(tooltip.message, 'Backend disconnected');
  });

  testWidgets(
    'menu shows Global, workspaces with check on active, Add, Manage; '
    'selecting updates registry',
    (tester) async {
      final ws1 = makeWorkspace(name: 'Alpha');
      final ws2 = makeWorkspace(id: 'ws-2', name: 'Beta');
      repo.workspaces = [ws1, ws2];
      final container = ProviderContainer.test(
        overrides: [
          workspaceRepositoryProvider.overrideWithValue(repo),
          workspaceSelectionStoreProvider.overrideWithValue(selectionStore),
          filePickerRepositoryProvider.overrideWithValue(filePicker),
          backendConnectionProvider.overrideWith(() => connection),
        ],
      );

      await tester.pumpWidget(
        wrap(const RailWorkspaceSelector(), container: container),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('rail_workspace_trigger')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('rail_ws_global')), findsOneWidget);
      expect(find.byKey(const Key('rail_ws_ws-1')), findsOneWidget);
      expect(find.byKey(const Key('rail_ws_ws-2')), findsOneWidget);
      expect(find.byKey(const Key('rail_ws_add')), findsOneWidget);
      expect(find.byKey(const Key('rail_ws_manage')), findsOneWidget);

      final item1 = tester.widget<HiveMenuItem>(
        find.byKey(const Key('rail_ws_ws-1')),
      );
      expect(item1.selected, isTrue);

      await tester.tap(find.byKey(const Key('rail_ws_ws-2')));
      await tester.pumpAndSettle();

      final state = container.read(workspaceRegistryControllerProvider).value!;
      expect(state.currentWorkspaceId, 'ws-2');
      expect(state.isGlobalSelected, isFalse);

      // Re-open and select Global
      await tester.tap(find.byKey(const Key('rail_workspace_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('rail_ws_global')));
      await tester.pumpAndSettle();

      final globalState = container
          .read(workspaceRegistryControllerProvider)
          .value!;
      expect(globalState.isGlobalSelected, isTrue);
      expect(globalState.currentWorkspaceId, isNull);
    },
  );

  testWidgets('Add and Manage each open WorkspaceRegistryDialog', (
    tester,
  ) async {
    repo.workspaces = [makeWorkspace(name: 'Alpha')];

    await tester.pumpWidget(wrap(const RailWorkspaceSelector()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('rail_workspace_trigger')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('rail_ws_add')));
    await tester.pumpAndSettle();

    expect(find.byType(WorkspaceRegistryDialog), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(WorkspaceRegistryDialog), findsNothing);

    await tester.tap(find.byKey(const Key('rail_workspace_trigger')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('rail_ws_manage')));
    await tester.pumpAndSettle();

    expect(find.byType(WorkspaceRegistryDialog), findsOneWidget);
  });

  testWidgets(
    'Enter opens menu and Escape closes it returning focus to trigger',
    (tester) async {
      repo.workspaces = [makeWorkspace(name: 'Alpha')];

      await tester.pumpWidget(wrap(const RailWorkspaceSelector()));
      await tester.pumpAndSettle();

      final triggerFinder = find.byKey(const Key('rail_workspace_trigger'));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        FocusScope.of(tester.element(triggerFinder)).focusedChild,
        isNotNull,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('rail_ws_global')), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('rail_ws_global')), findsNothing);
      final trigger = tester.widget<HiveToolChip>(triggerFinder);
      expect(trigger.focusNode?.hasFocus, isTrue);
    },
  );

  testWidgets('RailWorkspacePanel selection invokes onDone', (tester) async {
    repo.workspaces = [
      makeWorkspace(name: 'Alpha'),
      makeWorkspace(id: 'ws-2', name: 'Beta'),
    ];
    var doneCount = 0;

    await tester.pumpWidget(
      wrap(
        SizedBox(
          width: HiveSpacing.standard.space8 * 5 + HiveSpacing.standard.space2,
          height: HiveSpacing.standard.space8 * 6,
          child: RailWorkspacePanel(onDone: () => doneCount++),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('rail_ws_ws-2')));
    await tester.pumpAndSettle();

    expect(doneCount, 1);
  });

  testWidgets('RailWorkspacePanel error shows HiveBanner with Retry outside', (
    tester,
  ) async {
    repo.listWorkspacesFailure = const NetworkFailure('down');

    await tester.pumpWidget(
      wrap(
        SizedBox(
          width: HiveSpacing.standard.space8 * 5 + HiveSpacing.standard.space2,
          height: HiveSpacing.standard.space8 * 6,
          child: RailWorkspacePanel(onDone: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(HiveBanner), findsOneWidget);
    expect(find.text("Couldn't load workspaces"), findsOneWidget);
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
      lessThan(
        tester.getSize(find.byType(RailWorkspacePanel)).width -
            HiveSpacing.standard.space1 * 2,
      ),
    );

    repo
      ..listWorkspacesFailure = null
      ..workspaces = [makeWorkspace(name: 'Alpha')];
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Alpha'), findsOneWidget);
  });
}
