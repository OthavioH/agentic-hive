import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/core/theme/app_theme_preference.dart';
import 'package:agentic_hive_frontend/core/theme/theme_preference_store.dart';
import 'package:agentic_hive_frontend/data/settings/settings_repository_impl.dart';
import 'package:agentic_hive_frontend/data/workspace/workspace_settings_providers.dart';
import 'package:agentic_hive_frontend/domain/settings/settings_repository.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/settings/pages/settings_page.dart';
import 'package:agentic_hive_frontend/presentation/workspace/widgets/workspace_settings_dialog.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../workspace/fake_workspace_repository.dart';
import '../workspace/fake_workspace_settings_repository.dart';

const String _captureDir = String.fromEnvironment('HIVE_CAPTURE_DIR');

const _switchKey = ValueKey<String>('settings_full_permissions_switch');
const _saveKey = ValueKey<String>('settings_save_button');
const _dialogPermKey = Key('workspace_settings_full_permissions');
const _dialogSaveKey = Key('workspace_settings_save_button');
const _boundaryKey = ValueKey<String>('gallery_boundary');

enum _Settings { off, on, saving, loading, error, focus, hover }

enum _Dialog { inherit, on, off, loading, error, focus, hover, saving }

final class _SettingsRepo implements SettingsRepository {
  new(this.cell);

  final _Settings cell;

  static const _app = AppSettings(
    effectiveAgentsDir: '/home/user/.agents/agents',
    defaultAgentsDir: '/home/user/.agents/agents',
  );

  @override
  Future<Result<AppSettings>> getSettings() => switch (cell) {
    _Settings.loading => Completer<Result<AppSettings>>().future,
    _Settings.error => Future.value(
      const FailureResult(NetworkFailure('offline')),
    ),
    _ => Future.value(const Success(_app)),
  };

  @override
  Future<Result<AppSettings>> updateSettings(
    UpdateSettingsRequest request,
  ) async => const Success(_app);

  @override
  Future<Result<ExecutionSettings>> getExecutionSettings() async => Success(
    ExecutionSettings(fullPermissions: cell == _Settings.on ? true : null),
  );

  // Never completes, which keeps the saving state on screen.
  @override
  Future<Result<ExecutionSettings>> updateExecutionSettings(
    ExecutionSettings settings,
  ) => Completer<Result<ExecutionSettings>>().future;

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

Future<void> _tabUntilFocused(WidgetTester tester, Finder target) async {
  final prev = FocusManager.instance.highlightStrategy;
  FocusManager.instance.highlightStrategy =
      FocusHighlightStrategy.alwaysTraditional;
  addTearDown(() => FocusManager.instance.highlightStrategy = prev);

  bool isFocusedInside() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    return find
        .ancestor(
          of: find.byElementPredicate((e) => e == ctx),
          matching: target,
        )
        .evaluate()
        .isNotEmpty;
  }

  for (var i = 0; i < 60 && !isFocusedInside(); i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
  }
  await tester.pumpAndSettle();
  expect(isFocusedInside(), isTrue);
}

