import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Verifies that [HivePage] is present and positions [content] at exactly
/// `(space3, space3)` from the [HivePage] top-left corner.
void expectHivePageInset(WidgetTester tester, Finder content) {
  final pageFinder = find.byType(HivePage);
  expect(pageFinder, findsOneWidget);
  final spacing = tester.element(pageFinder).hiveSpacing;
  expect(
    tester.getTopLeft(content) - tester.getTopLeft(pageFinder),
    Offset(spacing.space3, spacing.space3),
  );
}

/// Verifies that no [DecoratedBox] inside [HivePage] wrapping [content]
/// paints a `surface1` [BoxDecoration] panel.
void expectNoPagePanel(WidgetTester tester, Finder content) {
  final pageFinder = find.byType(HivePage);
  expect(pageFinder, findsOneWidget);
  final colors = tester.element(pageFinder).hiveColors;
  final ancestors = find.descendant(
    of: pageFinder,
    matching: find.ancestor(of: content, matching: find.byType(DecoratedBox)),
  );
  for (final box in tester.widgetList<DecoratedBox>(ancestors)) {
    final decoration = box.decoration;
    if (decoration is BoxDecoration) {
      expect(decoration.color, isNot(colors.surface1));
    }
  }
}
