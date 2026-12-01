import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/harnesses/harness_repository_impl.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/harnesses/pages/harnesses_page.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'scripted_harness_repository.dart';

const String _captureDir = String.fromEnvironment('HIVE_CAPTURE_DIR');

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

Future<void> _capture(WidgetTester tester, Key key, String name) async {
  if (_captureDir.isEmpty) return;
  Directory(_captureDir).createSync(recursive: true);
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  });
  File(p.join(_captureDir, '$name.png')).writeAsBytesSync(bytes!);
}

HarnessInfo _info(
  HarnessId id, {
  HarnessStatus status = HarnessStatus.ready,
  HarnessAdapterStatus? adapter,
  String? minVersion,
}) {
  final detected = status != HarnessStatus.notInstalled;
  return HarnessInfo(
    id: id,
    displayName: id.displayName,
    status: status,
    version: detected ? '1.0.5' : null,
    executablePath: detected ? '/usr/local/bin/${id.wireName}' : null,
    checkedAt: DateTime.utc(2026, 12),
    adapterStatus: adapter,
    adapterMinVersion: minVersion,
  );
}

void main() {
  setUpAll(_loadFonts);

  // A null result keeps the repository pending (the loading state).
  final cells = <String, Result<List<HarnessInfo>>?>{
    'acp-in-use': Success(<HarnessInfo>[
      _info(HarnessId.claudeCode, adapter: HarnessAdapterStatus.acpInUse),
      _info(HarnessId.codex, adapter: HarnessAdapterStatus.acpInUse),
    ]),
    'adapter-not-installed': Success(<HarnessInfo>[
      _info(HarnessId.claudeCode, adapter: HarnessAdapterStatus.notInstalled),
      _info(HarnessId.codex, adapter: HarnessAdapterStatus.notInstalled),
    ]),
    'adapter-outdated': Success(<HarnessInfo>[
      _info(
        HarnessId.claudeCode,
        adapter: HarnessAdapterStatus.outdated,
        minVersion: '0.113.0',
      ),
      _info(
        HarnessId.codex,
        adapter: HarnessAdapterStatus.outdated,
        minVersion: '1.2.0',
      ),
    ]),
    'not-detected': Success(<HarnessInfo>[
      _info(HarnessId.claudeCode, status: HarnessStatus.notInstalled),
      _info(HarnessId.codex, status: HarnessStatus.notInstalled),
    ]),
    'loading': null,
    'error': const FailureResult<List<HarnessInfo>>(NetworkFailure('offline')),
    'antigravity-banner': Success(<HarnessInfo>[_info(HarnessId.antigravity)]),
    'antigravity-outdated': Success(<HarnessInfo>[
      _info(HarnessId.antigravity, status: HarnessStatus.outdated),
    ]),
  };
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
      for (final cell in cells.entries) {
        final name =
            '${cell.key}${textScale > 1 ? '_large-text' : ''}_'
            '${size.width.toInt()}x${size.height.toInt()}_${theme.key}';

        testWidgets('gallery cell $name', (tester) async {
          tester.view
            ..physicalSize = size
            ..devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          final repo = ScriptedHarnessRepository();
          addTearDown(repo.updates.close);
          final result = cell.value;
          if (result == null) {
            repo.pendingGet = Completer<Result<List<HarnessInfo>>>();
          } else {
            repo.getResult = result;
          }
          const boundaryKey = ValueKey<String>('gallery_boundary');

          await tester.pumpWidget(
            ProviderScope(
              overrides: [harnessRepositoryProvider.overrideWithValue(repo)],
              child: RepaintBoundary(
                key: boundaryKey,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: theme.value,
                  localizationsDelegates:
                      AppLocalizations.localizationsDelegates,
                  supportedLocales: AppLocalizations.supportedLocales,
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: TextScaler.linear(textScale)),
                    child: child!,
                  ),
                  home: const Scaffold(body: HarnessesPage()),
                ),
              ),
            ),
          );
          // The loading spinner never settles.
          if (result == null) {
            await tester.pump();
          } else {
            await tester.pumpAndSettle();
          }

          expect(tester.takeException(), isNull);
          await _capture(tester, boundaryKey, name);
        });
      }
    }
  }
}
