import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';

void main() {
  testWidgets('renders line numbers, syntax colors, and highlighted line', (
    tester,
  ) async {
    await tester.pumpWidget(
      hiveTestApp(
        child: const SizedBox(
          width: 640,
          height: 300,
          child: HiveFileViewer(
            content:
                "import 'dart:core';\nfinal greeting = 'hello';\nreturn;\n",
            path: 'lib/sample.dart',
            semanticLabel: 'File content',
            highlightedLine: 2,
            framed: true,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.bySemanticsLabel('File content'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(
      find.text("final greeting = 'hello';", findRichText: true),
      findsOneWidget,
    );

    final syntax = HiveSyntaxColors.from(HiveColors.dark);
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
  });

  testWidgets('renders empty label when content is empty', (tester) async {
    await tester.pumpWidget(
      hiveTestApp(
        child: const SizedBox(
          width: 400,
          height: 200,
          child: HiveFileViewer(
            content: '',
            semanticLabel: 'File content',
            emptyLabel: 'File is empty.',
          ),
        ),
      ),
    );

    expect(find.text('File is empty.'), findsOneWidget);
  });

  testWidgets('builds large files lazily', (tester) async {
    final huge = <String>[for (var i = 1; i <= 3000; i++) 'final value$i = $i;']
        .join('\n');

    await tester.pumpWidget(
      hiveTestApp(
        child: SizedBox(
          width: 640,
          height: 300,
          child: HiveFileViewer(
            content: huge,
            path: 'lib/big.dart',
            semanticLabel: 'File content',
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('final value1 = 1;', findRichText: true), findsOneWidget);
    expect(
      find.text('final value500 = 500;', findRichText: true),
      findsNothing,
    );
  });

  testWidgets('tapping a line reports it and shows its footer below it', (
    tester,
  ) async {
    final taps = <(int, bool)>[];
    await tester.pumpWidget(
      hiveTestApp(
        child: SizedBox(
          width: 640,
          height: 300,
          child: HiveFileViewer(
            content: 'one\ntwo\nthree\n',
            semanticLabel: 'File content',
            onLineTap: (line, {required extend}) => taps.add((line, extend)),
            lineFooterBuilder: (line) =>
                line == 2 ? const Text('FOOTER TWO') : null,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('FOOTER TWO'), findsOneWidget);
    await tester.tap(find.text('two', findRichText: true));
    await tester.pump();
    expect(taps, <(int, bool)>[(2, false)]);
  });
}
