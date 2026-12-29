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

    testWidgets(
      'fills available width and start-aligns title with no actions in Center',
      (tester) async {
        const containerKey = ValueKey<String>('container');
        const headerKey = ValueKey<String>('header');
        await tester.pumpWidget(
          hiveTestApp(
            child: const SizedBox(
              key: containerKey,
              width: 800,
              child: Center(
                child: HivePageHeader(
                  key: headerKey,
                  title: 'Agents',
                  subtitle: 'Manage reusable agents.',
                ),
              ),
            ),
          ),
        );

        final containerRect = tester.getRect(find.byKey(containerKey));
        final headerRect = tester.getRect(find.byKey(headerKey));
        final titleRect = tester.getRect(find.text('Agents'));
        expect(headerRect.width, containerRect.width);
        expect(titleRect.left, containerRect.left);
      },
    );

    testWidgets('start-aligns actions when stacked on a narrow width', (
      tester,
    ) async {
      const actionKey = ValueKey<String>('first-action');
      const headerKey = ValueKey<String>('header');
      await tester.pumpWidget(
        hiveTestApp(
          child: const Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              child: HivePageHeader(
                key: headerKey,
                title: 'Agents',
                actions: <Widget>[
                  SizedBox(key: actionKey, width: 120, height: 40),
                ],
              ),
            ),
          ),
        ),
      );

      final headerRect = tester.getRect(find.byKey(headerKey));
      final titleRect = tester.getRect(find.text('Agents'));
      final actionRect = tester.getRect(find.byKey(actionKey));
      expect(actionRect.top, greaterThan(titleRect.bottom));
      expect(actionRect.left, headerRect.left);
    });
  });
}
