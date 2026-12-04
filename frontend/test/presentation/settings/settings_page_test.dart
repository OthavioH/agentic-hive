import 'dart:async';
import 'dart:ui' as ui;

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/core/theme/app_theme_preference.dart';
import 'package:agentic_hive_frontend/core/theme/theme_preference_controller.dart';
import 'package:agentic_hive_frontend/core/theme/theme_preference_store.dart';
import 'package:agentic_hive_frontend/data/settings/file_picker_data_source.dart';
import 'package:agentic_hive_frontend/data/settings/settings_repository_impl.dart';
import 'package:agentic_hive_frontend/domain/settings/settings_repository.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/settings/pages/settings_page.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final class _FakeSettingsRepository implements SettingsRepository {
  Result<AppSettings> getResult = const Success(
    AppSettings(
      agentsDir: '/custom/agents',
      effectiveAgentsDir: '/custom/agents',
      defaultAgentsDir: '/default/agents',
      harnessOverrides: <HarnessId, String>{
        HarnessId.claudeCode: '/usr/local/bin/claude',
      },
    ),
  );
  Result<AppSettings> updateResult = const Success(
    AppSettings(
      agentsDir: '/custom/agents',
      effectiveAgentsDir: '/custom/agents',
      defaultAgentsDir: '/default/agents',
    ),
  );
  UpdateSettingsRequest? lastRequest;
  Completer<void>? getGate;
  Completer<void>? updateGate;
  Completer<void>? executionUpdateGate;
  FailureResult<ExecutionSettings>? executionUpdateFailure;
  ExecutionSettings? lastExecution;
  final StreamController<AppSettings> updates =
      StreamController<AppSettings>.broadcast();

  @override
  Future<Result<ExecutionSettings>> getExecutionSettings() async =>
      const Success(ExecutionSettings());

  @override
  Future<Result<ExecutionSettings>> updateExecutionSettings(
    ExecutionSettings settings,
  ) async {
    lastExecution = settings;
    await executionUpdateGate?.future;
    return executionUpdateFailure ?? Success(settings);
  }

  @override
  Future<Result<AppSettings>> getSettings() async {
    await getGate?.future;
    return getResult;
  }

  @override
  Future<Result<AppSettings>> updateSettings(
    UpdateSettingsRequest request,
  ) async {
    lastRequest = request;
    await updateGate?.future;
    return updateResult;
  }

  @override
  Stream<AppSettings> watchSettingsUpdates() => updates.stream;

  Future<void> dispose() => updates.close();
}

final class _FakeThemePreferenceStore implements ThemePreferenceStore {
  AppThemePreference current = AppThemePreference.dark;
  final List<AppThemePreference> saved = <AppThemePreference>[];

  @override
  Future<AppThemePreference> load() async => current;

  @override
  Future<void> save(AppThemePreference preference) async {
    current = preference;
    saved.add(preference);
  }
}

final class _FakeFilePickerDataSource implements FilePickerDataSource {
  String? nextDirectory;
  String? nextFile;

  @override
  Future<String?> pickDirectory({String? initialDirectory}) async =>
      nextDirectory;

  @override
  Future<String?> pickFile({String? initialDirectory}) async => nextFile;
}

Widget _buildTestApp() => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: HiveTheme.dark(),
  home: const Scaffold(body: SettingsPage()),
);

