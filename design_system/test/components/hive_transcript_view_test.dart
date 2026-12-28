import 'dart:ui' show PointerDeviceKind, Tristate;

import 'package:design_system/design_system.dart';
import 'package:design_system/src/foundation/hive_streamed_text.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';
import '../helpers/sample_image.dart';

String _showAll(int lines) => 'Show all ($lines lines)';

const HiveTranscriptLabels _labels = HiveTranscriptLabels(
  semanticLabel: 'Transcript',
  jumpToBottom: 'Jump to bottom',
  thinking: 'Thinking',
  toolResult: 'Tool result',
  error: 'Error',
  stderr: 'Error',
  showLess: 'Show less',
  showAll: _showAll,
  emptyLabel: 'No transcript entries yet.',
);

Widget _view(
  HiveTranscriptController controller, {
  ThemeData? theme,
  double width = 560,
  double height = 400,
  bool framed = true,
}) {
  return hiveTestApp(
    theme: theme,
    child: SizedBox(
      width: width,
      height: height,
      child: HiveTranscriptView(
        controller: controller,
        labels: _labels,
        framed: framed,
      ),
    ),
  );
}

ScrollPosition _position(WidgetTester tester) {
  return tester
      .state<ScrollableState>(
        find.descendant(
          of: find.byType(HiveTranscriptView),
          matching: find.byType(Scrollable),
        ),
      )
      .position;
}

void _fill(HiveTranscriptController controller, int count) {
  controller.upsertAll(<HiveTranscriptBlock>[
    for (var i = 0; i < count; i++)
      HiveTranscriptPlainText(id: 'p-$i', text: 'entry $i'),
  ]);
}

