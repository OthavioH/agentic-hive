import 'dart:io';

import 'package:design_system/design_system.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mermaid_flutter/mermaid_flutter.dart';

import '../helpers/hive_test_harness.dart';

class _RecordingHttpClient implements HttpClient {
  bool requested = false;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    requested = true;
    throw StateError('Unexpected HTTP call: ${invocation.memberName}');
  }
}

void main() {
  group('HiveMarkdownView', () {
    testWidgets('renders images as muted alt or src text without fetching', (
      tester,
    ) async {
      final client = _RecordingHttpClient();
      await HttpOverrides.runZoned(() async {
        await tester.pumpWidget(
          hiveTestApp(
            child: const HiveMarkdownView(
              data:
                  '![diagram](https://example.com/a.png)\n\n'
                  '![](https://example.com/b.png)\n\n'
                  '<img src="https://example.com/c.png">',
            ),
          ),
        );
      }, createHttpClient: (_) => client);

      expect(find.byType(Image), findsNothing);
      expect(find.text('diagram', findRichText: true), findsOneWidget);
      expect(
        find.text('https://example.com/b.png', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          '<img src="https://example.com/c.png">',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(client.requested, isFalse);
    });

    for (final entry in <String, ThemeData>{
      'dark': HiveTheme.dark(),
      'light': HiveTheme.light(),
    }.entries) {
      testWidgets('renders inline code as a chip (${entry.key})', (
        tester,
      ) async {
        final colors = entry.value.extension<HiveColors>()!;
        final radii = entry.value.extension<HiveRadii>()!;
        final typography = entry.value.extension<HiveTypography>()!;

        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            hiveTestApp(
              theme: entry.value,
              child: const HiveMarkdownView(data: 'Run `flutter test` now.'),
            ),
          );

          final codeTextFinder = find.text('flutter test');
          expect(codeTextFinder, findsOneWidget);
          final codeText = tester.widget<Text>(codeTextFinder);
          expect(codeText.style?.fontFamily, typography.mono.fontFamily);

          final containerFinder = find.ancestor(
            of: codeTextFinder,
            matching: find.byType(Container),
          );
          expect(containerFinder, findsOneWidget);
          final container = tester.widget<Container>(containerFinder);
          final decoration = container.decoration! as BoxDecoration;
          expect(decoration.color, colors.surface3);
          expect(decoration.borderRadius, radii.control);
          expect(decoration.border?.top.color, colors.borderSubtle);

          await expectLater(tester, meetsGuideline(textContrastGuideline));
        } finally {
          handle.dispose();
        }
      });
    }

    testWidgets('inline code is scaled once at 1.6x text scale', (
      tester,
    ) async {
      final theme = HiveTheme.dark();
      final typography = theme.extension<HiveTypography>()!;
      await tester.pumpWidget(
        hiveTestApp(
          theme: theme,
          child: const MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(1.6)),
            child: HiveMarkdownView(data: 'a `code` b'),
          ),
        ),
      );

      // The paragraph holding the chip: its line box must stay one body line.
      final paragraph = tester.renderObject<RenderParagraph>(
        find.byWidgetPredicate(
          (w) => w is RichText && w.text.toPlainText().startsWith('a'),
        ),
      );
      final bodyHeight =
          (typography.body.height ?? 1.5) *
          (typography.body.fontSize ?? 16) *
          1.6;
      final hairline = theme.extension<HiveElevation>()!.hairline;
      // The chip's border is scaled with it, so allow for it at 1.6x.
      expect(paragraph.size.height, greaterThanOrEqualTo(bodyHeight - 0.5));
      expect(
        paragraph.size.height,
        lessThanOrEqualTo(bodyHeight + 2 * hairline * 1.6 + 0.5),
      );
    });

    group('fenced code', () {
      const fence = '```dart\nclass A {}\n```';

      Color? colorOf(WidgetTester tester, String word) {
        final paragraph = tester.widget<RichText>(
          find.byWidgetPredicate(
            (w) => w is RichText && w.text.toPlainText().contains(word),
          ),
        );
        Color? found;
        void visit(InlineSpan span, Color? inherited) {
          if (span is! TextSpan) return;
          final color = span.style?.color ?? inherited;
          if (span.text == word) found = color;
          for (final child in span.children ?? const <InlineSpan>[]) {
            visit(child, color);
          }
        }

        visit(paragraph.text, null);
        return found;
      }

      for (final entry in <String, ThemeData>{
        'dark': HiveTheme.dark(),
        'light': HiveTheme.light(),
      }.entries) {
        testWidgets('shows language and syntax colors (${entry.key})', (
          tester,
        ) async {
          await tester.pumpWidget(
            hiveTestApp(
              theme: entry.value,
              child: const HiveMarkdownView(data: fence, copyCodeLabel: 'Copy'),
            ),
          );
          final syntax = HiveSyntaxColors.from(
            entry.value.extension<HiveColors>()!,
          );

          expect(find.text('dart'), findsOneWidget);
          expect(colorOf(tester, 'class'), syntax.keyword);
        });
      }

      testWidgets('unknown or missing language shows plain code', (
        tester,
      ) async {
        await tester.pumpWidget(
          hiveTestApp(
            child: const HiveMarkdownView(
              data: '```nope\nclass A {}\n```\n\n```\nclass B {}\n```',
              copyCodeLabel: 'Copy',
            ),
          ),
        );
        final plain = HiveSyntaxColors.from(HiveColors.dark).plain;

        expect(find.text('nope'), findsOneWidget);
        expect(find.text('class A {}', findRichText: true), findsOneWidget);
        expect(find.text('class B {}', findRichText: true), findsOneWidget);
        expect(colorOf(tester, 'class A {}'), plain);
      });

      testWidgets('copy button copies the code and confirms', (tester) async {
        String? copied;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copied = (call.arguments as Map)['text'] as String;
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
        await tester.pumpWidget(
          hiveTestApp(
            child: const HiveMarkdownView(data: fence, copyCodeLabel: 'Copy'),
          ),
        );

        await tester.tap(find.bySemanticsLabel('Copy'));
        await tester.pump();

        expect(copied, 'class A {}');
        expect(
          tester
              .widgetList<HiveIconButton>(find.byType(HiveIconButton))
              .single
              .icon,
          HiveIcons.check,
        );
        await tester.pump(const Duration(seconds: 3));
        expect(
          tester
              .widgetList<HiveIconButton>(find.byType(HiveIconButton))
              .single
              .icon,
          HiveIcons.copy,
        );
      });

      testWidgets('an incomplete fence streams as a code block', (
        tester,
      ) async {
        Future<void> show(String data) => tester.pumpWidget(
          hiveTestApp(
            child: HiveMarkdownView(data: data, copyCodeLabel: 'Copy'),
          ),
        );

        await show('Text\n\n```dart\nclass A {');
        expect(find.text('dart'), findsOneWidget);
        expect(colorOf(tester, 'class'), isNotNull);

        await show('Text\n\n```dart\nclass A {\n  int x = 1;');
        expect(tester.takeException(), isNull);
        expect(find.text('dart'), findsOneWidget);
        expect(find.byType(SelectionArea), findsOneWidget);
      });
    });

    group('mermaid', () {
      const source = 'flowchart TD\n  A[Start] --> B[Done]';
      const closed = '```mermaid\n$source\n```';
      const labels = HiveMermaidLabels(
        diagram: 'Diagram',
        showSource: 'Show source',
        showDiagram: 'Show diagram',
      );

      Future<void> show(
        WidgetTester tester,
        String data, {
        HiveMermaidLabels? mermaidLabels = labels,
        ThemeData? theme,
      }) => tester.pumpWidget(
        hiveTestApp(
          theme: theme,
          child: HiveMarkdownView(
            data: data,
            copyCodeLabel: 'Copy',
            mermaidLabels: mermaidLabels,
          ),
        ),
      );

      Finder sourceText() =>
          find.textContaining('flowchart TD', findRichText: true);

      for (final entry in <String, ThemeData>{
        'dark': HiveTheme.dark(),
        'light': HiveTheme.light(),
      }.entries) {
        testWidgets('draws a closed fence as a diagram (${entry.key})', (
          tester,
        ) async {
          await show(tester, closed, theme: entry.value);

          expect(tester.takeException(), isNull);
          expect(find.byType(MermaidDiagram), findsOneWidget);
          expect(find.bySemanticsLabel('Diagram'), findsOneWidget);
          expect(find.text('mermaid'), findsOneWidget);
        });
      }

      testWidgets('the diagram keeps its source as the semantics value', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await show(tester, closed);

        expect(
          tester.getSemantics(find.bySemanticsLabel('Diagram')).value,
          source,
        );
        handle.dispose();
      });

      testWidgets('without labels a fence stays a code block', (tester) async {
        await show(tester, closed, mermaidLabels: null);

        expect(find.byType(MermaidDiagram), findsNothing);
        expect(sourceText(), findsOneWidget);
      });

      testWidgets('a streaming (unclosed) fence is a code block until closed', (
        tester,
      ) async {
        await show(tester, 'Text\n\n```mermaid\n$source');
        expect(find.byType(MermaidDiagram), findsNothing);
        expect(sourceText(), findsOneWidget);

        await show(tester, 'Text\n\n```mermaid\n$source\n```');
        expect(find.byType(MermaidDiagram), findsOneWidget);

        await show(tester, 'Text\n\n```mermaid\n$source\n```\n\nAfter');
        expect(find.byType(MermaidDiagram), findsOneWidget);
      });

      testWidgets('an invalid diagram shows its source without an error', (
        tester,
      ) async {
        await show(tester, '```mermaid\nflowchart TD\n  A --> \n```');
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.byType(MermaidDiagram), findsNothing);
        expect(sourceText(), findsOneWidget);
        expect(find.bySemanticsLabel('Show source'), findsNothing);
      });

      testWidgets('an unsupported diagram type shows its source', (
        tester,
      ) async {
        await show(tester, '```mermaid\nnotADiagram\n  x\n```');
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.byType(MermaidDiagram), findsNothing);
        expect(
          find.textContaining('notADiagram', findRichText: true),
          findsOneWidget,
        );
      });

      testWidgets('switches between diagram and source and copies it', (
        tester,
      ) async {
        String? copied;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copied = (call.arguments as Map)['text'] as String;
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
        await show(tester, closed);

        await tester.tap(find.bySemanticsLabel('Show source'));
        await tester.pump();
        expect(find.byType(MermaidDiagram), findsNothing);
        expect(sourceText(), findsOneWidget);

        await tester.tap(find.bySemanticsLabel('Copy'));
        await tester.pump();
        expect(copied, source);

        await tester.tap(find.bySemanticsLabel('Show diagram'));
        await tester.pump();
        expect(find.byType(MermaidDiagram), findsOneWidget);
      });

      testWidgets('streamed text elsewhere does not draw the diagram again', (
        tester,
      ) async {
        await show(tester, '$closed\n\nFirst');
        final before = tester.widget<MermaidDiagram>(
          find.byType(MermaidDiagram),
        );

        await show(tester, '$closed\n\nFirst chunk and more');

        expect(
          identical(
            tester.widget<MermaidDiagram>(find.byType(MermaidDiagram)),
            before,
          ),
          isTrue,
        );
      });

      testWidgets('a wide diagram scrolls horizontally at natural size', (
        tester,
      ) async {
        final wide = [
          'flowchart LR',
          for (var i = 0; i < 20; i++) '  N$i[Step number $i] --> N${i + 1}',
        ].join('\n');
        await show(tester, '```mermaid\n$wide\n```');

        expect(tester.takeException(), isNull);
        final diagram = tester.getSize(find.byType(MermaidDiagram));
        expect(diagram.width, greaterThan(tester.view.physicalSize.width));
        final scroll = find.descendant(
          of: find.byType(HiveMarkdownView),
          matching: find.byType(SingleChildScrollView),
        );
        expect(
          tester.widget<SingleChildScrollView>(scroll).scrollDirection,
          Axis.horizontal,
        );

        await tester.pumpAndSettle();
        // The scrollbar gets room under the diagram, like under a table.
        const space = HiveSpacing.standard;
        expect(
          tester.getSize(scroll).height,
          diagram.height + space.space2 * 2 + space.space1,
        );

        // The scroll area is a tab stop after the header buttons.
        var inScroll = false;
        for (var i = 0; i < 4 && !inScroll; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          inScroll =
              FocusManager.instance.primaryFocus!.context!
                  .findAncestorWidgetOfExactType<SingleChildScrollView>() !=
              null;
        }
        expect(inScroll, isTrue);
      });

      testWidgets('a tall diagram takes its height without scrolling inside', (
        tester,
      ) async {
        final tall = [
          'flowchart TD',
          for (var i = 0; i < 20; i++) '  N$i --> N${i + 1}',
        ].join('\n');
        await tester.binding.setSurfaceSize(const Size(800, 3000));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await show(tester, '```mermaid\n$tall\n```');

        expect(tester.takeException(), isNull);
        expect(
          tester.getSize(find.byType(MermaidDiagram)).height,
          greaterThan(HiveSpacing.standard.space8 * 8),
        );
        expect(
          find.descendant(
            of: find.byType(HiveMarkdownView),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is SingleChildScrollView &&
                  w.scrollDirection == Axis.vertical,
            ),
          ),
          findsNothing,
        );
      });

      testWidgets('a diagram that fits is centered', (tester) async {
        await show(tester, closed);

        final view = tester.getCenter(find.byType(HiveMarkdownView)).dx;
        expect(
          tester.getCenter(find.byType(MermaidDiagram)).dx,
          closeTo(view, 1),
        );
      });
    });

    group('tables', () {
      final wide = '| a | b |\n| - | - |\n| ${'x' * 120} | ${'y' * 120} |';

      testWidgets('a wide table scrolls with a visible scrollbar and keys', (
        tester,
      ) async {
        await tester.pumpWidget(
          hiveTestApp(child: HiveMarkdownView(data: wide)),
        );
        final scrollbar = tester.widget<Scrollbar>(find.byType(Scrollbar));
        expect(scrollbar.thumbVisibility, isTrue);
        final scrollable = tester.state<ScrollableState>(
          find.byType(Scrollable),
        );
        expect(scrollable.position.maxScrollExtent, greaterThan(0));

        // The first stop is the selection area, the second the table.
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(scrollable.position.pixels, greaterThan(0));
      }, variant: TargetPlatformVariant.desktop());

      testWidgets('focus shows the ring and the scrollbar gets room', (
        tester,
      ) async {
        Future<void> show(String data) =>
            tester.pumpWidget(hiveTestApp(child: HiveMarkdownView(data: data)));
        Finder ring() => find.byWidgetPredicate(
          (w) =>
              w is Container &&
              (w.foregroundDecoration as BoxDecoration?)?.border != null,
        );
        const narrow = '| a | b |\n| - | - |\n| 1 | 2 |';
        await show(narrow);
        await tester.pump();
        final narrowHeight = tester.getSize(find.byType(Table)).height;
        final narrowScroll = tester.getSize(find.byType(Scrollable)).height;
        expect(narrowScroll, narrowHeight);

        await show(wide);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(ring(), findsOneWidget);
        expect(
          tester.getSize(find.byType(Scrollable)).height,
          greaterThan(tester.getSize(find.byType(Table)).height),
        );
      }, variant: TargetPlatformVariant.desktop());

      testWidgets('content that fits is not a tab stop and reacts to width', (
        tester,
      ) async {
        Future<void> show(double width) => tester.pumpWidget(
          hiveTestApp(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: const HiveMarkdownView(
                  data: '```dart\nint a = 1234567890123456789;\n```',
                ),
              ),
            ),
          ),
        );
        bool focusable() => tester
            .widgetList<Focus>(
              find.descendant(
                of: find.byType(Scrollable),
                matching: find.byType(Focus),
              ),
            )
            .any((f) => f.canRequestFocus && f.onFocusChange != null);

        await show(600);
        await tester.pumpAndSettle();
        expect(focusable(), isFalse);
        await show(80);
        await tester.pumpAndSettle();
        expect(focusable(), isTrue);
        await show(600);
        await tester.pumpAndSettle();
        expect(focusable(), isFalse);
      });

      testWidgets('a narrow table does not scroll', (tester) async {
        await tester.pumpWidget(
          hiveTestApp(
            child: const HiveMarkdownView(
              data: '| a | b |\n| - | - |\n| 1 | 2 |',
            ),
          ),
        );
        final scrollable = tester.state<ScrollableState>(
          find.byType(Scrollable),
        );
        expect(scrollable.position.maxScrollExtent, 0);
      });
    });
  });
}
