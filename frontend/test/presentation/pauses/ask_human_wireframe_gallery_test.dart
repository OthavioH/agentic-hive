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

// one question drops "of M" (noise); recorded in gallery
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

Pause _askHumanPause({
  required List<Question> questions,
  String id = 'pause-ask',
}) => Pause(
  id: id,
  runId: 'run-42',
  nodeId: 'node-ask',
  kind: PauseKind.askHuman,
  status: PauseStatus.pending,
  workflowName: 'Migration Assistant',
  nodeLabel: 'Clarify Requirements',
  createdAt: DateTime.utc(2026, 12, 1, 10),
  questions: questions,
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
  const sizes = <Size>[Size(1280, 800), Size(960, 700)];

  const oneQuestion = <Question>[
    Question(
      question: 'Which database migration strategy should be used?',
      suggestions: <String>['Blue-Green', 'Rolling', 'Maintenance window'],
    ),
  ];

  const noSuggestions = <Question>[
    Question(
      question: 'Describe any custom rollback steps required after deploy.',
    ),
  ];

  const manyQuestions = <Question>[
    Question(
      question: 'Which database migration strategy should be used?',
      suggestions: <String>['Blue-Green', 'Rolling'],
    ),
    Question(question: 'Any downtime window constraints?'),
    Question(
      question: 'Who should be notified on completion?',
      suggestions: <String>['Ops channel', 'Release lead', 'On-call'],
    ),
  ];

  const longSuggestionBackfill =
      'Run an idempotent background backfill job in batches of 5,000 rows '
      'with throttling and verify row checksums before cutover';
  const longSuggestionDualWrite =
      'Dual-write to both old and new columns during the transition window, '
      'then run a final reconciliation pass before dropping the legacy column';
  const longSuggestionRollback =
      'Rollback if p99 latency exceeds 400ms or 5xx error rate crosses 0.5% '
      'over a 3-minute window';

  const longSuggestions = <Question>[
    Question(
      question:
          'How should we handle schema changes that require backfilling '
          'millions of historical rows before switching read traffic to the '
          'new table?',
      suggestions: <String>[longSuggestionBackfill, longSuggestionDualWrite],
    ),
    Question(
      question:
          'What monitoring threshold should trigger an automatic rollback '
          'during the canary phase?',
      suggestions: <String>[longSuggestionRollback],
    ),
  ];

  for (final themeEntry in themes.entries) {
    for (final size in sizes) {
      final dims = '${size.width.toInt()}x${size.height.toInt()}';

      testWidgets('one_question_${themeEntry.key}_$dims', (tester) async {
        await _capture(
          tester,
          id: 'one_question',
          themeName: themeEntry.key,
          theme: themeEntry.value,
          size: size,
          pauses: <Pause>[_askHumanPause(questions: oneQuestion)],
        );
      });

      testWidgets('no_suggestions_${themeEntry.key}_$dims', (tester) async {
        await _capture(
          tester,
          id: 'no_suggestions',
          themeName: themeEntry.key,
          theme: themeEntry.value,
          size: size,
          pauses: <Pause>[_askHumanPause(questions: noSuggestions)],
        );
      });

      testWidgets('many_questions_${themeEntry.key}_$dims', (tester) async {
        await _capture(
          tester,
          id: 'many_questions',
          themeName: themeEntry.key,
          theme: themeEntry.value,
          size: size,
          pauses: <Pause>[_askHumanPause(questions: manyQuestions)],
        );
      });

      testWidgets('long_suggestions_${themeEntry.key}_$dims', (tester) async {
        await _capture(
          tester,
          id: 'long_suggestions',
          themeName: themeEntry.key,
          theme: themeEntry.value,
          size: size,
          pauses: <Pause>[_askHumanPause(questions: longSuggestions)],
        );
      });

      testWidgets('partial_drafts_${themeEntry.key}_$dims', (tester) async {
        await _capture(
          tester,
          id: 'partial_drafts',
          themeName: themeEntry.key,
          theme: themeEntry.value,
          size: size,
          pauses: <Pause>[_askHumanPause(questions: manyQuestions)],
          drive: (tester, _) async {
            await tester.enterText(
              find.byKey(const Key('pauses_answer_field_0')),
              'Blue-Green with canary',
            );
            await tester.enterText(
              find.byKey(const Key('pauses_answer_field_2')),
              'Ops channel',
            );
            await tester.pumpAndSettle();
          },
        );
      });

      testWidgets('all_blank_error_${themeEntry.key}_$dims', (tester) async {
        await _capture(
          tester,
          id: 'all_blank_error',
          themeName: themeEntry.key,
          theme: themeEntry.value,
          size: size,
          pauses: <Pause>[_askHumanPause(questions: manyQuestions)],
          drive: (tester, _) async {
            final submit = find.byKey(const Key('pauses_submit_answer_button'));
            await tester.ensureVisible(submit);
            await tester.pumpAndSettle();
            await tester.tap(submit);
            await tester.pumpAndSettle();
          },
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
          pauses: <Pause>[_askHumanPause(questions: oneQuestion)],
          setupRepo: (repo) {
            repo.onAnswerPause = (_, _) => completer.future;
          },
          drive: (tester, _) async {
            await tester.enterText(
              find.byKey(const Key('pauses_answer_field_0')),
              'Blue-Green',
            );
            final submit = find.byKey(const Key('pauses_submit_answer_button'));
            await tester.ensureVisible(submit);
            await tester.pump();
            await tester.tap(submit);
            await tester.pump();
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
          pauses: <Pause>[_askHumanPause(questions: oneQuestion)],
          setupRepo: (repo) {
            repo.onAnswerPause = (_, _) async =>
                const FailureResult<Pause>(NetworkFailure('offline'));
          },
          drive: (tester, _) async {
            await tester.enterText(
              find.byKey(const Key('pauses_answer_field_0')),
              'Blue-Green',
            );
            final submit = find.byKey(const Key('pauses_submit_answer_button'));
            await tester.ensureVisible(submit);
            await tester.pumpAndSettle();
            await tester.tap(submit);
            await tester.pumpAndSettle();
          },
        );
      });

      testWidgets('suggestion_focused_${themeEntry.key}_$dims', (tester) async {
        await _capture(
          tester,
          id: 'suggestion_focused',
          themeName: themeEntry.key,
          theme: themeEntry.value,
          size: size,
          pauses: <Pause>[_askHumanPause(questions: oneQuestion)],
          drive: (tester, _) async {
            final labelFinder = find.descendant(
              of: find.byKey(const Key('pauses_suggestion_0_0')),
              matching: find.text('Blue-Green'),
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

      testWidgets('suggestion_hovered_${themeEntry.key}_$dims', (tester) async {
        await _capture(
          tester,
          id: 'suggestion_hovered',
          themeName: themeEntry.key,
          theme: themeEntry.value,
          size: size,
          pauses: <Pause>[_askHumanPause(questions: oneQuestion)],
          drive: (tester, _) async {
            final gesture = await tester.createGesture(
              kind: ui.PointerDeviceKind.mouse,
            );
            await gesture.addPointer(location: Offset.zero);
            addTearDown(gesture.removePointer);
            await gesture.moveTo(
              tester.getCenter(find.byKey(const Key('pauses_suggestion_0_1'))),
            );
            await tester.pumpAndSettle();
          },
        );
      });

      testWidgets('suggestion_pressed_${themeEntry.key}_$dims', (tester) async {
        await _capture(
          tester,
          id: 'suggestion_pressed',
          themeName: themeEntry.key,
          theme: themeEntry.value,
          size: size,
          pauses: <Pause>[_askHumanPause(questions: oneQuestion)],
          drive: (tester, _) async {
            final gesture = await tester.startGesture(
              tester.getCenter(find.byKey(const Key('pauses_suggestion_0_0'))),
              kind: ui.PointerDeviceKind.mouse,
            );
            addTearDown(gesture.up);
            await tester.pumpAndSettle();
          },
        );
      });
    }

    testWidgets('large_text_${themeEntry.key}_960x700', (tester) async {
      await _capture(
        tester,
        id: 'large_text',
        themeName: themeEntry.key,
        theme: themeEntry.value,
        size: const Size(960, 700),
        pauses: <Pause>[_askHumanPause(questions: longSuggestions)],
        textScale: 2,
      );
    });

    testWidgets('large_text_suggestions_${themeEntry.key}_960x700', (
      tester,
    ) async {
      await _capture(
        tester,
        id: 'large_text_suggestions',
        themeName: themeEntry.key,
        theme: themeEntry.value,
        size: const Size(960, 700),
        pauses: <Pause>[_askHumanPause(questions: longSuggestions)],
        textScale: 2,
        drive: (tester, _) async {
          await tester.ensureVisible(
            find.byKey(const Key('pauses_suggestion_0_1')),
          );
          await tester.pumpAndSettle();
        },
      );
    });
  }
}