void main() {
  group('HiveTranscriptController', () {
    test('upserts by id in place and appends new ids', () {
      final controller = HiveTranscriptController();
      addTearDown(controller.dispose);
      var notifications = 0;
      controller
        ..addListener(() => notifications++)
        ..upsertAll(const <HiveTranscriptBlock>[
          HiveTranscriptMessage(id: 'm1', markdown: 'First'),
          HiveTranscriptMessage(id: 'm2', markdown: 'Second'),
        ]);
      expect(notifications, 1);
      expect(controller.length, 2);

      controller.upsert(const HiveTranscriptMessage(id: 'm1', markdown: 'One'));
      expect(notifications, 2);
      expect(controller.length, 2);
      expect((controller.blocks[0] as HiveTranscriptMessage).markdown, 'One');
      expect(
        (controller.blocks[1] as HiveTranscriptMessage).markdown,
        'Second',
      );

      controller.clear();
      expect(notifications, 3);
      expect(controller.isEmpty, isTrue);
    });
  });

  group('HiveTranscriptView', () {
    testWidgets('renders every block kind and uses mono for tool/plain text', (
      tester,
    ) async {
      final controller = HiveTranscriptController(
        initialBlocks: <HiveTranscriptBlock>[
          const HiveTranscriptMessage(id: 'msg', markdown: 'Hello **world**'),
          const HiveTranscriptThinking(id: 'th', text: 'Considering options'),
          const HiveTranscriptToolCall(
            id: 'tc',
            name: 'read_file',
            input: 'path: lib/main.dart\nline: 1',
          ),
          const HiveTranscriptToolResult(id: 'tr', text: 'void main() {}'),
          const HiveTranscriptError(id: 'err', message: 'Process timed out'),
          const HiveTranscriptFinalResult(
            id: 'fin',
            statusLabel: 'Succeeded',
            tone: HiveFeedbackTone.success,
            metrics: <HiveTranscriptMetric>[
              HiveTranscriptMetric(label: 'Duration', value: '12s'),
            ],
          ),
          const HiveTranscriptPlainText(id: 'pt', text: 'stdout line'),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller, height: 800));

      expect(find.byType(HiveMarkdownView), findsOneWidget);
      expect(find.text('Thinking'), findsOneWidget);
      expect(find.text('read_file'), findsOneWidget);
      expect(find.text('path: lib/main.dart'), findsOneWidget);
      expect(find.text('Tool result'), findsOneWidget);
      expect(find.byType(HiveBanner), findsOneWidget);
      expect(find.text('Error'), findsOneWidget);
      expect(find.text('Process timed out'), findsOneWidget);
      expect(find.text('Succeeded'), findsOneWidget);
      expect(find.text('Duration: 12s'), findsOneWidget);
      expect(find.text('stdout line'), findsOneWidget);

      // Expand tool call and tool result to verify mono typography.
      await tester.tap(find.text('read_file'));
      await tester.tap(find.text('Tool result'));
      await tester.pumpAndSettle();

      final toolInputText = tester.widget<Text>(
        find.text('path: lib/main.dart\nline: 1'),
      );
      expect(toolInputText.style?.fontFamily, endsWith(HiveFontFamilies.mono));
      final toolResultText = tester.widget<Text>(find.text('void main() {}'));
      expect(toolResultText.style?.fontFamily, endsWith(HiveFontFamilies.mono));
      final plainText = tester.widget<Text>(find.text('stdout line'));
      expect(plainText.style?.fontFamily, endsWith(HiveFontFamilies.mono));
    });

    testWidgets(
      'collapsible blocks start collapsed, toggle via tap/Enter/Space, '
      'and expose expanded semantics',
      (tester) async {
        final controller = HiveTranscriptController(
          initialBlocks: const <HiveTranscriptBlock>[
            HiveTranscriptThinking(id: 'th', text: 'Hidden thinking body'),
            HiveTranscriptToolCall(
              id: 'tc',
              name: 'run_tests',
              input: 'first preview line\nsecond body line',
            ),
            HiveTranscriptToolResult(id: 'tr', text: 'Hidden tool output'),
          ],
        );
        addTearDown(controller.dispose);
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(_view(controller));

          expect(find.text('Hidden thinking body'), findsNothing);
          expect(
            find.text('first preview line\nsecond body line'),
            findsNothing,
          );
          expect(find.text('Hidden tool output'), findsNothing);

          final thinkingNode = find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.label == 'Thinking',
          );
          expect(
            tester.getSemantics(thinkingNode).flagsCollection.isExpanded,
            Tristate.isFalse,
          );

          // Tap expands.
          await tester.tap(find.text('Thinking'));
          await tester.pumpAndSettle();
          expect(find.text('Hidden thinking body'), findsOneWidget);
          expect(
            tester.getSemantics(thinkingNode).flagsCollection.isExpanded,
            Tristate.isTrue,
          );

          // Keyboard Enter and Space toggle.
          Focus.of(tester.element(find.text('Tool result'))).requestFocus();
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          expect(find.text('Hidden tool output'), findsOneWidget);

          await tester.sendKeyEvent(LogicalKeyboardKey.space);
          await tester.pumpAndSettle();
          expect(find.text('Hidden tool output'), findsNothing);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'upsert with same id replaces in place and keeps expanded state',
      (tester) async {
        final controller = HiveTranscriptController(
          initialBlocks: const <HiveTranscriptBlock>[
            HiveTranscriptMessage(id: 'm1', markdown: 'Before'),
            HiveTranscriptToolResult(id: 'tr1', text: 'Initial output'),
            HiveTranscriptMessage(id: 'm2', markdown: 'After'),
          ],
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(_view(controller));

        await tester.tap(find.text('Tool result'));
        await tester.pumpAndSettle();
        expect(find.text('Initial output'), findsOneWidget);

        controller.upsert(
          const HiveTranscriptToolResult(id: 'tr1', text: 'Updated output'),
        );
        await tester.pumpAndSettle();

        expect(controller.length, 3);
        expect(controller.blocks[1].id, 'tr1');
        expect(find.text('Initial output'), findsNothing);
        expect(find.text('Updated output'), findsOneWidget);
      },
    );

    testWidgets('cuts bodies over 200 lines and toggles Show all / Show less', (
      tester,
    ) async {
      final lines = <String>[for (var i = 1; i <= 250; i++) 'line $i']
          .join('\n');
      final controller = HiveTranscriptController(
        initialBlocks: <HiveTranscriptBlock>[
          HiveTranscriptToolResult(id: 'big', text: lines),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller, height: 600));

      await tester.tap(find.text('Tool result'));
      await tester.pumpAndSettle();

      expect(find.textContaining('line 201'), findsNothing);
      expect(find.text('Show all (250 lines)'), findsOneWidget);

      await tester.ensureVisible(find.text('Show all (250 lines)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show all (250 lines)'));
      await tester.pumpAndSettle();

      expect(find.textContaining('line 201'), findsOneWidget);
      expect(find.text('Show less'), findsOneWidget);

      await tester.ensureVisible(find.text('Show less'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show less'));
      await tester.pumpAndSettle();

      expect(find.textContaining('line 201'), findsNothing);
      expect(find.text('Show all (250 lines)'), findsOneWidget);
    });

    testWidgets('cuts error blocks over 200 lines and toggles Show all', (
      tester,
    ) async {
      final lines = <String>[for (var i = 1; i <= 250; i++) 'err line $i']
          .join('\n');
      final controller = HiveTranscriptController(
        initialBlocks: <HiveTranscriptBlock>[
          HiveTranscriptError(id: 'big-err', message: lines),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller, height: 600));

      expect(find.textContaining('err line 201'), findsNothing);
      expect(find.text('Show all (250 lines)'), findsOneWidget);

      await tester.ensureVisible(find.text('Show all (250 lines)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show all (250 lines)'));
      await tester.pumpAndSettle();

      expect(find.textContaining('err line 201'), findsOneWidget);
      expect(find.text('Show less'), findsOneWidget);
    });

    testWidgets(
      'does not count a single trailing newline as an extra line for cut',
      (tester) async {
        final joined = <String>[for (var i = 1; i <= 200; i++) 'line $i']
            .join('\n');
        final lines = '$joined\n';
        final controller = HiveTranscriptController(
          initialBlocks: <HiveTranscriptBlock>[
            HiveTranscriptMessage(id: 'exact-200', markdown: lines),
          ],
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(_view(controller, height: 600));

        expect(find.textContaining('Show all'), findsNothing);
      },
    );

    testWidgets('builds items lazily for 500 blocks', (tester) async {
      final controller = HiveTranscriptController();
      addTearDown(controller.dispose);
      _fill(controller, 500);
      await tester.pumpWidget(_view(controller, height: 400));

      expect(find.text('entry 499', skipOffstage: false), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('entry 499'), findsOneWidget);
      expect(find.text('entry 0', skipOffstage: false), findsNothing);
    });

    testWidgets('follows new blocks while at the bottom', (tester) async {
      final controller = HiveTranscriptController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller, height: 200));
      _fill(controller, 60);
      await tester.pumpAndSettle();

      final state = tester.state<HiveTranscriptViewState>(
        find.byType(HiveTranscriptView),
      );
      final position = _position(tester);
      expect(state.isFollowing, isTrue);
      expect(position.maxScrollExtent, greaterThan(0));
      expect(position.pixels, position.maxScrollExtent);
      expect(find.text('entry 59'), findsOneWidget);

      controller.upsert(
        const HiveTranscriptPlainText(id: 'new', text: 'newest entry'),
      );
      await tester.pumpAndSettle();
      expect(position.pixels, position.maxScrollExtent);
      expect(find.text('newest entry'), findsOneWidget);
      expect(find.text(_labels.jumpToBottom), findsNothing);
    });

    testWidgets('scrolling up pauses following and Jump to bottom resumes', (
      tester,
    ) async {
      final controller = HiveTranscriptController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller, height: 200));
      _fill(controller, 60);
      await tester.pumpAndSettle();

      await tester.drag(find.text('entry 59'), const Offset(0, 300));
      await tester.pumpAndSettle();
      final state = tester.state<HiveTranscriptViewState>(
        find.byType(HiveTranscriptView),
      );
      final position = _position(tester);
      final paused = position.pixels;
      expect(state.isFollowing, isFalse);
      expect(paused, lessThan(position.maxScrollExtent));
      expect(find.text(_labels.jumpToBottom), findsOneWidget);

      controller.upsert(
        const HiveTranscriptPlainText(id: 'new', text: 'newest entry'),
      );
      await tester.pumpAndSettle();
      expect(position.pixels, paused);

      await tester.tap(find.text(_labels.jumpToBottom));
      await tester.pumpAndSettle();
      expect(state.isFollowing, isTrue);
      expect(position.pixels, position.maxScrollExtent);
      expect(find.text('newest entry'), findsOneWidget);
      expect(find.text(_labels.jumpToBottom), findsNothing);
    });

    testWidgets('scrolling back to the bottom resumes following', (
      tester,
    ) async {
      final controller = HiveTranscriptController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller, height: 200));
      _fill(controller, 60);
      await tester.pumpAndSettle();

      await tester.drag(find.text('entry 59'), const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(find.text(_labels.jumpToBottom), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(find.text(_labels.jumpToBottom), findsNothing);
    });

    testWidgets(
      'expanding a block while following pauses following and keeps offset',
      (tester) async {
        final longResult = <String>[
          for (var i = 1; i <= 60; i++) 'result line $i',
        ].join('\n');
        final controller = HiveTranscriptController(
          initialBlocks: <HiveTranscriptBlock>[
            for (var i = 0; i < 30; i++)
              HiveTranscriptPlainText(id: 'p-$i', text: 'entry $i'),
            HiveTranscriptToolResult(id: 'tr-tail', text: longResult),
          ],
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(_view(controller, height: 300));
        await tester.pumpAndSettle();

        final state = tester.state<HiveTranscriptViewState>(
          find.byType(HiveTranscriptView),
        );
        expect(state.isFollowing, isTrue);

        await tester.tap(find.text('Tool result'));
        await tester.pumpAndSettle();

        expect(state.isFollowing, isFalse);
        expect(find.text(_labels.jumpToBottom), findsOneWidget);
        final offsetAfterExpand = _position(tester).pixels;

        controller.upsert(
          const HiveTranscriptPlainText(id: 'new', text: 'newest entry'),
        );
        await tester.pumpAndSettle();
        expect(_position(tester).pixels, offsetAfterExpand);
      },
    );

    testWidgets('swapping controller resets expanded and show-all state', (
      tester,
    ) async {
      final longText = <String>[for (var i = 1; i <= 220; i++) 'line $i']
          .join('\n');
      final controller1 = HiveTranscriptController(
        initialBlocks: <HiveTranscriptBlock>[
          HiveTranscriptMessage(id: 'msg', markdown: longText),
          const HiveTranscriptToolResult(id: 'tr', text: 'first body'),
        ],
      );
      final controller2 = HiveTranscriptController(
        initialBlocks: <HiveTranscriptBlock>[
          HiveTranscriptMessage(id: 'msg', markdown: longText),
          const HiveTranscriptToolResult(id: 'tr', text: 'second body'),
        ],
      );
      addTearDown(controller1.dispose);
      addTearDown(controller2.dispose);

      await tester.pumpWidget(_view(controller1, height: 600));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tool result'));
      await tester.pumpAndSettle();
      expect(find.text('first body'), findsOneWidget);

      await tester.ensureVisible(find.text('Show all (220 lines)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show all (220 lines)'));
      await tester.pumpAndSettle();
      expect(find.text('Show less'), findsOneWidget);

      await tester.pumpWidget(_view(controller2, height: 600));
      await tester.pumpAndSettle();

      expect(find.text('second body'), findsNothing);
      expect(find.text('Show all (220 lines)'), findsOneWidget);
    });

    testWidgets('tool call exposes input preview in semantics value', (
      tester,
    ) async {
      final controller = HiveTranscriptController(
        initialBlocks: <HiveTranscriptBlock>[
          const HiveTranscriptToolCall(
            id: 'tc',
            name: 'read_file',
            input: 'path: lib/main.dart\nline: 1',
          ),
        ],
      );
      addTearDown(controller.dispose);
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(_view(controller));
        final toolNode = find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == 'read_file',
        );
        expect(tester.getSemantics(toolNode).value, 'path: lib/main.dart');
      } finally {
        handle.dispose();
      }
    });

    testWidgets(
      'long tool name shows Tooltip and unbroken body wraps cleanly',
      (tester) async {
        const longName =
            'very_long_tool_name_that_ellipsizes_in_a_narrow_transcript_pane';
        final longUnbroken = 'x' * 240;
        final controller = HiveTranscriptController(
          initialBlocks: <HiveTranscriptBlock>[
            HiveTranscriptToolCall(
              id: 'tc',
              name: longName,
              input: longUnbroken,
            ),
          ],
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(_view(controller, width: 260, height: 300));

        final tooltips = tester.widgetList<Tooltip>(find.byType(Tooltip));
        expect(tooltips.any((t) => t.message == longName), isTrue);

        await tester.tap(find.text(longName));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('final result renders only supplied metric chips', (
      tester,
    ) async {
      final controller = HiveTranscriptController(
        initialBlocks: <HiveTranscriptBlock>[
          const HiveTranscriptFinalResult(
            id: 'fin',
            statusLabel: 'Completed',
            tone: HiveFeedbackTone.success,
            metrics: <HiveTranscriptMetric>[
              HiveTranscriptMetric(label: 'Cost', value: r'$0.04'),
            ],
          ),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller));

      expect(find.byType(HiveReadOnlyChip), findsOneWidget);
      expect(find.text(r'Cost: $0.04'), findsOneWidget);
    });

    testWidgets('stderr plain text uses stderr-marker and danger color', (
      tester,
    ) async {
      final controller = HiveTranscriptController(
        initialBlocks: <HiveTranscriptBlock>[
          const HiveTranscriptPlainText(
            id: 'err',
            text: 'fatal: auth expired',
            stream: HiveLogStream.stderr,
          ),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller));

      expect(
        find.byKey(const ValueKey<String>('stderr-marker')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Error: fatal: auth expired'),
        findsOneWidget,
      );
      final text = tester.widget<Text>(find.text('fatal: auth expired'));
      expect(text.style?.color, HiveColors.dark.danger);
    });

    for (final entry in <String, ThemeData>{
      'dark': HiveTheme.dark(),
      'light': HiveTheme.light(),
    }.entries) {
      testWidgets('meets accessibility guidelines (${entry.key})', (
        tester,
      ) async {
        final controller = HiveTranscriptController(
          initialBlocks: const <HiveTranscriptBlock>[
            HiveTranscriptMessage(id: 'm1', markdown: 'Checked files.'),
            HiveTranscriptThinking(id: 'th', text: 'Planning next edit'),
            HiveTranscriptToolCall(
              id: 'tc',
              name: 'edit_file',
              input: 'lib/app.dart',
            ),
            HiveTranscriptToolResult(id: 'tr', text: 'Updated 1 file'),
            HiveTranscriptError(id: 'err', message: 'Lint warning'),
            HiveTranscriptFinalResult(
              id: 'fin',
              statusLabel: 'Succeeded',
              tone: HiveFeedbackTone.success,
              metrics: <HiveTranscriptMetric>[
                HiveTranscriptMetric(label: 'Tokens', value: '1,240'),
              ],
            ),
            HiveTranscriptPlainText(id: 'pt', text: 'Done'),
          ],
        );
        addTearDown(controller.dispose);
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _view(controller, theme: entry.value, height: 800),
          );
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
        } finally {
          handle.dispose();
        }
      });
    }
  });

  group('streamed text (#597)', () {
    /// The faded parts of the transcript, as (text, hidden) in paint order.
    List<(String, double)> fading(WidgetTester tester) => [
      for (final mask
          in tester.allRenderObjects.toSet().whereType<RenderHiveFadeMask>())
        for (final (:start, :end, :hidden) in mask.fading)
          (
            find
                .descendant(
                  of: find.byElementPredicate((e) => e.renderObject == mask),
                  matching: find.byType(RichText),
                )
                .evaluate()
                .map((e) => (e.widget as RichText).text.toPlainText())
                .first
                .substring(start, end),
            hidden,
          ),
    ];

    HiveTranscriptMessage message(String markdown, {bool streaming = true}) =>
        HiveTranscriptMessage(
          id: 'm',
          markdown: markdown,
          streaming: streaming,
        );

    Future<HiveTranscriptController> open(
      WidgetTester tester,
      String markdown, {
      double height = 400,
    }) async {
      final controller = HiveTranscriptController(
        initialBlocks: <HiveTranscriptBlock>[message(markdown)],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller, height: height));
      return controller;
    }

    testWidgets('fades in only the words that arrive', (tester) async {
      final controller = await open(tester, 'The first');
      await tester.pump();
      expect(fading(tester), isEmpty);

      controller.upsert(message('The first words'));
      await tester.pump();
      expect(fading(tester), <(String, double)>[(' words', 1)]);

      await tester.pump(const Duration(milliseconds: 60));
      controller.upsert(message('The first words and more'));
      await tester.pump();
      final both = fading(tester);
      expect(both.map((f) => f.$1), <String>[' words', ' and more']);
      expect(both.first.$2, allOf(greaterThan(0), lessThan(1)));

      await tester.pumpAndSettle();
      expect(fading(tester), isEmpty);
    });

    testWidgets('fades in new paragraphs, code and new messages', (
      tester,
    ) async {
      final controller = await open(tester, 'One');
      controller.upsert(message('One\n\nTwo\n\n```\ncode\n```'));
      await tester.pump();
      expect(fading(tester).map((f) => f.$1), <String>['Two', 'code']);
      await tester.pumpAndSettle();

      controller.upsert(
        const HiveTranscriptMessage(id: 'n', markdown: 'Next', streaming: true),
      );
      await tester.pump();
      expect(fading(tester).map((f) => f.$1), <String>['Next']);
      await tester.pumpAndSettle();
    });

    testWidgets('never fades text already shown', (tester) async {
      // A line that turns into a table header is mounted again.
      final controller = await open(tester, '| Name | Size |');
      controller.upsert(message('| Name | Size |\n|---|---|'));
      await tester.pump();
      expect(find.byType(Table), findsOneWidget);
      expect(fading(tester), isEmpty);

      controller.upsert(message('| Name | Size |\n|---|---|'));
      await tester.pump();
      expect(fading(tester), isEmpty);
    });

    testWidgets('finished messages and Show all never fade', (tester) async {
      String lines(int count) =>
          [for (var i = 0; i < count; i++) 'line $i'].join('\n');
      final controller = await open(tester, lines(250));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_showAll(250)));
      await tester.pump();
      expect(find.textContaining('line 249'), findsOneWidget);
      expect(fading(tester), isEmpty);

      controller.upsert(message('${lines(250)} end', streaming: false));
      await tester.pump();
      expect(fading(tester), isEmpty);
      await tester.pumpAndSettle();
    });

    testWidgets('text that arrived off screen does not fade when scrolled to', (
      tester,
    ) async {
      final controller = HiveTranscriptController();
      addTearDown(controller.dispose);
      _fill(controller, 60);
      controller.upsert(message('Start'));
      await tester.pumpWidget(_view(controller, height: 200));
      await tester.pumpAndSettle();
      _position(tester).jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.text('Start'), findsNothing);

      controller
        ..upsert(message('Start and end'))
        ..upsert(
          const HiveTranscriptMessage(
            id: 'later',
            markdown: 'Later',
            streaming: true,
          ),
        );
      await tester.pump();
      expect(_position(tester).pixels, 0);

      for (var i = 0; i < 4; i++) {
        _position(tester).jumpTo(_position(tester).maxScrollExtent);
        await tester.pump();
      }
      expect(find.text('Later'), findsOneWidget);
      expect(fading(tester), isEmpty);
      await tester.pumpAndSettle();
    });

    testWidgets('reduced motion shows new words at once', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final controller = await open(tester, 'One');
      controller
        ..upsert(message('One two\n\nThree'))
        ..upsert(
          const HiveTranscriptMessage(id: 'n', markdown: 'N', streaming: true),
        );
      await tester.pump();
      expect(find.text('Three'), findsOneWidget);
      expect(fading(tester), isEmpty);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('a chunk rebuilds only the block it changes', (tester) async {
      final controller = await open(tester, 'First\n\n- a\n- b\n\nLast');
      final first = tester.widget(find.text('First'));
      final item = tester.widget(find.text('a'));
      controller.upsert(message('First\n\n- a\n- b\n\nLast words'));
      await tester.pump();
      expect(tester.widget(find.text('First')), same(first));
      expect(tester.widget(find.text('a')), same(item));
      expect(find.text('Last words'), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('an open fence keeps its highlighter while it streams', (
      tester,
    ) async {
      State<StatefulWidget> fence() => tester.state(
        find.byWidgetPredicate((w) => '${w.runtimeType}' == '_CodeBody'),
      );
      final controller = await open(tester, 'Run:\n\n```dart\nfinal a');
      final state = fence();

      for (final markdown in <String>[
        'Run:\n\n```dart\nfinal a = 1;',
        'Run:\n\n```dart\nfinal a = 1;\n```',
        'Run:\n\n```dart\nfinal a = 1;\n```\n\nDone',
      ]) {
        controller.upsert(message(markdown));
        await tester.pump();
        expect(fence(), same(state));
        expect(fading(tester), hasLength(lessThanOrEqualTo(2)));
      }
      expect(find.text('final a = 1;'), findsOneWidget);
      expect(fading(tester).map((f) => f.$1), contains(' = 1;'));
      await tester.pumpAndSettle();
    });

    testWidgets('a paragraph that never faded unmounts cleanly', (
      tester,
    ) async {
      await open(tester, 'Still');
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });

    testWidgets('keeps a selection and copies it while words fade in', (
      tester,
    ) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied =
                (call.arguments as Map<Object?, Object?>)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final controller = await open(tester, 'Selected text\n\nLast');
      final target = tester.getRect(find.text('Selected text'));
      final gesture = await tester.startGesture(
        target.centerLeft,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveTo(target.center);
      await tester.pump();
      await gesture.moveTo(target.centerRight);
      await gesture.up();
      await tester.pump();

      controller.upsert(message('Selected text\n\nLast words'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();
      expect(copied, 'Selected text');
    });

    testWidgets('selecting the words that are fading in keeps painting', (
      tester,
    ) async {
      final controller = await open(tester, 'Some');
      controller.upsert(message('Some fading words'));
      await tester.pump();
      final target = tester.getRect(find.text('Some fading words'));
      final gesture = await tester.startGesture(
        target.centerLeft,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveTo(target.center);
      await tester.pump();
      await gesture.moveTo(target.centerRight);
      await tester.pump(const Duration(milliseconds: 50));
      expect(fading(tester), isNotEmpty);
      expect(tester.takeException(), isNull);
      await gesture.up();
      await tester.pumpAndSettle();
    });
  });

  group('turn status (#597)', () {
    testWidgets('Working is a live region with its label', (tester) async {
      final handle = tester.ensureSemantics();
      final controller = HiveTranscriptController(
        initialBlocks: const <HiveTranscriptBlock>[
          HiveTranscriptWorking(id: 'w', label: 'Working'),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller, framed: false));
      expect(
        tester.getSemantics(find.text('Working')),
        matchesSemantics(label: 'Working', isLiveRegion: true),
      );
      handle.dispose();
    });

    testWidgets('a titled thought is one line that expands to its text', (
      tester,
    ) async {
      final controller = HiveTranscriptController(
        initialBlocks: const <HiveTranscriptBlock>[
          HiveTranscriptThinking(
            id: 't',
            text: 'Some reasoning',
            title: 'Thinking',
            detail: 'Reading',
            running: true,
          ),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller, framed: false));
      expect(find.byType(HiveSpinner), findsOneWidget);
      expect(
        tester.getCenter(find.text('Reading')).dy,
        closeTo(tester.getCenter(find.text('Thinking')).dy, 2),
      );
      expect(find.text('Some reasoning'), findsNothing);

      await tester.tap(find.text('Thinking'));
      controller.upsert(
        const HiveTranscriptThinking(
          id: 't',
          text: 'Some reasoning',
          title: 'Thought',
          detail: '7s',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(HiveSpinner), findsNothing);
      expect(find.text('7s'), findsOneWidget);
      expect(find.text('Some reasoning'), findsOneWidget);
    });
  });

  group('HiveTranscriptToolCall thin row', () {
    testWidgets(
      'lays name and preview on one line, is thinner than thinking, and '
      'hides paths and diffs while collapsed',
      (tester) async {
        final controller = HiveTranscriptController(
          initialBlocks: const <HiveTranscriptBlock>[
            HiveTranscriptThinking(id: 'th', text: 'Planning'),
            HiveTranscriptToolCall(
              id: 'tc',
              name: 'read_file',
              input: 'path: lib/main.dart\nline: 1',
              paths: <String>['lib/main.dart', 'lib/app.dart'],
              diffs: <HiveTranscriptDiff>[
                HiveTranscriptDiff(
                  path: 'lib/main.dart',
                  diff: '--- a/lib/main.dart\n+++ b/lib/main.dart\n-old\n+new',
                ),
              ],
            ),
          ],
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(_view(controller));

        final nameCenter = tester.getCenter(find.text('read_file')).dy;
        final previewCenter = tester
            .getCenter(find.text('path: lib/main.dart'))
            .dy;
        expect((nameCenter - previewCenter).abs(), lessThanOrEqualTo(2));

        final thinkingHeader = tester.getSize(
          find.ancestor(
            of: find.text('Thinking'),
            matching: find.byType(HiveInteraction),
          ),
        );
        final toolHeader = tester.getSize(
          find.ancestor(
            of: find.text('read_file'),
            matching: find.byType(HiveInteraction),
          ),
        );
        expect(toolHeader.height, lessThan(thinkingHeader.height));

        expect(find.text('lib/app.dart'), findsNothing);
        expect(find.text('+new'), findsNothing);
      },
    );

    testWidgets(
      'expands to paths, diff with gutter-only tones, and full input body',
      (tester) async {
        final controller = HiveTranscriptController(
          initialBlocks: const <HiveTranscriptBlock>[
            HiveTranscriptToolCall(
              id: 'tc',
              name: 'edit_file',
              input: 'target: lib/main.dart\nmode: patch',
              paths: <String>['lib/other.dart'],
              diffs: <HiveTranscriptDiff>[
                HiveTranscriptDiff(
                  path: 'lib/main.dart',
                  diff:
                      '--- a/lib/main.dart\n+++ b/lib/main.dart\n'
                      '-old line\n+new line\n context',
                ),
              ],
            ),
          ],
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(_view(controller, height: 600));

        await tester.tap(find.text('edit_file'));
        await tester.pumpAndSettle();

        expect(find.text('lib/other.dart'), findsOneWidget);
        expect(find.text('lib/main.dart'), findsOneWidget);
        expect(find.text('target: lib/main.dart\nmode: patch'), findsOneWidget);

        // Text stays onSurface; only gutter markers use success/danger.
        final plusText = tester.widget<Text>(find.text('+new line'));
        expect(plusText.style?.color, HiveColors.dark.onSurface);
        final minusText = tester.widget<Text>(find.text('-old line'));
        expect(minusText.style?.color, HiveColors.dark.onSurface);

        bool hasGutterColor(Finder row, Color color) {
          final boxes = tester.widgetList<DecoratedBox>(
            find.descendant(of: row, matching: find.byType(DecoratedBox)),
          );
          return boxes.any((b) {
            final dec = b.decoration;
            return dec is BoxDecoration && dec.color == color;
          });
        }

        final plusRow = find.ancestor(
          of: find.text('+new line'),
          matching: find.byType(IntrinsicHeight),
        );
        final minusRow = find.ancestor(
          of: find.text('-old line'),
          matching: find.byType(IntrinsicHeight),
        );
        final headerPlusRow = find.ancestor(
          of: find.text('+++ b/lib/main.dart'),
          matching: find.byType(IntrinsicHeight),
        );
        final headerMinusRow = find.ancestor(
          of: find.text('--- a/lib/main.dart'),
          matching: find.byType(IntrinsicHeight),
        );

        expect(hasGutterColor(plusRow, HiveColors.dark.success), isTrue);
        expect(hasGutterColor(minusRow, HiveColors.dark.danger), isTrue);
        expect(hasGutterColor(headerPlusRow, HiveColors.dark.success), isFalse);
        expect(hasGutterColor(headerMinusRow, HiveColors.dark.danger), isFalse);
      },
    );

    testWidgets('long path ellipsizes on one line with tooltip', (
      tester,
    ) async {
      const longPath =
          'packages/very_long_feature_module/lib/src/presentation/'
          'nested/deeply/transcript_entry_mapper.dart';
      final controller = HiveTranscriptController(
        initialBlocks: <HiveTranscriptBlock>[
          const HiveTranscriptToolCall(
            id: 'tc',
            name: 'read_file',
            input: 'read',
            paths: <String>[longPath],
          ),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller, width: 320, height: 400));

      await tester.tap(find.text('read_file'));
      await tester.pumpAndSettle();

      final pathText = tester.widget<Text>(find.text(longPath));
      expect(pathText.maxLines, 1);
      expect(pathText.overflow, TextOverflow.ellipsis);

      final tooltips = tester.widgetList<HiveTooltip>(find.byType(HiveTooltip));
      expect(tooltips.any((t) => t.message == longPath), isTrue);
    });

    testWidgets('cuts diffs over 200 lines and toggles Show all', (
      tester,
    ) async {
      final diffLines = <String>[
        for (var i = 1; i <= 250; i++) '+added line $i',
      ].join('\n');
      final controller = HiveTranscriptController(
        initialBlocks: <HiveTranscriptBlock>[
          HiveTranscriptToolCall(
            id: 'tc',
            name: 'edit_file',
            input: 'patch',
            diffs: <HiveTranscriptDiff>[
              HiveTranscriptDiff(path: 'lib/a.dart', diff: diffLines),
            ],
          ),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller, height: 600));

      await tester.tap(find.text('edit_file'));
      await tester.pumpAndSettle();

      expect(find.text('Show all (250 lines)'), findsOneWidget);
      expect(find.text('+added line 250'), findsNothing);

      await tester.ensureVisible(find.text('Show all (250 lines)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show all (250 lines)'));
      await tester.pumpAndSettle();

      expect(find.text('Show less'), findsOneWidget);
      expect(find.text('+added line 250'), findsOneWidget);
    });
  });

  group('HiveTranscriptUserMessage', () {
    test('asserts when text is blank and attachments are empty', () {
      expect(() => HiveTranscriptUserMessage(id: 'x'), throwsAssertionError);
      expect(
        () => HiveTranscriptUserMessage(id: 'x', text: '   '),
        throwsAssertionError,
      );
    });

    testWidgets('renders text bubble, attachments, and attachments-only', (
      tester,
    ) async {
      final controller = HiveTranscriptController(
        initialBlocks: <HiveTranscriptBlock>[
          HiveTranscriptUserMessage(id: 'u1', text: 'Please check the logs.'),
          HiveTranscriptUserMessage(
            id: 'u2',
            text: 'Here are the files.',
            attachments: const <HiveAttachmentCard>[
              HiveAttachmentCard.file(fileName: 'error.log'),
              HiveAttachmentCard.file(fileName: 'trace.json'),
            ],
          ),
          HiveTranscriptUserMessage(
            id: 'u3',
            text: '  ',
            attachments: const <HiveAttachmentCard>[
              HiveAttachmentCard.video(fileName: 'only-attachment.mp4'),
            ],
          ),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller, height: 600));

      expect(find.text('Please check the logs.'), findsOneWidget);
      expect(find.text('Here are the files.'), findsOneWidget);
      expect(find.bySubtype<HiveAttachmentCard>(), findsNWidgets(3));
      expect(find.text('only-attachment.mp4'), findsOneWidget);
      expect(find.text('  '), findsNothing);
    });

    testWidgets('cuts user message over 200 lines and toggles Show all', (
      tester,
    ) async {
      final lines = <String>[for (var i = 1; i <= 250; i++) 'user line $i']
          .join('\n');
      final controller = HiveTranscriptController(
        initialBlocks: <HiveTranscriptBlock>[
          HiveTranscriptUserMessage(id: 'u-cut', text: lines),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller, height: 600));

      expect(find.text('Show all (250 lines)'), findsOneWidget);
      await tester.ensureVisible(find.text('Show all (250 lines)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show all (250 lines)'));
      await tester.pumpAndSettle();

      expect(find.text('Show less'), findsOneWidget);
    });
  });

  group('HiveTranscriptPlan', () {
    testWidgets('renders status icons and semantics, and handles empty items', (
      tester,
    ) async {
      final controller = HiveTranscriptController(
        initialBlocks: <HiveTranscriptBlock>[
          const HiveTranscriptPlan(
            id: 'p1',
            title: 'Implementation plan',
            items: <HiveTranscriptPlanItem>[
              HiveTranscriptPlanItem(
                text: 'Run tests',
                status: HiveTranscriptPlanStatus.completed,
                statusLabel: 'Completed',
              ),
              HiveTranscriptPlanItem(
                text: 'Update widgets',
                status: HiveTranscriptPlanStatus.inProgress,
                statusLabel: 'In progress',
              ),
              HiveTranscriptPlanItem(
                text: 'Commit changes',
                status: HiveTranscriptPlanStatus.pending,
                statusLabel: 'Pending',
              ),
            ],
          ),
          const HiveTranscriptPlan(
            id: 'p2',
            title: 'Empty plan',
            items: <HiveTranscriptPlanItem>[],
          ),
        ],
      );
      addTearDown(controller.dispose);
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(_view(controller, height: 600));

        expect(find.text('Implementation plan'), findsOneWidget);
        expect(find.text('Empty plan'), findsOneWidget);

        final icons = tester.widgetList<HiveIcon>(find.byType(HiveIcon));
        expect(icons.any((i) => i.icon == HiveIcons.check), isTrue);
        expect(icons.any((i) => i.icon == HiveIcons.play), isTrue);
        expect(icons.any((i) => i.icon == HiveIcons.clock), isTrue);

        expect(find.bySemanticsLabel('Completed: Run tests'), findsOneWidget);
        expect(
          find.bySemanticsLabel('In progress: Update widgets'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('Pending: Commit changes'),
          findsOneWidget,
        );
      } finally {
        handle.dispose();
      }
    });
  });

  group('HiveTranscriptEditedFiles', () {
    testWidgets('lists paths with ellipsis/tooltip and renders empty header', (
      tester,
    ) async {
      const longPath =
          'packages/very_long_feature_module/lib/src/presentation/'
          'nested/deeply/edited_file_name.dart';
      final controller = HiveTranscriptController(
        initialBlocks: <HiveTranscriptBlock>[
          const HiveTranscriptEditedFiles(
            id: 'ef1',
            title: 'Edited files',
            paths: <String>['lib/a.dart', longPath],
          ),
          const HiveTranscriptEditedFiles(id: 'ef2', title: 'No files edited'),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller, width: 320, height: 400));

      expect(find.text('Edited files'), findsOneWidget);
      expect(find.text('No files edited'), findsOneWidget);
      expect(find.text('lib/a.dart'), findsOneWidget);

      final pathText = tester.widget<Text>(find.text(longPath));
      expect(pathText.maxLines, 1);
      expect(pathText.overflow, TextOverflow.ellipsis);

      final tooltips = tester.widgetList<HiveTooltip>(find.byType(HiveTooltip));
      expect(tooltips.any((t) => t.message == longPath), isTrue);
    });

    testWidgets(
      'shows counts, Created/Deleted labels, expands inline diff, and keeps '
      'expanded state across upsert',
      (tester) async {
        final labels = HiveTranscriptEditedFilesLabels(
          created: 'Created',
          deleted: 'Deleted',
          lineCounts: (added, removed) => '$added added, $removed removed',
          diff: HiveDiffLabels(
            semanticLabel: 'Diff',
            addedLine: 'Added',
            removedLine: 'Removed',
            empty: 'No changes',
            truncated: (shown, total) => 'Showing $shown of $total',
          ),
        );
        HiveTranscriptEditedFiles buildBlock() => HiveTranscriptEditedFiles(
          id: 'ef-diffs',
          title: 'Edited files',
          labels: labels,
          files: <HiveTranscriptEditedFile>[
            HiveTranscriptEditedFile(
              path: 'lib/app.dart',
              diff: HiveDiffDocument.fromTexts(
                oldText: 'final a = 1;\nfinal b = 2;\n',
                newText: 'final a = 1;\nfinal b = 3;\nfinal c = 4;\n',
              ),
            ),
            HiveTranscriptEditedFile(
              path: 'lib/new_file.dart',
              status: HiveDiffFileStatus.created,
              diff: HiveDiffDocument.fromTexts(
                oldText: null,
                newText: 'void added() {}\n',
              ),
            ),
            HiveTranscriptEditedFile(
              path: 'lib/old_file.dart',
              status: HiveDiffFileStatus.deleted,
              diff: HiveDiffDocument.fromTexts(
                oldText: 'void removed() {}\n',
                newText: '',
              ),
            ),
            const HiveTranscriptEditedFile(path: 'lib/legacy.dart'),
          ],
        );

        final controller = HiveTranscriptController(
          initialBlocks: <HiveTranscriptBlock>[buildBlock()],
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(_view(controller, width: 640, height: 600));

        expect(find.text('+2'), findsOneWidget);
        expect(find.text('-1'), findsNWidgets(2));
        expect(find.text('Created'), findsOneWidget);
        expect(find.text('Deleted'), findsOneWidget);
        expect(find.text('lib/legacy.dart'), findsOneWidget);
        expect(find.byType(HiveDiffView), findsNothing);

        await tester.tap(find.text('lib/app.dart'));
        await tester.pumpAndSettle();
        expect(find.byType(HiveDiffView), findsOneWidget);

        controller.upsert(buildBlock());
        await tester.pumpAndSettle();
        expect(find.byType(HiveDiffView), findsOneWidget);
      },
    );
  });

  group('HiveTranscriptDivider', () {
    testWidgets('renders label centered between two hairlines', (tester) async {
      final controller = HiveTranscriptController(
        initialBlocks: <HiveTranscriptBlock>[
          const HiveTranscriptDivider(
            id: 'd1',
            label: 'Harness changed to Codex',
          ),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller));

      expect(find.text('Harness changed to Codex'), findsOneWidget);

      final hairlines = tester
          .widgetList<Container>(
            find.descendant(
              of: find.byType(HiveTranscriptView),
              matching: find.byType(Container),
            ),
          )
          .where(
            (c) =>
                c.constraints?.maxHeight == HiveElevation.dark.hairline &&
                c.color == HiveColors.dark.borderSubtle,
          );
      expect(hairlines.length, 2);
    });

    testWidgets('running announces its label beside a spinner', (tester) async {
      final semantics = tester.ensureSemantics();
      final controller = HiveTranscriptController(
        initialBlocks: const <HiveTranscriptBlock>[
          HiveTranscriptDivider(id: 'd', label: 'Compacting', running: true),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller));

      expect(find.byType(HiveSpinner), findsOneWidget);
      expect(
        tester.getSemantics(find.text('Compacting')),
        isSemantics(isLiveRegion: true),
      );
      semantics.dispose();
    });

    testWidgets('markdown opens and closes by click and keyboard', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final controller = HiveTranscriptController(
        initialBlocks: const <HiveTranscriptBlock>[
          HiveTranscriptDivider(
            id: 'd',
            label: 'Compacted',
            markdown: 'The summary',
          ),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller));
      expect(find.byType(HiveMarkdownView), findsNothing);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Compacted')),
        isSemantics(isButton: true, hasExpandedState: true, isExpanded: false),
      );

      final ring = find.byType(HiveFocusRing);
      for (var i = 0; i < 6; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        if (tester.widget<HiveFocusRing>(ring).focused) break;
      }
      expect(tester.widget<HiveFocusRing>(ring).focused, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(HiveMarkdownView), findsOneWidget);

      await tester.tap(find.text('Compacted'));
      await tester.pumpAndSettle();
      expect(find.byType(HiveMarkdownView), findsNothing);
      semantics.dispose();
    });

    testWidgets('dense tool call chevron sits at trailing edge', (
      tester,
    ) async {
      final controller = HiveTranscriptController(
        initialBlocks: const <HiveTranscriptBlock>[
          HiveTranscriptToolCall(
            id: 'tc-dense',
            name: 'Edit',
            input: '{"file_path":"a"}',
          ),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller, width: 800, height: 200));

      final rowRight = tester.getTopRight(find.byType(HiveTranscriptView)).dx;
      final chevronRight = tester
          .getTopRight(
            find.byWidgetPredicate(
              (w) => w is HiveIcon && w.icon == HiveIcons.chevronDown,
            ),
          )
          .dx;
      // Outer padding (space2) + _Disclosure padding (space2).
      final expectedMaxInset =
          HiveSpacing.standard.space2 * 2 + HiveElevation.dark.hairline + 1;
      expect(rowRight - chevronRight, lessThanOrEqualTo(expectedMaxInset));
    });
  });

  group('HiveTranscriptSlot', () {
    testWidgets('fires child callback and preserves state across upsert', (
      tester,
    ) async {
      var pressed = 0;
      final controller = HiveTranscriptController(
        initialBlocks: <HiveTranscriptBlock>[
          HiveTranscriptSlot(
            id: 'slot-1',
            child: _CounterSlot(onPressed: () => pressed++),
          ),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller));

      expect(find.text('Count: 0'), findsOneWidget);
      await tester.tap(find.text('Increment'));
      await tester.pump();
      expect(pressed, 1);
      expect(find.text('Count: 1'), findsOneWidget);

      controller.upsert(
        const HiveTranscriptMessage(id: 'm-after', markdown: 'Streamed reply'),
      );
      await tester.pump();
      expect(find.text('Count: 1'), findsOneWidget);
    });
  });

  group('Chat mode & turn metadata (#527)', () {
    const claudeVisual = NodeVisual(
      icon: HiveIcons.harnessClaudeCode,
      labelKey: 'claude',
    );

    testWidgets('user bubble has maxWidth 560, right alignment, and 8px tail', (
      tester,
    ) async {
      final controller = HiveTranscriptController(
        initialBlocks: <HiveTranscriptBlock>[
          HiveTranscriptUserMessage(
            id: 'u1',
            text:
                'This is a very long user prompt that should wrap at the '
                '560px maximum bubble width instead of stretching across the '
                'entire 1200px viewport.',
          ),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller, width: 1200, height: 400));

      final bubbleFinder = find.ancestor(
        of: find.textContaining('This is a very long user prompt'),
        matching: find.byType(Container),
      );
      final bubbleBox = tester.getRect(bubbleFinder.first);
      expect(bubbleBox.width, lessThanOrEqualTo(560));

      final listRect = tester.getRect(find.byType(ListView));
      // ListView has space2 (16) padding on all sides.
      expect(bubbleBox.right, closeTo(listRect.right - 16, 0.5));

      final container = tester.widget<Container>(bubbleFinder.first);
      final decoration = container.decoration! as BoxDecoration;
      final resolved = decoration.borderRadius!.resolve(TextDirection.ltr);
      expect(resolved.topLeft, const Radius.circular(12));
      expect(resolved.topRight, const Radius.circular(12));
      expect(resolved.bottomLeft, const Radius.circular(12));
      expect(resolved.bottomRight, const Radius.circular(4));
    });

    testWidgets('default mode omits Chat author and meta rows', (tester) async {
      final controller = HiveTranscriptController(
        initialBlocks: <HiveTranscriptBlock>[
          HiveTranscriptUserMessage(id: 'u1', text: 'Run tests'),
          const HiveTranscriptMessage(id: 'm1', markdown: 'All good.'),
          const HiveTranscriptThinking(id: 'th', text: 'Thinking'),
          const HiveTranscriptToolCall(id: 'tc', name: 'read_file', input: 'a'),
          const HiveTranscriptToolResult(id: 'tr', text: 'ok'),
          const HiveTranscriptError(id: 'err', message: 'oops'),
          const HiveTranscriptFinalResult(
            id: 'fin',
            statusLabel: 'Succeeded',
            tone: HiveFeedbackTone.success,
          ),
          const HiveTranscriptPlainText(id: 'pt', text: 'done'),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller, height: 800));

      expect(find.byType(HiveAgentAvatar), findsNothing);
      expect(find.byType(HiveIconButton), findsNothing);
      expect(find.bySemanticsLabel('Copy message'), findsNothing);
    });

    testWidgets('user meta renders copy button and time with tooltip', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        var copied = 0;
        const fullDate = 'Tuesday, December 8, 2026 at 2:34 PM';
        final controller = HiveTranscriptController(
          initialBlocks: <HiveTranscriptBlock>[
            HiveTranscriptUserMessage(
              id: 'u1',
              text: 'Hello',
              meta: HiveTranscriptMessageMeta(
                time: '2:34 PM',
                fullDateTime: fullDate,
                copyLabel: 'Copy message',
                onCopy: () => copied++,
              ),
            ),
          ],
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(_view(controller));

        final copyButton = find.bySemanticsLabel('Copy message');
        expect(copyButton, findsOneWidget);
        await tester.tap(copyButton);
        await tester.pump();
        expect(copied, 1);

        final timeFinder = find.text('2:34 PM');
        expect(timeFinder, findsOneWidget);
        final tooltipFinder = find.ancestor(
          of: timeFinder,
          matching: find.byType(HiveTooltip),
        );
        expect(
          tester.widget<HiveTooltip>(tooltipFinder.first).message,
          fullDate,
        );

        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);
        await gesture.moveTo(tester.getCenter(timeFinder));
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(find.text(fullDate), findsOneWidget);
      } finally {
        handle.dispose();
      }
    });

    testWidgets('HiveTranscriptTurnAuthor renders avatar and optional label', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        final controller = HiveTranscriptController(
          initialBlocks: const <HiveTranscriptBlock>[
            HiveTranscriptTurnAuthor(
              id: 'a1',
              visual: claudeVisual,
              harnessName: 'Claude Code',
              settingsLabel: 'Claude Code · claude-opus-5-5 · High',
            ),
            HiveTranscriptTurnAuthor(
              id: 'a2',
              visual: claudeVisual,
              harnessName: 'Legacy Harness',
            ),
          ],
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(_view(controller));

        expect(find.byType(HiveAgentAvatar), findsNWidgets(2));
        expect(
          find.text('Claude Code · claude-opus-5-5 · High'),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel('Claude Code'), findsOneWidget);
        expect(find.bySemanticsLabel('Legacy Harness'), findsOneWidget);
        expect(find.text('Legacy Harness'), findsNothing);
      } finally {
        handle.dispose();
      }
    });

    testWidgets('HiveTranscriptTurnMeta aligns start and triggers copy', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        var copied = 0;
        const fullDate = 'Tuesday, December 8, 2026 at 2:35 PM';
        final controller = HiveTranscriptController(
          initialBlocks: <HiveTranscriptBlock>[
            HiveTranscriptTurnMeta(
              id: 'tm1',
              meta: HiveTranscriptMessageMeta(
                time: '2:35 PM',
                fullDateTime: fullDate,
                copyLabel: 'Copy reply',
                onCopy: () => copied++,
              ),
            ),
          ],
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(_view(controller, width: 800));

        final copyFinder = find.bySemanticsLabel('Copy reply');
        expect(copyFinder, findsOneWidget);
        await tester.tap(copyFinder);
        await tester.pump();
        expect(copied, 1);

        expect(find.text('2:35 PM'), findsOneWidget);
        final listRect = tester.getRect(find.byType(ListView));
        final copyRect = tester.getRect(copyFinder);
        expect(copyRect.left, closeTo(listRect.left + 16, 1.0));
      } finally {
        handle.dispose();
      }
    });

    for (final entry in <String, ThemeData>{
      'dark': HiveTheme.dark(),
      'light': HiveTheme.light(),
    }.entries) {
      testWidgets('HiveTranscriptPermissionRequest (${entry.key})', (
        tester,
      ) async {
        final controller = HiveTranscriptController(
          initialBlocks: <HiveTranscriptBlock>[
            HiveTranscriptPermissionRequest(
              id: 'perm-1',
              title: 'Claude Code wants to run a command',
              command: 'flutter test --tags golden',
              statusLabel: 'Waiting for your approval',
              actions: <Widget>[
                HiveButton(
                  label: 'Allow once',
                  size: HiveButtonSize.small,
                  variant: HiveButtonVariant.secondary,
                  onPressed: () {},
                ),
                HiveButton(
                  label: 'Reject',
                  size: HiveButtonSize.small,
                  variant: HiveButtonVariant.ghost,
                  onPressed: () {},
                ),
              ],
            ),
            const HiveTranscriptPermissionRequest(
              id: 'perm-2',
              title: 'Allow file write?',
              statusLabel: 'Approved',
            ),
          ],
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _view(controller, theme: entry.value, height: 600),
        );

        final expectedWarning = entry.value.extension<HiveColors>()!.warning;
        final cardFinder = find.ancestor(
          of: find.text('Claude Code wants to run a command'),
          matching: find.byType(Container),
        );
        final container = tester.widget<Container>(cardFinder.first);
        final decoration = container.decoration! as BoxDecoration;
        expect(decoration.border!.top.color, expectedWarning);

        expect(find.byType(HiveCodeBlock), findsOneWidget);
        expect(find.text('flutter test --tags golden'), findsOneWidget);
        expect(find.text('Allow once'), findsOneWidget);
        expect(find.text('Reject'), findsOneWidget);

        final statusFinder = find.text('Waiting for your approval');
        expect(statusFinder, findsOneWidget);
        final semanticsFinder = find.ancestor(
          of: statusFinder,
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.liveRegion == true,
          ),
        );
        expect(semanticsFinder, findsOneWidget);
      });
    }

    testWidgets('framed controls outer surface1 DecoratedBox', (tester) async {
      final controller = HiveTranscriptController(
        initialBlocks: const <HiveTranscriptBlock>[
          HiveTranscriptMessage(id: 'm1', markdown: 'Hello'),
        ],
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(_view(controller));
      final framedSurface = HiveColors.dark.surface1;
      bool isSurface1Box(Widget w) {
        if (w is! DecoratedBox) return false;
        final dec = w.decoration;
        return dec is BoxDecoration && dec.color == framedSurface;
      }

      expect(
        find.descendant(
          of: find.byType(HiveTranscriptView),
          matching: find.byWidgetPredicate(isSurface1Box),
        ),
        findsOneWidget,
      );

      await tester.pumpWidget(_view(controller, framed: false));
      expect(
        find.descendant(
          of: find.byType(HiveTranscriptView),
          matching: find.byWidgetPredicate(isSurface1Box),
        ),
        findsNothing,
      );
    });

    for (final entry in <String, ThemeData>{
      'dark': HiveTheme.dark(),
      'light': HiveTheme.light(),
    }.entries) {
      testWidgets('chat mode meets accessibility guidelines (${entry.key})', (
        tester,
      ) async {
        final colors = entry.value.extension<HiveColors>()!;
        final controller = HiveTranscriptController(
          initialBlocks: <HiveTranscriptBlock>[
            HiveTranscriptUserMessage(
              id: 'u1',
              text: 'Check status',
              meta: HiveTranscriptMessageMeta(
                time: '2:34 PM',
                fullDateTime: 'Tuesday, December 8, 2026 at 2:34 PM',
                copyLabel: 'Copy message',
                onCopy: () {},
              ),
            ),
            const HiveTranscriptTurnAuthor(
              id: 'a1',
              visual: claudeVisual,
              harnessName: 'Claude Code',
              settingsLabel: 'Claude Code · claude-opus-5-5 · High',
            ),
            const HiveTranscriptMessage(
              id: 'm1',
              markdown: 'Running `flutter test` now.',
            ),
            HiveTranscriptTurnMeta(
              id: 'tm1',
              meta: HiveTranscriptMessageMeta(
                time: '2:35 PM',
                fullDateTime: 'Tuesday, December 8, 2026 at 2:35 PM',
                copyLabel: 'Copy reply',
                onCopy: () {},
              ),
            ),
            HiveTranscriptPermissionRequest(
              id: 'perm-1',
              title: 'Claude Code wants to run a command',
              command: 'flutter test',
              statusLabel: 'Waiting for your approval',
              actions: <Widget>[
                HiveButton(
                  label: 'Allow once',
                  size: HiveButtonSize.small,
                  variant: HiveButtonVariant.secondary,
                  onPressed: () {},
                ),
              ],
            ),
          ],
        );
        addTearDown(controller.dispose);
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            hiveTestApp(
              theme: entry.value,
              child: ColoredBox(
                color: colors.background,
                child: SizedBox(
                  width: 800,
                  height: 800,
                  child: HiveTranscriptView(
                    controller: controller,
                    labels: _labels,
                    framed: false,
                  ),
                ),
              ),
            ),
          );
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
        } finally {
          handle.dispose();
        }
      });
    }

    testWidgets(
      'unframed transcript aligns start to bounds and reserves end scrollbar '
      'gutter',
      (tester) async {
        const spacing = HiveSpacing.standard;
        final controller = HiveTranscriptController(
          initialBlocks: <HiveTranscriptBlock>[
            for (var i = 0; i < 20; i++)
              HiveTranscriptPlainText(id: 'pad-$i', text: 'Filler line $i'),
            HiveTranscriptUserMessage(
              id: 'u1',
              text: 'Hello',
              meta: HiveTranscriptMessageMeta(
                time: '7:16 AM',
                fullDateTime: 'Monday, 7:16 AM',
                copyLabel: 'Copy',
                onCopy: () {},
              ),
            ),
            const HiveTranscriptMessage(id: 'm1', markdown: 'World'),
          ],
        );
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          _view(controller, width: 800, height: 240, framed: false),
        );
        await tester.pumpAndSettle();

        final viewRect = tester.getRect(find.byType(HiveTranscriptView));
        final bubbleFinder = find.ancestor(
          of: find.text('Hello'),
          matching: find.byType(Container),
        );
        final bubbleRect = tester.getRect(bubbleFinder.first);
        final metaRect = tester.getRect(find.text('7:16 AM'));
        final msgRect = tester.getRect(find.byType(HiveMarkdownView).first);

        expect(msgRect.left, closeTo(viewRect.left, 0.5));
        expect(bubbleRect.right, closeTo(viewRect.right - spacing.space2, 0.5));
        expect(metaRect.right, closeTo(viewRect.right - spacing.space2, 0.5));

        final scrollbarPaint = tester
            .widgetList<CustomPaint>(
              find.descendant(
                of: find.byType(Scrollbar),
                matching: find.byType(CustomPaint),
              ),
            )
            .firstWhere((cp) => cp.foregroundPainter is ScrollbarPainter);
        final painter = scrollbarPaint.foregroundPainter! as ScrollbarPainter;
        final thumbLeft =
            viewRect.right - (painter.thickness + painter.crossAxisMargin);

        expect(bubbleRect.right, lessThan(thumbLeft));
        expect(metaRect.right, lessThan(thumbLeft));
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );

    testWidgets(
      'turn spacing uses space3 before user/author and space2 after author',
      (tester) async {
        const spacing = HiveSpacing.standard;
        final controller = HiveTranscriptController(
          initialBlocks: <HiveTranscriptBlock>[
            HiveTranscriptUserMessage(id: 'u1', text: 'Question'),
            const HiveTranscriptTurnAuthor(
              id: 'a1',
              visual: claudeVisual,
              harnessName: 'Claude Code',
              settingsLabel: 'Claude Code',
            ),
            const HiveTranscriptMessage(id: 'm1', markdown: 'Answer'),
          ],
        );
        addTearDown(controller.dispose);

        await tester.pumpWidget(_view(controller, width: 800, framed: false));

        final userRect = tester.getRect(
          find.byKey(const ValueKey<String>('u1')),
        );
        final authorRowRect = tester.getRect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('a1')),
            matching: find.byType(Row),
          ),
        );
        final msgRect = tester.getRect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('m1')),
            matching: find.byType(HiveMarkdownView),
          ),
        );

        expect(
          authorRowRect.top - userRect.bottom,
          closeTo(spacing.space3, 0.5),
        );
        expect(
          msgRect.top - authorRowRect.bottom,
          closeTo(spacing.space2, 0.5),
        );
      },
    );

    testWidgets('framed transcript keeps space2 padding', (tester) async {
      const spacing = HiveSpacing.standard;
      final controller = HiveTranscriptController(
        initialBlocks: const <HiveTranscriptBlock>[
          HiveTranscriptMessage(id: 'm1', markdown: 'Hello'),
        ],
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(_view(controller, width: 800));

      final listView = tester.widget<ListView>(find.byType(ListView));
      expect(listView.padding, EdgeInsets.all(spacing.space2));
    });
  });

  group('HiveTranscriptToolGroup', () {
    const group = HiveTranscriptToolGroup(
      id: 'group',
      title: 'Ran 2 commands',
      statusLabel: '1 failed',
      calls: <HiveTranscriptToolCall>[
        HiveTranscriptToolCall(
          id: 'ok',
          name: 'Run',
          target: 'dart pub get --offline --no-example --directory backend',
          input: 'dart pub get',
          resultNote: 'No output',
        ),
        HiveTranscriptToolCall(
          id: 'bad',
          name: 'Run',
          target: 'dart test',
          input: 'dart test',
          status: HiveTranscriptToolStatus.failed,
          statusLabel: 'Failed',
          result: '1 failing',
          depth: 1,
          nestedLabel: 'Called by a subagent',
        ),
      ],
    );

    testWidgets('keeps rows open across updates of the group', (tester) async {
      final controller = HiveTranscriptController(
        initialBlocks: const <HiveTranscriptBlock>[group],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller));
      expect(find.text('dart test'), findsNothing);

      await tester.tap(find.text('Ran 2 commands'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('dart test'));
      await tester.pumpAndSettle();
      expect(find.text('1 failing'), findsOneWidget);

      controller.upsert(
        HiveTranscriptToolGroup(
          id: 'group',
          title: 'Ran 3 commands',
          calls: <HiveTranscriptToolCall>[
            ...group.calls,
            const HiveTranscriptToolCall(id: 'new', name: 'Run', input: 'ls'),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ran 3 commands'), findsOneWidget);
      expect(find.text('1 failing'), findsOneWidget);
    });

    testWidgets('fits a narrow pane at large text and never animates when '
        'motion is reduced', (tester) async {
      final controller = HiveTranscriptController(
        initialBlocks: const <HiveTranscriptBlock>[
          group,
          HiveTranscriptToolGroup(
            id: 'live',
            title: 'Ran 1 command',
            running: true,
            statusLabel: 'Running',
            calls: <HiveTranscriptToolCall>[],
          ),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            textScaler: TextScaler.linear(1.5),
            disableAnimations: true,
          ),
          child: _view(controller, width: 360),
        ),
      );
      await tester.tap(find.text('Ran 2 commands'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Failed'), findsOneWidget);
    });
  });

  group('HiveTranscriptToolCall command output (#601)', () {
    test('asserts when statusBadge is set without failed status', () {
      expect(
        () => HiveTranscriptToolCall(
          id: 'ok',
          name: 'Run',
          input: 'git status',
          statusBadge: 'Exit 0',
        ),
        throwsAssertionError,
      );
      expect(
        () => HiveTranscriptToolCall(
          id: 'run',
          name: 'Run',
          input: 'dart test',
          status: HiveTranscriptToolStatus.running,
          statusLabel: 'Running',
          statusBadge: 'Exit 1',
        ),
        throwsAssertionError,
      );
    });

    testWidgets(
      'renders danger statusBadge beside red icon and preserves statusLabel '
      'semantics',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          final controller = HiveTranscriptController(
            initialBlocks: const <HiveTranscriptBlock>[
              HiveTranscriptToolCall(
                id: 'cmd-fail',
                icon: HiveIcons.terminal,
                name: 'Run',
                target: 'dart test',
                input: 'dart test',
                status: HiveTranscriptToolStatus.failed,
                statusLabel: 'Failed · exit code 2',
                statusBadge: 'Exit 2',
                result: '1 failing',
              ),
            ],
          );
          addTearDown(controller.dispose);
          await tester.pumpWidget(_view(controller));

          final badge = tester.widget<HiveBadge>(find.byType(HiveBadge));
          expect(badge.label, 'Exit 2');
          expect(badge.tone, HiveBadgeTone.danger);
          expect(find.text('Failed · exit code 2'), findsNothing);
          expect(
            find.byWidgetPredicate(
              (w) => w is HiveIcon && w.color == HiveColors.dark.danger,
            ),
            findsOneWidget,
          );
          final row = find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.label == 'Run',
          );
          expect(
            tester.getSemantics(row).value,
            'dart test, Failed · exit code 2',
          );
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'long result scrolls inside a capped card with keyboard focus and keeps '
      'Show all outside the scroll well',
      (tester) async {
        final longLines = <String>[
          for (var i = 1; i <= 250; i++) 'output line $i',
        ].join('\n');
        final controller = HiveTranscriptController(
          initialBlocks: <HiveTranscriptBlock>[
            HiveTranscriptToolCall(
              id: 'cmd-long',
              icon: HiveIcons.terminal,
              name: 'Run',
              target: 'dart test --reporter expanded',
              input: 'dart test --reporter expanded',
              result: longLines,
            ),
          ],
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(_view(controller, height: 600));

        expect(find.textContaining('output line 1'), findsNothing);
        await tester.tap(find.text('dart test --reporter expanded'));
        await tester.pumpAndSettle();

        final innerScroll = find.descendant(
          of: find.byKey(const ValueKey<String>('cmd-long')),
          matching: find.byType(SingleChildScrollView),
        );
        final innerRect = tester.getRect(innerScroll);
        expect(
          innerRect.height,
          lessThanOrEqualTo(HiveSpacing.standard.space8 * 4),
        );
        expect(find.text('Show all (250 lines)'), findsOneWidget);

        final innerState = tester.state<ScrollableState>(
          find.descendant(of: innerScroll, matching: find.byType(Scrollable)),
        );
        expect(innerState.position.maxScrollExtent, greaterThan(0));
        expect(innerState.position.pixels, 0);

        final outerPosition = tester
            .state<ScrollableState>(
              find
                  .descendant(
                    of: find.byType(HiveTranscriptView),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            )
            .position;
        final outerBefore = outerPosition.pixels;
        // Focus the overflowing output well and scroll with PageDown.
        Focus.of(tester.element(find.textContaining('output line 1')))
            .requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
        await tester.pumpAndSettle();

        expect(innerState.position.pixels, greaterThan(0));
        expect(outerPosition.pixels, outerBefore);

        // Expanding Show all keeps the well height capped.
        await tester.ensureVisible(find.text('Show all (250 lines)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Show all (250 lines)'));
        await tester.pumpAndSettle();
        expect(
          tester.getRect(innerScroll).height,
          lessThanOrEqualTo(HiveSpacing.standard.space8 * 4),
        );
        expect(find.text('Show less'), findsOneWidget);
      },
    );

    testWidgets('short result shrinks to content without a scrollbar thumb', (
      tester,
    ) async {
      final controller = HiveTranscriptController(
        initialBlocks: const <HiveTranscriptBlock>[
          HiveTranscriptToolCall(
            id: 'cmd-short',
            icon: HiveIcons.terminal,
            name: 'Run',
            target: 'git status',
            input: 'git status',
            result: 'clean',
          ),
        ],
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_view(controller, height: 400));

      await tester.tap(find.text('git status'));
      await tester.pumpAndSettle();

      final innerScroll = find.descendant(
        of: find.byKey(const ValueKey<String>('cmd-short')),
        matching: find.byType(SingleChildScrollView),
      );
      expect(
        tester.getRect(innerScroll).height,
        lessThan(HiveSpacing.standard.space8 * 4),
      );
      final innerState = tester.state<ScrollableState>(
        find.descendant(of: innerScroll, matching: find.byType(Scrollable)),
      );
      expect(innerState.position.maxScrollExtent, 0);
      final scrollbar = tester.widget<Scrollbar>(
        find.descendant(
          of: find.byKey(const ValueKey<String>('cmd-short')),
          matching: find.byType(Scrollbar),
        ),
      );
      expect(scrollbar.thumbVisibility, isFalse);
    });

    for (final entry in <String, ThemeData>{
      'dark': HiveTheme.dark(),
      'light': HiveTheme.light(),
    }.entries) {
      testWidgets(
        'command badge and result meet accessibility (${entry.key})',
        (tester) async {
          final handle = tester.ensureSemantics();
          try {
            final controller = HiveTranscriptController(
              initialBlocks: const <HiveTranscriptBlock>[
                HiveTranscriptToolCall(
                  id: 'cmd-ok',
                  icon: HiveIcons.terminal,
                  name: 'Run',
                  target: 'git status',
                  input: 'git status',
                  result: 'On branch main',
                ),
                HiveTranscriptToolCall(
                  id: 'cmd-err',
                  icon: HiveIcons.terminal,
                  name: 'Run',
                  target: 'dart test',
                  input: 'dart test',
                  status: HiveTranscriptToolStatus.failed,
                  statusLabel: 'Failed · exit code 1',
                  statusBadge: 'Exit 1',
                  result: '1 failing',
                ),
              ],
            );
            addTearDown(controller.dispose);
            await tester.pumpWidget(_view(controller, theme: entry.value));
            await tester.tap(find.text('dart test'));
            await tester.pumpAndSettle();

            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
            );
            await expectLater(tester, meetsGuideline(textContrastGuideline));
          } finally {
            handle.dispose();
          }
        },
      );
    }
  });

  group('HiveTranscriptToolCall result colour (#622)', () {
    testWidgets('a failed call shows its output in danger, a passed one in '
        'onSurface', (tester) async {
      final controller = HiveTranscriptController(
        initialBlocks: const <HiveTranscriptBlock>[
          HiveTranscriptToolCall(
            id: 'cmd-ok',
            name: 'Run',
            target: 'git status',
            input: 'git status',
            result: 'On branch main',
          ),
          HiveTranscriptToolCall(
            id: 'cmd-err',
            name: 'Run',
            target: 'dart test',
            input: 'dart test',
            status: HiveTranscriptToolStatus.failed,
            statusLabel: 'Failed · exit code 1',
            statusBadge: 'Exit 1',
            result: '1 failing',
          ),
        ],
      );
      addTearDown(controller.dispose);
      final colors = HiveTheme.dark().extension<HiveColors>()!;
      await tester.pumpWidget(_view(controller));

      await tester.tap(find.text('dart test'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.text('1 failing')).style?.color,
        colors.danger,
      );

      await tester.tap(find.text('git status'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.text('On branch main')).style?.color,
        colors.onSurface,
      );
    });
  });

  group('HiveTranscriptToolCall images (#600)', () {
    bool showsIcon(HiveIconData icon) => find
        .byWidgetPredicate((w) => w is HiveIcon && w.icon == icon)
        .evaluate()
        .isNotEmpty;

    testWidgets(
      'shows thumbnails under the tool line while collapsed and opens on tap '
      'and keyboard',
      (tester) async {
        var opened = 0;
        final controller = HiveTranscriptController(
          initialBlocks: <HiveTranscriptBlock>[
            HiveTranscriptToolCall(
              id: 'tc-img',
              icon: HiveIcons.watch,
              name: 'Read',
              target: 'shot.png',
              input: '',
              images: <HiveTranscriptToolImage>[
                HiveTranscriptToolImage(
                  fileName: 'shot.png',
                  image: sampleImage,
                  semanticLabel: 'Open shot.png',
                  onOpen: () => opened++,
                ),
              ],
            ),
          ],
        );
        addTearDown(controller.dispose);
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(_view(controller));
          final image = find.byType(Image);
          await tester.runAsync(
            () => precacheImage(
              tester.widget<Image>(image).image,
              tester.element(image),
            ),
          );
          await tester.pump();

          expect(find.bySemanticsLabel('Open shot.png'), findsOneWidget);
          expect(find.text('shot.png'), findsOneWidget); // header target only

          await tester.tap(find.bySemanticsLabel('Open shot.png'));
          expect(opened, 1);

          final ringFinder = find.ancestor(
            of: find.byType(Image),
            matching: find.byType(HiveFocusRing),
          );
          for (var i = 0; i < 6; i++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pump();
            if (tester.widget<HiveFocusRing>(ringFinder.first).focused) break;
          }
          expect(
            tester.widget<HiveFocusRing>(ringFinder.first).focused,
            isTrue,
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          expect(opened, 2);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'falls back to a non-interactive file-name card when unreadable',
      (tester) async {
        var opened = 0;
        final controller = HiveTranscriptController(
          initialBlocks: <HiveTranscriptBlock>[
            HiveTranscriptToolCall(
              id: 'tc-bad',
              icon: HiveIcons.watch,
              name: 'Read',
              target: 'broken.png',
              input: '',
              images: <HiveTranscriptToolImage>[
                HiveTranscriptToolImage(
                  fileName: 'broken.png',
                  image: MemoryImage(Uint8List.fromList(<int>[0])),
                  semanticLabel: 'Open broken.png',
                  errorSemanticLabel: 'Image unavailable: broken.png',
                  onOpen: () => opened++,
                ),
              ],
            ),
          ],
        );
        addTearDown(controller.dispose);
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(_view(controller));
          await tester.runAsync(() => Future<void>.delayed(Durations.short4));
          await tester.pump();
          await tester.pump();

          expect(showsIcon(HiveIcons.imageBroken), isTrue);
          expect(find.text('broken.png'), findsNWidgets(2));
          expect(
            find.bySemanticsLabel('Image unavailable: broken.png'),
            findsOneWidget,
          );
          await tester.tap(find.text('broken.png').last);
          expect(opened, 0);
        } finally {
          handle.dispose();
        }
      },
    );

    for (final entry in <String, ThemeData>{
      'dark': HiveTheme.dark(),
      'light': HiveTheme.light(),
    }.entries) {
      testWidgets('image states meet accessibility (${entry.key})', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        try {
          final controller = HiveTranscriptController(
            initialBlocks: <HiveTranscriptBlock>[
              HiveTranscriptToolCall(
                id: 'tc-a11y',
                icon: HiveIcons.watch,
                name: 'Read',
                target: 'shots',
                input: '',
                images: <HiveTranscriptToolImage>[
                  HiveTranscriptToolImage(
                    fileName: 'ok.png',
                    image: sampleImage,
                    semanticLabel: 'Open ok.png',
                    onOpen: () {},
                  ),
                  HiveTranscriptToolImage(
                    fileName: 'bad.png',
                    image: MemoryImage(Uint8List.fromList(<int>[0])),
                    semanticLabel: 'Open bad.png',
                    errorSemanticLabel: 'Image unavailable: bad.png',
                    onOpen: () {},
                  ),
                ],
              ),
            ],
          );
          addTearDown(controller.dispose);
          await tester.pumpWidget(_view(controller, theme: entry.value));
          await tester.runAsync(() async {
            for (final element in find.byType(Image).evaluate()) {
              await precacheImage(
                (element.widget as Image).image,
                element,
                onError: (_, _) {},
              );
            }
            await Future<void>.delayed(Durations.short4);
          });
          await tester.pump();

          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
        } finally {
          handle.dispose();
        }
      });
    }
  });
}

class _CounterSlot extends StatefulWidget {
  const new({required this.onPressed});

  final VoidCallback onPressed;

  @override
  State<_CounterSlot> createState() => _CounterSlotState();
}

class _CounterSlotState extends State<_CounterSlot> {
  int _count = 0;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Text('Count: $_count'),
        HiveButton(
          label: 'Increment',
          onPressed: () {
            setState(() => _count++);
            widget.onPressed();
          },
        ),
      ],
    );
  }
}