Future<void> _hoverOver(WidgetTester tester, Finder target) async {
  final prev = FocusManager.instance.highlightStrategy;
  FocusManager.instance.highlightStrategy =
      FocusHighlightStrategy.alwaysTraditional;
  addTearDown(() => FocusManager.instance.highlightStrategy = prev);

  final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await gesture.addPointer(location: Offset.zero);
  addTearDown(gesture.removePointer);
  await tester.pump();
  await gesture.moveTo(tester.getCenter(target));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(_loadFonts);

  final themes = <String, ThemeData>{
    'light': HiveTheme.light(),
    'dark': HiveTheme.dark(),
  };

  // Large text is captured at the minimum viewport only.
  for (final (size, textScale) in const <(Size, double)>[
    (Size(1280, 800), 1),
    (Size(1920, 1080), 1),
    (Size(1280, 800), 2),
  ]) {
    for (final theme in themes.entries) {
      final suffix =
          '${textScale > 1 ? '_large-text' : ''}_'
          '${size.width.toInt()}x${size.height.toInt()}_${theme.key}';

      void useViewport(WidgetTester tester) {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
      }

      for (final cell in _Settings.values) {
        final name = 'settings-${cell.name}$suffix';

        testWidgets('gallery cell $name', (tester) async {
          useViewport(tester);

          await tester.pumpWidget(
            ProviderScope(
              retry: (_, _) => null,
              overrides: [
                settingsRepositoryProvider.overrideWithValue(
                  _SettingsRepo(cell),
                ),
                themePreferenceStoreProvider.overrideWithValue(_ThemeStore()),
              ],
              child: _app(
                theme: theme.value,
                textScale: textScale,
                home: const SettingsPage(),
              ),
            ),
          );
          // The loading indicator never settles.
          if (cell == _Settings.loading) {
            await tester.pump();
          } else {
            await tester.pumpAndSettle();
          }
          if (find.byKey(_switchKey).evaluate().isNotEmpty) {
            await tester.ensureVisible(find.byKey(_switchKey));
            await tester.pumpAndSettle();
          }
          if (cell == _Settings.saving) {
            await tester.tap(
              find.descendant(
                of: find.byKey(_switchKey),
                matching: find.byType(HiveInteraction),
              ),
            );
            await tester.pumpAndSettle();
            await tester.tap(find.byKey(_saveKey));
            // The busy spinner never settles.
            await tester.pump();
            expect(
              tester.widget<HiveButton>(find.byKey(_saveKey)).loading,
              isTrue,
            );
          } else if (cell == _Settings.focus) {
            await _tabUntilFocused(tester, find.byKey(_switchKey));
            await tester.ensureVisible(find.byKey(_switchKey));
            await tester.pumpAndSettle();
          } else if (cell == _Settings.hover) {
            await _hoverOver(
              tester,
              find.descendant(
                of: find.byKey(_switchKey),
                matching: find.byType(HiveInteraction),
              ),
            );
          }

          expect(tester.takeException(), isNull);
          await _capture(tester, name);
        });
      }

      for (final cell in _Dialog.values) {
        final name = 'dialog-${cell.name}$suffix';

        testWidgets('gallery cell $name', (tester) async {
          useViewport(tester);
          final repo = FakeWorkspaceSettingsRepository(
            overrides: ExecutionSettings(
              fullPermissions: switch (cell) {
                _Dialog.on => true,
                _Dialog.off => false,
                _ => null,
              },
            ),
          );
          if (cell == _Dialog.loading) repo.getGate = Completer<void>();
          if (cell == _Dialog.saving) repo.updateGate = Completer<void>();
          if (cell == _Dialog.error) {
            repo.getFailure = const NetworkFailure('offline');
          }

          await tester.pumpWidget(
            ProviderScope(
              retry: (_, _) => null,
              overrides: [
                workspaceSettingsRepositoryProvider.overrideWithValue(repo),
              ],
              child: _app(
                theme: theme.value,
                textScale: textScale,
                home: WorkspaceSettingsDialog(
                  workspace: makeWorkspace(name: 'My project'),
                ),
              ),
            ),
          );
          // The loading spinner never settles.
          if (cell == _Dialog.loading) {
            await tester.pump();
          } else {
            await tester.pumpAndSettle();
          }
          if (cell == _Dialog.focus) {
            await _tabUntilFocused(tester, find.byKey(_dialogPermKey));
          } else if (cell == _Dialog.hover) {
            final seg = find
                .descendant(
                  of: find.byKey(_dialogPermKey),
                  matching: find.byType(HiveInteraction),
                )
                .at(1);
            await _hoverOver(tester, seg);
            final container = tester.widget<AnimatedContainer>(
              find.descendant(
                of: seg,
                matching: find.byType(AnimatedContainer),
              ),
            );
            final deco = container.decoration! as ShapeDecoration;
            expect(deco.color!.a, greaterThan(0));
          } else if (cell == _Dialog.saving) {
            await tester.tap(
              find
                  .descendant(
                    of: find.byKey(_dialogPermKey),
                    matching: find.byType(HiveInteraction),
                  )
                  .at(1),
            );
            await tester.pumpAndSettle();
            await tester.tap(find.byKey(_dialogSaveKey));
            // The busy spinner never settles.
            await tester.pump();
            expect(
              tester
                  .widget<HiveSegmentedControl<bool?>>(
                    find.byKey(_dialogPermKey),
                  )
                  .onChanged,
              isNull,
            );
          }

          expect(tester.takeException(), isNull);
          await _capture(tester, name);
        });
      }
    }
  }
}
