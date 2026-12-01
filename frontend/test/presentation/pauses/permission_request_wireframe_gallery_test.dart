import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/pauses/pause_providers.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/pauses/pages/pauses_page.dart';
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
import 'package:path/path.dart' as p;

import 'fake_pause_repository.dart';

const String _captureDir = String.fromEnvironment('HIVE_CAPTURE_DIR');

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

Pause _permissionPause({
  String id = 'pause-perm',
  String? details = 'rm -rf build/\n(cwd: /repo)',
  List<PermissionOption>? options,
  String toolTitle = 'Run shell command',
}) => Pause(
  id: id,
  runId: 'run-7',
  nodeId: 'node-impl',
  kind: PauseKind.permissionRequest,
  status: PauseStatus.pending,
  workflowName: 'Ship feature',
  nodeLabel: 'Implementer',
  createdAt: DateTime.utc(2026, 11, 30, 10),
  permissionRequest: PermissionRequest(
    harness: HarnessId.claudeCode,
    toolTitle: toolTitle,
    toolKind: 'execute',
    details: details,
    options:
        options ??
        const <PermissionOption>[
          PermissionOption(
            id: 'reject-1',
            label: 'Reject',
            kind: 'reject_once',
          ),
          PermissionOption(
            id: 'allow-1',
            label: 'Allow once',
            kind: 'allow_once',
          ),
          PermissionOption(
            id: 'allow-always',
            label: 'Always allow',
            kind: 'allow_always',
          ),
        ],
  ),
);

Future<void> _capture(
  WidgetTester tester, {
  required String id,
  required String themeName,
  required ThemeData theme,
  required Size size,
  required List<Pause> pauses,
  void Function(FakePauseRepository repo)? setupRepo,
  Future<void> Function(WidgetTester tester, FakePauseRepository repo)? drive,
  double textScale = 1.0,
}) async {
  final handle = tester.ensureSemantics();
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(const SizedBox.shrink());
  final repo = FakePauseRepository(initial: pauses);
  addTearDown(repo.dispose);
  setupRepo?.call(repo);

  final dims = '${size.width.toInt()}x${size.height.toInt()}';
  final boundaryKey = GlobalKey();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [pauseRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: PausesPage(key: ValueKey<String>('${id}_${themeName}_$dims')),
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: RepaintBoundary(key: boundaryKey, child: child),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();

  if (drive != null) {
    await drive(tester, repo);
  }

  expect(tester.takeException(), isNull);

  Directory(_captureDir).createSync(recursive: true);
  final outPath = p.join(_captureDir, '${id}_${themeName}_$dims.png');
  await tester.runAsync(() async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    File(outPath).writeAsBytesSync(byteData!.buffer.asUint8List());
  });
  expect(File(outPath).existsSync(), isTrue);

  handle.dispose();
}

