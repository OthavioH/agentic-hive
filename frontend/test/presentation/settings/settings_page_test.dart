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

import '../../support/shell_page_asserts.dart';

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

    testWidgets(
      'notifications section renders header and five switches in order',
      (tester) async {
        configureDesktopWindow(tester);
        final repo = _FakeSettingsRepository();
        addTearDown(repo.dispose);
        await tester.pumpWidget(
          ProviderScope(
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

        expect(find.text('Notifications'), findsOneWidget);

        const specs = <(String key, String label, String help)>[
          (
            'settings_usage_notifications_switch',
            'Usage limit notifications',
            'Notify me when a usage limit reaches 70%, 90% or 100%.',
          ),
          (
            'settings_run_succeeded_notifications_switch',
            'Run succeeded',
            'Notify me with a sound when a top-level run finishes '
                'successfully.',
          ),
          (
            'settings_run_failed_notifications_switch',
            'Run failed',
            'Notify me with a sound when a top-level run fails.',
          ),
          (
            'settings_human_asked_notifications_switch',
            'Human asked',
            'Notify me when a run asks a question (with sound) or waits for '
                'approval.',
          ),
          (
            'settings_permission_requested_notifications_switch',
            'Permission requested',
            'Notify me silently when a harness requests permission to use a '
                'tool.',
          ),
        ];

        var previousDy = double.negativeInfinity;
        for (final (key, label, help) in specs) {
          final finder = find.byKey(ValueKey<String>(key));
          await tester.ensureVisible(finder);
          final widget = tester.widget<HiveSwitch>(finder);
          expect(widget.label, label);
          expect(widget.helperText, help);
          expect(widget.value, isTrue);
          // Content-space position: ensureVisible may scroll every switch to
          // the same screen offset.
          final scrollOffset = Scrollable.of(tester.element(finder))
              .position
              .pixels;
          final dy = tester.getTopLeft(finder).dy + scrollOffset;
          expect(dy, greaterThan(previousDy));
          previousDy = dy;
        }
      },
    );

    testWidgets(
      'tapping each run-activity switch enables Save/Discard and Discard '
      'restores true',
      (tester) async {
        configureDesktopWindow(tester);
        final repo = _FakeSettingsRepository();
        addTearDown(repo.dispose);
        await tester.pumpWidget(
          ProviderScope(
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

        const keys = <String>[
          'settings_run_succeeded_notifications_switch',
          'settings_run_failed_notifications_switch',
          'settings_human_asked_notifications_switch',
          'settings_permission_requested_notifications_switch',
        ];
        final saveFinder = find.byKey(
          const ValueKey<String>('settings_save_button'),
        );
        final discardFinder = find.byKey(
          const ValueKey<String>('settings_discard_button'),
        );

        for (final key in keys) {
          final switchFinder = find.byKey(ValueKey<String>(key));
          await tester.ensureVisible(switchFinder);
          await tester.tap(
            find.descendant(
              of: switchFinder,
              matching: find.byType(HiveInteraction),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.widget<HiveSwitch>(switchFinder).value, isFalse);
          expect(tester.widget<HiveButton>(saveFinder).onPressed, isNotNull);
          expect(tester.widget<HiveButton>(discardFinder).onPressed, isNotNull);

          await tester.tap(discardFinder);
          await tester.pumpAndSettle();
          expect(tester.widget<HiveSwitch>(switchFinder).value, isTrue);
        }
      },
    );

    testWidgets(
      'toggling all four run-activity switches off disables all five during '
      'Save and sends false values',
      (tester) async {
        configureDesktopWindow(tester);
        final saveGate = Completer<void>();
        final repo = _FakeSettingsRepository()
          ..updateGate = saveGate
          ..updateResult = const Success(
            AppSettings(
              effectiveAgentsDir: '/default/agents',
              defaultAgentsDir: '/default/agents',
              runSucceededNotifications: false,
              runFailedNotifications: false,
              humanAskedNotifications: false,
              permissionRequestedNotifications: false,
            ),
          );
        addTearDown(repo.dispose);
        await tester.pumpWidget(
          ProviderScope(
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

        const newKeys = <String>[
          'settings_run_succeeded_notifications_switch',
          'settings_run_failed_notifications_switch',
          'settings_human_asked_notifications_switch',
          'settings_permission_requested_notifications_switch',
        ];
        for (final key in newKeys) {
          final finder = find.byKey(ValueKey<String>(key));
          await tester.ensureVisible(finder);
          await tester.tap(
            find.descendant(of: finder, matching: find.byType(HiveInteraction)),
          );
          await tester.pumpAndSettle();
        }

        await tester.tap(
          find.byKey(const ValueKey<String>('settings_save_button')),
        );
        await tester.pump();

        for (final key in <String>[
          'settings_usage_notifications_switch',
          ...newKeys,
        ]) {
          expect(
            tester
                .widget<HiveSwitch>(find.byKey(ValueKey<String>(key)))
                .onChanged,
            isNull,
          );
        }

        saveGate.complete();
        await tester.pumpAndSettle();

        expect(repo.lastRequest?.runSucceededNotifications, isFalse);
        expect(repo.lastRequest?.runFailedNotifications, isFalse);
        expect(repo.lastRequest?.humanAskedNotifications, isFalse);
        expect(repo.lastRequest?.permissionRequestedNotifications, isFalse);
      },
    );

    testWidgets(
      'notifications switches are accessible, focus in order, and toggle via '
      'Space and Enter',
      (tester) async {
        configureDesktopWindow(tester);
        final semantics = tester.ensureSemantics();
        final repo = _FakeSettingsRepository();
        addTearDown(repo.dispose);
        await tester.pumpWidget(
          ProviderScope(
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

        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

        const keysAndLabels = <(String key, String label)>[
          ('settings_usage_notifications_switch', 'Usage limit notifications'),
          ('settings_run_succeeded_notifications_switch', 'Run succeeded'),
          ('settings_run_failed_notifications_switch', 'Run failed'),
          ('settings_human_asked_notifications_switch', 'Human asked'),
          (
            'settings_permission_requested_notifications_switch',
            'Permission requested',
          ),
        ];

        for (final (key, label) in keysAndLabels) {
          final finder = find.byKey(ValueKey<String>(key));
          await tester.ensureVisible(finder);
          final semanticsFinder = find.bySemanticsLabel(label);
          expect(semanticsFinder, findsOneWidget);
          final node = tester.getSemantics(semanticsFinder);
          expect(node.flagsCollection.isToggled, ui.Tristate.isTrue);
        }

        FocusNode focusFor(String key) => Focus.of(
          tester.element(
            find.descendant(
              of: find.byKey(ValueKey<String>(key)),
              matching: find.byType(HiveFocusRing),
            ),
          ),
        );

        final firstSwitch = find.byKey(
          ValueKey<String>(keysAndLabels.first.$1),
        );
        await tester.ensureVisible(firstSwitch);
        focusFor(keysAndLabels.first.$1).requestFocus();
        await tester.pump();
        expect(focusFor(keysAndLabels.first.$1).hasPrimaryFocus, isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(tester.widget<HiveSwitch>(firstSwitch).value, isFalse);

        for (var i = 1; i < keysAndLabels.length; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          expect(focusFor(keysAndLabels[i].$1).hasPrimaryFocus, isTrue);
        }

        final lastSwitch = find.byKey(ValueKey<String>(keysAndLabels.last.$1));
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(tester.widget<HiveSwitch>(lastSwitch).value, isFalse);

        semantics.dispose();
      },
    );

    testWidgets(
      'notifications section does not overflow at 800x700 with textScale 2',
      (tester) async {
        tester.view
          ..physicalSize = const ui.Size(800, 700)
          ..devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final repo = _FakeSettingsRepository();
        addTearDown(repo.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsRepositoryProvider.overrideWithValue(repo),
              themePreferenceStoreProvider.overrideWithValue(
                _FakeThemePreferenceStore(),
              ),
            ],
            child: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: _buildTestApp(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(
            const ValueKey<String>(
              'settings_permission_requested_notifications_switch',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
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

    testWidgets('wraps in HivePage with space3 inset', (tester) async {
      await pumpPage(tester);
      expectHivePageInset(tester, find.byType(HivePageHeader));
    });
  });
}
