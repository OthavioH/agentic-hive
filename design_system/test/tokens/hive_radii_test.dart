import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';

ShapeBorder _shapeAround(WidgetTester tester, Finder child) {
  final container = tester.widget<AnimatedContainer>(
    find.ancestor(of: child, matching: find.byType(AnimatedContainer)).first,
  );
  return (container.decoration! as ShapeDecoration).shape;
}

BorderRadiusGeometry _radius(ShapeBorder shape) =>
    (shape as RoundedRectangleBorder).borderRadius;

void main() {
  const radii = HiveRadii.standard;

  test('roles are control 8, card 12, panel 16 and a full pill', () {
    expect(radii.roles, <String, double>{
      'radiusControl': 8,
      'radiusPill': 999,
      'radiusCard': 12,
      'radiusPanel': 16,
    });
  });

  testWidgets('text buttons are radiusControl, icon-only buttons circles', (
    tester,
  ) async {
    await tester.pumpWidget(
      hiveTestApp(
        child: Column(
          children: <Widget>[
            HiveButton(label: 'Run', onPressed: () {}),
            HiveIconButton(
              icon: HiveIcons.refresh,
              semanticLabel: 'Refresh',
              onPressed: () {},
            ),
          ],
        ),
      ),
    );

    expect(_radius(_shapeAround(tester, find.text('Run'))), radii.control);
    expect(_shapeAround(tester, find.byType(HiveIcon)), isA<CircleBorder>());
  });

  testWidgets('segments are concentric with their radiusControl track', (
    tester,
  ) async {
    await tester.pumpWidget(
      hiveTestApp(
        child: HiveSegmentedControl<int>(
          segments: const <HiveSegment<int>>[
            HiveSegment<int>(value: 0, label: 'Raw'),
            HiveSegment<int>(value: 1, label: 'Preview'),
          ],
          selected: 0,
          onChanged: (_) {},
          semanticLabel: 'View',
        ),
      ),
    );

    expect(
      _radius(_shapeAround(tester, find.text('Raw'))),
      BorderRadius.circular(4),
    );
  });

  for (final expanded in <bool>[false, true]) {
    testWidgets('rail icon stays a circle when expanded is $expanded', (
      tester,
    ) async {
      await tester.pumpWidget(
        hiveTestApp(
          child: SizedBox(
            width: 240,
            child: HiveRailItem(
              icon: HiveIcons.overview,
              label: 'Overview',
              selected: true,
              expanded: expanded,
              onPressed: () {},
            ),
          ),
        ),
      );

      final containers = tester.widgetList<AnimatedContainer>(
        find.byType(AnimatedContainer),
      );
      final row = (containers.first.decoration! as ShapeDecoration).shape;
      final icon = containers.last.decoration! as BoxDecoration;
      expect(icon.shape, BoxShape.circle);
      if (expanded) {
        expect(_radius(row), radii.control);
      } else {
        expect(row, isA<CircleBorder>());
      }
    });
  }
}