void main() {
  if (_captureDir.isEmpty) {
    test(
      'capture skipped without HIVE_CAPTURE_DIR',
      () {},
      skip: 'set --dart-define=HIVE_CAPTURE_DIR=<dir>',
    );
    return;
  }

  setUpAll(_loadFonts);
  setUp(() {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
  });
  tearDown(() {
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic;
  });

  final themes = <String, ThemeData>{
    'dark': HiveTheme.dark(),
    'light': HiveTheme.light(),
  };
  const sizes = <Size>[Size(1280, 800), Size(1920, 1080)];

  final longTitle = 'Run ${'very_long_command_segment_' * 12}end';
  final longDetails = List<String>.generate(
    200,
    (i) => 'line $i: detail output',
  ).join('\n');
  const sixOptions = <PermissionOption>[
    PermissionOption(id: 'opt-1', label: 'Reject once', kind: 'reject_once'),
    PermissionOption(
      id: 'opt-2',
      label: 'Reject always',
      kind: 'reject_always',
    ),
    PermissionOption(id: 'opt-3', label: 'Allow once', kind: 'allow_once'),
    PermissionOption(id: 'opt-4', label: 'Allow session', kind: 'allow_always'),
    PermissionOption(
      id: 'opt-5',
      label: 'Allow workspace',
      kind: 'allow_always',
    ),
    PermissionOption(id: 'opt-6', label: 'Allow all', kind: 'allow_always'),
  ];

  for (final themeEntry in themes.entries) {
    for (final size in sizes) {
      final dims = '${size.width.toInt()}x${size.height.toInt()}';

      testWidgets('list_detail_${themeEntry.key}_$dims', (tester) async {
        await _capture(
          tester,
          id: 'list_detail',
          themeName: themeEntry.key,
          theme: themeEntry.value,
          size: size,
          pauses: <Pause>[_permissionPause()],
        );
      });

      testWidgets('no_details_${themeEntry.key}_$dims', (tester) async {
        await _capture(
          tester,
          id: 'no_details',
          themeName: themeEntry.key,
          theme: themeEntry.value,
          size: size,
          pauses: <Pause>[_permissionPause(details: null)],
        );
      });

      testWidgets('long_title_${themeEntry.key}_$dims', (tester) async {
        await _capture(
          tester,
          id: 'long_title',
          themeName: themeEntry.key,
          theme: themeEntry.value,
          size: size,
          pauses: <Pause>[_permissionPause(toolTitle: longTitle)],
        );
      });

      testWidgets('long_details_${themeEntry.key}_$dims', (tester) async {
        await _capture(
          tester,
          id: 'long_details',
          themeName: themeEntry.key,
          theme: themeEntry.value,
          size: size,
          pauses: <Pause>[_permissionPause(details: longDetails)],
        );
      });

      testWidgets('many_options_${themeEntry.key}_$dims', (tester) async {
        await _capture(
          tester,
          id: 'many_options',
          themeName: themeEntry.key,
          theme: themeEntry.value,
          size: size,
          pauses: <Pause>[_permissionPause(options: sixOptions)],
        );
      });

      testWidgets('submitting_${themeEntry.key}_$dims', (tester) async {
        final completer = Completer<Result<Pause>>();
        await _capture(
          tester,
          id: 'submitting',
          themeName: themeEntry.key,
          theme: themeEntry.value,
          size: size,
          pauses: <Pause>[_permissionPause()],
          setupRepo: (repo) {
            repo.onAnswerPause = (_, _) => completer.future;
          },
          drive: (tester, _) async {
            await tester.tap(
              find.byKey(const Key('pauses_permission_option_allow-1')),
            );
            await tester.pump();
          },
        );
      });

      testWidgets('submit_error_${themeEntry.key}_$dims', (tester) async {
        await _capture(
          tester,
          id: 'submit_error',
          themeName: themeEntry.key,
          theme: themeEntry.value,
          size: size,
          pauses: <Pause>[_permissionPause()],
          setupRepo: (repo) {
            repo.onAnswerPause = (_, _) async =>
                const FailureResult<Pause>(NetworkFailure('offline'));
          },
          drive: (tester, _) async {
            await tester.tap(
              find.byKey(const Key('pauses_permission_option_allow-1')),
            );
            await tester.pumpAndSettle();
          },
        );
      });

      testWidgets('expired_${themeEntry.key}_$dims', (tester) async {
        final first = _permissionPause(id: 'pause-perm-1');
        final second = _permissionPause(id: 'pause-perm-2');
        var listCalls = 0;
        await _capture(
          tester,
          id: 'expired',
          themeName: themeEntry.key,
          theme: themeEntry.value,
          size: size,
          pauses: <Pause>[first, second],
          setupRepo: (repo) {
            repo
              ..onListPendingPauses = () async {
                listCalls++;
                return Success<List<Pause>>(
                  listCalls == 1 ? <Pause>[first, second] : <Pause>[second],
                );
              }
              ..onAnswerPause = (_, _) async =>
                  const FailureResult<Pause>(ConflictFailure('expired'));
          },
          drive: (tester, _) async {
            await tester.tap(
              find.byKey(const Key('pauses_permission_option_allow-1')),
            );
            await tester.pumpAndSettle();
          },
        );
      });

      testWidgets('empty_${themeEntry.key}_$dims', (tester) async {
        await _capture(
          tester,
          id: 'empty',
          themeName: themeEntry.key,
          theme: themeEntry.value,
          size: size,
          pauses: const <Pause>[],
        );
      });

      testWidgets('option_focused_${themeEntry.key}_$dims', (tester) async {
        await _capture(
          tester,
          id: 'option_focused',
          themeName: themeEntry.key,
          theme: themeEntry.value,
          size: size,
          pauses: <Pause>[_permissionPause()],
          drive: (tester, _) async {
            final labelFinder = find.descendant(
              of: find.byKey(const Key('pauses_permission_option_allow-1')),
              matching: find.text('Allow once'),
            );
            for (var i = 0; i < 20; i++) {
              if (Focus.of(tester.element(labelFinder)).hasPrimaryFocus) {
                break;
              }
              await tester.sendKeyEvent(LogicalKeyboardKey.tab);
              await tester.pumpAndSettle();
            }
            expect(
              Focus.of(tester.element(labelFinder)).hasPrimaryFocus,
              isTrue,
            );
          },
        );
      });

      testWidgets('option_hovered_${themeEntry.key}_$dims', (tester) async {
        await _capture(
          tester,
          id: 'option_hovered',
          themeName: themeEntry.key,
          theme: themeEntry.value,
          size: size,
          pauses: <Pause>[_permissionPause()],
          drive: (tester, _) async {
            final gesture = await tester.createGesture(
              kind: ui.PointerDeviceKind.mouse,
            );
            await gesture.addPointer(location: Offset.zero);
            addTearDown(gesture.removePointer);
            await gesture.moveTo(
              tester.getCenter(
                find.byKey(const Key('pauses_permission_option_reject-1')),
              ),
            );
            await tester.pumpAndSettle();
          },
        );
      });
    }

    testWidgets('large_text_${themeEntry.key}_1280x800', (tester) async {
      await _capture(
        tester,
        id: 'large_text',
        themeName: themeEntry.key,
        theme: themeEntry.value,
        size: const Size(1280, 800),
        pauses: <Pause>[_permissionPause()],
        textScale: 2,
      );
    });
  }
}
