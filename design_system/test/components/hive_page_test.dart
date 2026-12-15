import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';

void main() {
  group('HivePage', () {
    for (final entry in <String, ThemeData>{
      'dark': HiveTheme.dark(),
      'light': HiveTheme.light(),
    }.entries) {
      testWidgets('insets child by space3 on all four sides (${entry.key})', (
        tester,
      ) async {
        const childKey = Key('child');
        await tester.pumpWidget(
          hiveTestApp(
            theme: entry.value,
            child: const HivePage(child: SizedBox.expand(key: childKey)),
          ),
        );

        expect(
          tester.getRect(find.byKey(childKey)),
          tester
              .getRect(find.byType(HivePage))
              .deflate(HiveSpacing.standard.space3),
        );
      });
    }

    testWidgets(
      'passes bounded height to a fixed header and Expanded scrolling body',
      (tester) async {
        const listKey = Key('list');
        await tester.pumpWidget(
          hiveTestApp(
            child: SizedBox(
              width: 800,
              height: 600,
              child: HivePage(
                child: Column(
                  children: <Widget>[
                    const Text('Workflows'),
                    Expanded(
                      child: ListView(
                        key: listKey,
                        children: List<Widget>.generate(
                          50,
                          (i) => SizedBox(height: 48, child: Text('Row $i')),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        expect(tester.takeException(), isNull);
        final pageRect = tester.getRect(find.byType(HivePage));
        final listRect = tester.getRect(find.byKey(listKey));
        expect(listRect.bottom, pageRect.bottom - HiveSpacing.standard.space3);
        expect(
          find.descendant(
            of: find.byType(HivePage),
            matching: find.byType(Scrollable),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('adds no decoration, scroll view, focus or semantics node', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          hiveTestApp(
            child: const HivePage(child: SizedBox(width: 10, height: 10)),
          ),
        );

        for (final type in const <Type>[
          DecoratedBox,
          ColoredBox,
          Material,
          PhysicalModel,
          Scrollable,
          Focus,
          Semantics,
        ]) {
          expect(
            find.descendant(
              of: find.byType(HivePage),
              matching: find.byType(type),
            ),
            findsNothing,
            reason: 'HivePage must not add $type',
          );
        }

        expect(
          tester.getSemantics(find.byType(HivePage)),
          same(tester.getSemantics(find.byType(HiveSurface))),
        );
      } finally {
        handle.dispose();
      }
    });
  });
}
