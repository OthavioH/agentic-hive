// Not bundled by very_good test: the real GeistMono loaded here would leak
// into other tests' text metrics and contrast checks.
@Tags(<String>['skip_very_good_optimization'])
library;

import 'package:design_system/design_system.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';

const HiveDiffLabels _labels = HiveDiffLabels(
  semanticLabel: 'Diff',
  addedLine: 'Added',
  removedLine: 'Removed',
  empty: 'No changes',
  truncated: _truncated,
);

String _truncated(int shown, int total) =>
    'Showing first $shown of $total lines';

void main() {
  setUpAll(loadPackageGeistMono);
  testWidgets(
    'renders line numbers, syntax colors, context, and word highlights',
    (tester) async {
      final doc = HiveDiffDocument.fromTexts(
        oldText: "import 'dart:core';\n\nfinal label = 'old';\nreturn;\n",
        newText: "import 'dart:core';\n\nfinal label = 'new';\nreturn;\n",
      );

      await tester.pumpWidget(
        hiveTestApp(
          child: SizedBox(
            width: 640,
            child: HiveDiffView(
              document: doc,
              path: 'lib/example.dart',
              labels: _labels,
              maxHeight: 320,
              framed: true,
            ),
          ),
        ),
      );

      expect(find.text('@@ -1,4 +1,4 @@'), findsOneWidget);
      expect(find.text('1'), findsNWidgets(2));
      expect(find.text('3'), findsNWidgets(2));
      expect(find.text('+'), findsOneWidget);
      expect(find.text('-'), findsOneWidget);

      final syntax = HiveSyntaxColors.from(HiveColors.dark);
      final diffColors = HiveDiffColors.from(HiveColors.dark);
      final richTexts = tester.widgetList<Text>(
        find.byWidgetPredicate((w) => w is Text && w.textSpan != null),
      );
      final spans = <TextSpan>[];
      void collect(InlineSpan span) {
        if (span is TextSpan) {
          if (span.text != null) spans.add(span);
          span.children?.forEach(collect);
        }
      }

      for (final widget in richTexts) {
        collect(widget.textSpan!);
      }

      expect(
        spans.any(
          (s) =>
              s.text?.contains('final') == true &&
              s.style?.color == syntax.keyword,
        ),
        isTrue,
      );
      expect(
        spans.any(
          (s) =>
              s.text == 'old' &&
              s.style?.backgroundColor == diffColors.removedWordBackground,
        ),
        isTrue,
      );
      expect(
        spans.any(
          (s) =>
              s.text == 'new' &&
              s.style?.backgroundColor == diffColors.addedWordBackground,
        ),
        isTrue,
      );
    },
  );

  testWidgets('renders plain text for unknown file types and empty state', (
    tester,
  ) async {
    await tester.pumpWidget(
      hiveTestApp(
        child: Column(
          children: <Widget>[
            HiveDiffView(
              document: HiveDiffDocument.fromTexts(
                oldText: 'a\n',
                newText: 'b\n',
              ),
              path: 'notes.unknownext',
              labels: _labels,
              maxHeight: 200,
            ),
            const HiveDiffView(
              document: HiveDiffDocument(
                hunks: <HiveDiffHunk>[],
                addedCount: 0,
                removedCount: 0,
              ),
              labels: _labels,
            ),
          ],
        ),
      ),
    );

    expect(find.text('No changes'), findsOneWidget);
    expect(find.text('a'), findsOneWidget);
    expect(find.text('b'), findsOneWidget);
  });

  testWidgets(
    'builds very large diffs lazily and handles unbounded parent fill',
    (tester) async {
      final huge = HiveDiffDocument.fromTexts(
        oldText: null,
        newText: <String>[for (var i = 1; i <= 10000; i++) 'final v$i = $i;']
            .join('\n'),
      );

      await tester.pumpWidget(
        hiveTestApp(
          child: SizedBox(
            width: 640,
            height: 300,
            child: HiveDiffView(
              document: huge,
              path: 'lib/generated.dart',
              labels: _labels,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(huge.truncated, isTrue);
      expect(find.text('final v1 = 1;', findRichText: true), findsOneWidget);
      expect(find.text('final v500 = 500;', findRichText: true), findsNothing);
      expect(
        find
            .descendant(
              of: find.byType(HiveDiffView),
              matching: find.byType(Row),
            )
            .evaluate()
            .length,
        lessThan(40),
      );

      final scrollable = find.descendant(
        of: find.byType(HiveDiffView),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text('Showing first 5000 of 10000 lines'),
        1200,
        scrollable: scrollable,
        maxScrolls: 200,
      );
      expect(find.text('Showing first 5000 of 10000 lines'), findsOneWidget);
    },
  );

  testWidgets('exposes added and removed line semantics', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        hiveTestApp(
          child: SizedBox(
            width: 640,
            child: HiveDiffView(
              document: HiveDiffDocument.fromTexts(
                oldText: 'old line\n',
                newText: 'new line\n',
              ),
              labels: _labels,
              maxHeight: 200,
            ),
          ),
        ),
      );
      expect(find.bySemanticsLabel('Diff'), findsOneWidget);
      expect(find.bySemanticsLabel('Removed 1: old line'), findsOneWidget);
      expect(find.bySemanticsLabel('Added 1: new line'), findsOneWidget);
    } finally {
      handle.dispose();
    }
  });

  testWidgets(
    'renders side-by-side layout with paired lines, word highlights, and '
    'semantics',
    (tester) async {
      final handle = tester.ensureSemantics();
      try {
        final doc = HiveDiffDocument.fromTexts(
          oldText: "import 'dart:core';\nfinal label = 'old';\n",
          newText:
              "import 'dart:core';\nfinal label = 'new';\nfinal extra = 1;\n",
        );

        await tester.pumpWidget(
          hiveTestApp(
            child: SizedBox(
              width: 800,
              height: 300,
              child: HiveDiffView(
                document: doc,
                layout: HiveDiffLayout.sideBySide,
                path: 'lib/example.dart',
                labels: _labels,
              ),
            ),
          ),
        );

        expect(find.text('@@ -1,2 +1,3 @@'), findsOneWidget);
        expect(
          find.bySemanticsLabel("Removed 2: final label = 'old';"),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel("Added 2: final label = 'new';"),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('Added 3: final extra = 1;'),
          findsOneWidget,
        );

        // Old and new paired lines sit on the same row (same Y coordinate).
        final oldRect = tester.getRect(
          find.bySemanticsLabel("Removed 2: final label = 'old';"),
        );
        final newRect = tester.getRect(
          find.bySemanticsLabel("Added 2: final label = 'new';"),
        );
        expect(oldRect.top, closeTo(newRect.top, 1.0));
        expect(newRect.left, greaterThan(oldRect.left));
      } finally {
        handle.dispose();
      }
    },
  );

  for (final layout in HiveDiffLayout.values) {
    testWidgets('line numbers do not wrap at 1.6x text scale ($layout)', (
      tester,
    ) async {
      final lines = List<String>.generate(12, (i) => 'line ${i + 1}');
      final doc = HiveDiffDocument.fromTexts(
        oldText: '${lines.join('\n')}\n',
        newText:
            '${lines.map((l) => l == 'line 11' ? 'changed' : l).join('\n')}\n',
      );

      await tester.pumpWidget(
        hiveTestApp(
          child: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
            child: SizedBox(
              width: 800,
              height: 400,
              child: HiveDiffView(
                document: doc,
                layout: layout,
                path: 'lib/example.dart',
                labels: _labels,
              ),
            ),
          ),
        ),
      );

      for (final number in ['10', '11', '12']) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find
              .descendant(
                of: find.text(number),
                matching: find.byType(RichText),
              )
              .first,
        );
        expect(paragraph.didExceedMaxLines, isFalse, reason: number);
      }
    });
  }
}