void main() {
  const desktopSize = Size(1280, 900);

  void configureDesktopWindow(WidgetTester tester) {
    tester.view.physicalSize = desktopSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  group('SettingsPage full permissions', () {
    const switchKey = ValueKey<String>('settings_full_permissions_switch');
    const saveKey = ValueKey<String>('settings_save_button');

    Future<_FakeSettingsRepository> pumpPage(
      WidgetTester tester, {
      Completer<void>? getGate,
      Result<AppSettings>? getResult,
    }) async {
      configureDesktopWindow(tester);
      final repo = _FakeSettingsRepository()..getGate = getGate;
      if (getResult != null) repo.getResult = getResult;
      addTearDown(repo.dispose);
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            themePreferenceStoreProvider.overrideWithValue(
              _FakeThemePreferenceStore(),
            ),
          ],
          child: _buildTestApp(),
        ),
      );
      // The loading indicator never settles.
      if (getGate == null) {
        await tester.pumpAndSettle();
      } else {
        await tester.pump();
      }
      return repo;
    }

    Future<void> toggle(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(switchKey));
      await tester.tap(
        find.descendant(
          of: find.byKey(switchKey),
          matching: find.byType(HiveInteraction),
        ),
      );
      await tester.pump();
    }

    testWidgets('renders the section, the switch and the help text', (
      tester,
    ) async {
      await pumpPage(tester);

      expect(find.text('Permissions'), findsOneWidget);
      final hiveSwitch = tester.widget<HiveSwitch>(find.byKey(switchKey));
      expect(hiveSwitch.label, 'Full permissions');
      expect(hiveSwitch.value, isFalse);
      expect(
        find.textContaining('stricter than before for worktree runs'),
        findsOneWidget,
      );
    });

    testWidgets('Save shows a busy button, then the success toast', (
      tester,
    ) async {
      final repo = await pumpPage(tester);
      final gate = Completer<void>();
      repo.executionUpdateGate = gate;

      await toggle(tester);
      await tester.tap(find.byKey(saveKey));
      await tester.pump();

      expect(tester.widget<HiveButton>(find.byKey(saveKey)).loading, isTrue);
      expect(
        tester.widget<HiveSwitch>(find.byKey(switchKey)).onChanged,
        isNull,
      );

      gate.complete();
      await tester.pumpAndSettle();

      expect(repo.lastExecution?.fullPermissions, isTrue);
      expect(find.text('Settings saved'), findsOneWidget);
      expect(tester.widget<HiveSwitch>(find.byKey(switchKey)).value, isTrue);
    });

    testWidgets('a failed save shows the error toast and keeps the draft', (
      tester,
    ) async {
      final repo = await pumpPage(tester);
      repo.executionUpdateFailure = const FailureResult(NetworkFailure('down'));

      await toggle(tester);
      await tester.tap(find.byKey(saveKey));
      await tester.pumpAndSettle();

      expect(
        tester.widget<HiveToast>(find.byType(HiveToast)).tone,
        HiveToastTone.danger,
      );
      expect(tester.widget<HiveSwitch>(find.byKey(switchKey)).value, isTrue);
    });

    testWidgets('shows the loading state', (tester) async {
      await pumpPage(tester, getGate: Completer<void>());

      expect(find.byType(HiveConnectionIndicator), findsOneWidget);
      expect(find.byKey(switchKey), findsNothing);
    });

    testWidgets('shows the error state with retry', (tester) async {
      await pumpPage(
        tester,
        getResult: const FailureResult(NetworkFailure('down')),
      );

      expect(
        find.byKey(const ValueKey<String>('settings_retry_button')),
        findsOneWidget,
      );
      expect(find.byKey(switchKey), findsNothing);
    });

    testWidgets('the switch is labelled and reachable by keyboard', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpPage(tester);

      expect(find.bySemanticsLabel('Full permissions'), findsOneWidget);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      bool focused() => Focus.of(
        tester.element(
          find.descendant(
            of: find.byKey(switchKey),
            matching: find.byType(HiveFocusRing),
          ),
        ),
      ).hasPrimaryFocus;
      for (var i = 0; i < 40 && !focused(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(focused(), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(tester.widget<HiveSwitch>(find.byKey(switchKey)).value, isTrue);
      semantics.dispose();
    });
  });

  group('SettingsPage', () {
    testWidgets('switches theme immediately and persists locally', (
      tester,
    ) async {
      configureDesktopWindow(tester);
      final repo = _FakeSettingsRepository();
      addTearDown(repo.dispose);
      final themeStore = _FakeThemePreferenceStore();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            themePreferenceStoreProvider.overrideWithValue(themeStore),
          ],
          child: _buildTestApp(),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsPage)),
      );
      expect(
        container.read(themePreferenceControllerProvider),
        AppThemePreference.dark,
      );

      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();

      expect(
        container.read(themePreferenceControllerProvider),
        AppThemePreference.light,
      );
      expect(themeStore.saved, <AppThemePreference>[AppThemePreference.light]);
    });

    testWidgets(
      'supports Browse, Reset, Clear, Discard, and Save with HiveToast',
      (tester) async {
        configureDesktopWindow(tester);
        final repo = _FakeSettingsRepository();
        addTearDown(repo.dispose);
        final picker = _FakeFilePickerDataSource()
          ..nextDirectory = '/picked/agents'
          ..nextFile = '/picked/codex';
        final themeStore = _FakeThemePreferenceStore();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsRepositoryProvider.overrideWithValue(repo),
              filePickerDataSourceProvider.overrideWithValue(picker),
              themePreferenceStoreProvider.overrideWithValue(themeStore),
            ],
            child: _buildTestApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Browse Agents folder -> enables Save & Discard.
        await tester.tap(
          find.byKey(
            const ValueKey<String>('settings_agents_dir_browse_button'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('/picked/agents'), findsOneWidget);

        // Discard reverts back to saved '/custom/agents'.
        await tester.tap(
          find.byKey(const ValueKey<String>('settings_discard_button')),
        );
        await tester.pumpAndSettle();
        expect(find.text('/picked/agents'), findsNothing);
        expect(find.text('/custom/agents'), findsOneWidget);

        // Reset Agents folder, Browse Codex executable.
        await tester.tap(
          find.byKey(
            const ValueKey<String>('settings_agents_dir_reset_button'),
          ),
        );
        final codexBrowse = find.byKey(
          const ValueKey<String>('settings_harness_codex_browse_button'),
        );
        await tester.ensureVisible(codexBrowse);
        await tester.tap(codexBrowse);
        await tester.pumpAndSettle();

        repo.updateResult = const Success(
          AppSettings(
            effectiveAgentsDir: '/default/agents',
            defaultAgentsDir: '/default/agents',
            harnessOverrides: <HarnessId, String>{
              HarnessId.claudeCode: '/usr/local/bin/claude',
              HarnessId.codex: '/picked/codex',
            },
          ),
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('settings_save_button')),
        );
        await tester.pumpAndSettle();

        expect(repo.lastRequest?.agentsDir, isNull);
        expect(
          repo.lastRequest?.harnessOverrides[HarnessId.codex],
          '/picked/codex',
        );
        expect(find.byType(HiveToast), findsOneWidget);
        expect(find.text('Settings saved'), findsOneWidget);
      },
    );

    testWidgets(
      'displays inline per-field validation errors without losing draft',
      (tester) async {
        configureDesktopWindow(tester);
        final repo = _FakeSettingsRepository();
        addTearDown(repo.dispose);
        final picker = _FakeFilePickerDataSource()
          ..nextDirectory = '/bad/agents';
        final themeStore = _FakeThemePreferenceStore();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsRepositoryProvider.overrideWithValue(repo),
              filePickerDataSourceProvider.overrideWithValue(picker),
              themePreferenceStoreProvider.overrideWithValue(themeStore),
            ],
            child: _buildTestApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(
            const ValueKey<String>('settings_agents_dir_browse_button'),
          ),
        );
        await tester.pumpAndSettle();

        repo.updateResult = const FailureResult<AppSettings>(
          ValidationFailure(
            'Settings validation failed.',
            details: <String, String>{
              'agentsDir': 'Agents folder does not exist.',
            },
          ),
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('settings_save_button')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Agents folder does not exist.'), findsOneWidget);
        expect(find.text('/bad/agents'), findsOneWidget);
        expect(find.byType(HiveToast), findsNothing);
      },
    );

    testWidgets(
      'autoInstallSkills switch reflects saved value, enables Save on '
      'toggle, and renders help text',
      (tester) async {
        configureDesktopWindow(tester);
        final repo = _FakeSettingsRepository();
        addTearDown(repo.dispose);
        final themeStore = _FakeThemePreferenceStore();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsRepositoryProvider.overrideWithValue(repo),
              themePreferenceStoreProvider.overrideWithValue(themeStore),
            ],
            child: _buildTestApp(),
          ),
        );
        await tester.pumpAndSettle();

        final switchFinder = find.byKey(
          const ValueKey<String>('settings_auto_install_skills_switch'),
        );
        await tester.ensureVisible(switchFinder);
        final hiveSwitch = tester.widget<HiveSwitch>(switchFinder);
        expect(hiveSwitch.value, isTrue);
        expect(
          hiveSwitch.label,
          'Install the skill automatically for new harnesses',
        );
        expect(
          find.text(
            'The first time Agentic Hive finds a harness, it installs the '
            'agentic-hive skill and the Hive MCP server for it. It never '
            'updates them by itself.',
          ),
          findsOneWidget,
        );

        expect(
          tester
              .widget<HiveButton>(
                find.byKey(const ValueKey<String>('settings_save_button')),
              )
              .onPressed,
          isNull,
        );

        await tester.tap(
          find.descendant(
            of: switchFinder,
            matching: find.byType(HiveInteraction),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.widget<HiveSwitch>(switchFinder).value, isFalse);
        expect(
          tester
              .widget<HiveButton>(
                find.byKey(const ValueKey<String>('settings_save_button')),
              )
              .onPressed,
          isNotNull,
        );
      },
    );

    testWidgets(
      'usageNotifications switch reflects saved value, enables Save, disables '
      'while saving, and persists false on Save',
      (tester) async {
        configureDesktopWindow(tester);
        final saveGate = Completer<void>();
        final repo = _FakeSettingsRepository()
          ..updateGate = saveGate
          ..updateResult = const Success(
            AppSettings(
              effectiveAgentsDir: '/default/agents',
              defaultAgentsDir: '/default/agents',
              usageNotifications: false,
            ),
          );
        addTearDown(repo.dispose);
        final themeStore = _FakeThemePreferenceStore();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsRepositoryProvider.overrideWithValue(repo),
              themePreferenceStoreProvider.overrideWithValue(themeStore),
            ],
            child: _buildTestApp(),
          ),
        );
        await tester.pumpAndSettle();

        final switchFinder = find.byKey(
          const ValueKey<String>('settings_usage_notifications_switch'),
        );
        await tester.ensureVisible(switchFinder);
        final hiveSwitch = tester.widget<HiveSwitch>(switchFinder);
        expect(hiveSwitch.value, isTrue);
        expect(hiveSwitch.label, 'Usage limit notifications');
        expect(
          find.text('Notify me when a usage limit reaches 70%, 90% or 100%.'),
          findsOneWidget,
        );

        await tester.tap(
          find.descendant(
            of: switchFinder,
            matching: find.byType(HiveInteraction),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.widget<HiveSwitch>(switchFinder).value, isFalse);

        final saveFinder = find.byKey(
          const ValueKey<String>('settings_save_button'),
        );
        await tester.tap(saveFinder);
        await tester.pump();

        expect(tester.widget<HiveSwitch>(switchFinder).onChanged, isNull);

        saveGate.complete();
        await tester.pumpAndSettle();

        expect(repo.lastRequest?.usageNotifications, isFalse);
        expect(tester.widget<HiveSwitch>(switchFinder).onChanged, isNotNull);
      },
    );
  });

  group('SettingsPage remove temporary worktrees', () {
    const switchKey = ValueKey<String>(
      'settings_remove_temporary_worktrees_switch',
    );
    const saveKey = ValueKey<String>('settings_save_button');

    Future<_FakeSettingsRepository> pumpPage(WidgetTester tester) async {
      configureDesktopWindow(tester);
      final repo = _FakeSettingsRepository();
      addTearDown(repo.dispose);
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            themePreferenceStoreProvider.overrideWithValue(
              _FakeThemePreferenceStore(),
            ),
          ],
          child: _buildTestApp(),
        ),
      );
      await tester.pumpAndSettle();
      return repo;
    }

    Future<void> toggle(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(switchKey));
      await tester.tap(
        find.descendant(
          of: find.byKey(switchKey),
          matching: find.byType(HiveInteraction),
        ),
      );
      await tester.pump();
    }

    testWidgets('renders the switch, help text, and semantics', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpPage(tester);

      final hiveSwitch = tester.widget<HiveSwitch>(find.byKey(switchKey));
      expect(
        hiveSwitch.label,
        'Delete temporary worktrees when a run finishes',
      );
      expect(hiveSwitch.value, isFalse);
      expect(
        find.textContaining('Applies to worktrees a run creates for itself.'),
        findsOneWidget,
      );
      final semanticsFinder = find.bySemanticsLabel(
        'Delete temporary worktrees when a run finishes',
      );
      expect(semanticsFinder, findsOneWidget);
      final node = tester.getSemantics(semanticsFinder);
      expect(node.flagsCollection.isToggled != ui.Tristate.none, isTrue);
      semantics.dispose();
    });

    testWidgets('Save sends true and disables switch while saving', (
      tester,
    ) async {
      final repo = await pumpPage(tester);
      final gate = Completer<void>();
      repo.executionUpdateGate = gate;

      await toggle(tester);
      await tester.tap(find.byKey(saveKey));
      await tester.pump();

      expect(
        tester.widget<HiveSwitch>(find.byKey(switchKey)).onChanged,
        isNull,
      );

      gate.complete();
      await tester.pumpAndSettle();

      expect(repo.lastExecution?.removeTemporaryWorktreesOnFinish, isTrue);
      expect(find.text('Settings saved'), findsOneWidget);
      expect(tester.widget<HiveSwitch>(find.byKey(switchKey)).value, isTrue);
    });

    testWidgets('failed save keeps the draft', (tester) async {
      final repo = await pumpPage(tester);
      repo.executionUpdateFailure = const FailureResult(NetworkFailure('down'));

      await toggle(tester);
      await tester.tap(find.byKey(saveKey));
      await tester.pumpAndSettle();

      expect(tester.widget<HiveSwitch>(find.byKey(switchKey)).value, isTrue);
    });
  });
}
