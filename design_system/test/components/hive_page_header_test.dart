import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';

void main() {
  group('HivePageHeader', () {
    testWidgets('vertically centers sibling actions of different heights', (
      tester,
    ) async {
      const tallKey = ValueKey<String>('tall-action');
      const shortKey = ValueKey<String>('short-action');
      await tester.pumpWidget(
        hiveTestApp(
          child: const SizedBox(
            width: 800,
            child: HivePageHeader(
              title: 'Agents',
              subtitle: 'Manage reusable agents.',
              actions: <Widget>[
                SizedBox(key: shortKey, width: 120, height: 40),
                SizedBox(key: tallKey, width: 120, height: 48),
              ],
            ),
          ),
        ),
      );

      final shortRect = tester.getRect(find.byKey(shortKey));
      final tallRect = tester.getRect(find.byKey(tallKey));
      expect(shortRect.center.dy, tallRect.center.dy);
      expect(tallRect.bottom, shortRect.bottom + 4);
    });
  });
}
