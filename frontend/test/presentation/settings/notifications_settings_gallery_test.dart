import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/core/theme/app_theme_preference.dart';
import 'package:agentic_hive_frontend/core/theme/theme_preference_store.dart';
import 'package:agentic_hive_frontend/data/settings/settings_repository_impl.dart';
import 'package:agentic_hive_frontend/domain/settings/settings_repository.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/settings/pages/settings_page.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

const String _captureDir = String.fromEnvironment('HIVE_CAPTURE_DIR');

const _allSwitchKeys = <String>[
  'settings_usage_notifications_switch',
  'settings_run_succeeded_notifications_switch',
  'settings_run_failed_notifications_switch',
  'settings_human_asked_notifications_switch',
  'settings_permission_requested_notifications_switch',
];
const _runFailedSwitchKey = ValueKey<String>(
  'settings_run_failed_notifications_switch',
);
const _permissionRequestedSwitchKey = ValueKey<String>(
  'settings_permission_requested_notifications_switch',
);
const _saveKey = ValueKey<String>('settings_save_button');
const _boundaryKey = ValueKey<String>('gallery_boundary');

enum _State {
  allOn('all-on'),
  mixedOff('mixed-off'),
  saving('saving');

  new(this.slug);
  final String slug;
}

final class _SettingsRepo implements SettingsRepository {
  @override
  Future<Result<AppSettings>> getSettings() async => const Success(
    AppSettings(
      effectiveAgentsDir: '/home/user/.agents/agents',
      defaultAgentsDir: '/home/user/.agents/agents',
    ),
  );

  // Never completes, which keeps the saving state on screen.
  @override
  Future<Result<AppSettings>> updateSettings(UpdateSettingsRequest request) =>
      Completer<Result<AppSettings>>().future;

  @override
  Future<Result<ExecutionSettings>> getExecutionSettings() async =>
      const Success(ExecutionSettings());

  @override
  Future<Result<ExecutionSettings>> updateExecutionSettings(
    ExecutionSettings settings,
  ) async => Success(settings);

  @override
  Stream<AppSettings> watchSettingsUpdates() => const Stream.empty();
}

final class _ThemeStore implements ThemePreferenceStore {
  @override
  Future<AppThemePreference> load() async => AppThemePreference.dark;

  @override
  Future<void> save(AppThemePreference preference) async {}
}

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

Future<void> _capture(WidgetTester tester, String name) async {
  if (_captureDir.isEmpty) return;
  Directory(_captureDir).createSync(recursive: true);
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_boundaryKey),
  );
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  });
  File(p.join(_captureDir, '$name.png')).writeAsBytesSync(bytes!);
}

Widget _app({
  required ThemeData theme,
  required double textScale,
  required Widget home,
}) => RepaintBoundary(
  key: _boundaryKey,
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: theme,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: Scaffold(body: home),
  ),
);

void main() {
  setUpAll(_loadFonts);

  final themes = <String, ThemeData>{
    'light': HiveTheme.light(),
    'dark': HiveTheme.dark(),
  };

  for (final (size, textScale) in const <(Size, double)>[
    (Size(800, 700), 1),
    (Size(1280, 800), 1),
    (Size(800, 700), 2),
  ]) {
    for (final theme in themes.entries) {
      final suffix =
          '${textScale > 1 ? '_large-text' : ''}_'
          '${size.width.toInt()}x${size.height.toInt()}_${theme.key}';

      for (final cell in _State.values) {
        if (textScale > 1 && cell != _State.allOn) continue;
        final name = 'settings-notifications-${cell.slug}$suffix';

        testWidgets('gallery cell $name', (tester) async {
          tester.view
            ..physicalSize = size
            ..devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            ProviderScope(
              retry: (_, _) => null,
              overrides: [
                settingsRepositoryProvider.overrideWithValue(_SettingsRepo()),
                themePreferenceStoreProvider.overrideWithValue(_ThemeStore()),
              ],
              child: _app(
                theme: theme.value,
                textScale: textScale,
                home: const SettingsPage(),
              ),
            ),
          );
          await tester.pumpAndSettle();

          if (cell == _State.mixedOff || cell == _State.saving) {
            await tester.ensureVisible(find.byKey(_runFailedSwitchKey));
            await tester.tap(
              find.descendant(
                of: find.byKey(_runFailedSwitchKey),
                matching: find.byType(HiveInteraction),
              ),
            );
            await tester.pumpAndSettle();
            await tester.ensureVisible(
              find.byKey(_permissionRequestedSwitchKey),
            );
            await tester.tap(
              find.descendant(
                of: find.byKey(_permissionRequestedSwitchKey),
                matching: find.byType(HiveInteraction),
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.widget<HiveButton>(find.byKey(_saveKey)).onPressed,
              isNotNull,
            );
          }

          await tester.ensureVisible(find.byKey(_permissionRequestedSwitchKey));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('Notifications'));
          await tester.pumpAndSettle();

          if (cell == _State.saving) {
            await tester.tap(find.byKey(_saveKey));
            await tester.pump();
            for (final key in _allSwitchKeys) {
              expect(
                tester
                    .widget<HiveSwitch>(find.byKey(ValueKey<String>(key)))
                    .onChanged,
                isNull,
              );
            }
          }

          await _capture(tester, name);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}
