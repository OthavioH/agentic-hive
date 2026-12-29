// Not bundled by very_good test: the real Geist loaded here would leak
// into other tests' text metrics and contrast checks.
@Tags(<String>['skip_very_good_optimization'])
library;

import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';

void main() {
  setUpAll(() async {
    await loadHiveFonts();
    await loadPackageGeist();
  });

  group('HivePageHeader narrow width and text scale', () {
    testWidgets(
      'wraps AgentsPage-like actions without overflow at 480px and 2x scale',
      (tester) async {
        await tester.pumpWidget(
          hiveTestApp(
            child: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 480,
                  child: HivePageHeader(
                    title: 'Agents',
                    actions: <Widget>[
                      HiveSegmentedControl<bool>(
                        segments: const <HiveSegment<bool>>[
                          HiveSegment<bool>(value: false, label: 'Workspace'),
                          HiveSegment<bool>(value: true, label: 'Global'),
                        ],
                        selected: false,
                        semanticLabel: 'Agent scope',
                        onChanged: (_) {},
                      ),
                      HiveButton(
                        label: 'New agent',
                        icon: HiveIcons.add,
                        onPressed: () {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'wraps RunsPage-like actions without overflow at 360px and 2x scale',
      (tester) async {
        await tester.pumpWidget(
          hiveTestApp(
            child: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 360,
                  child: HivePageHeader(
                    title: 'Runs',
                    subtitle: 'Monitor active and recent workflow runs.',
                    actions: <Widget>[
                      HiveButton(
                        label: 'Refresh',
                        icon: HiveIcons.refresh,
                        variant: HiveButtonVariant.secondary,
                        onPressed: () {},
                      ),
                      HiveButton(
                        label: 'New run',
                        icon: HiveIcons.play,
                        onPressed: () {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('stacks long actions at 520px and 2x scale', (tester) async {
      await tester.pumpWidget(
        hiveTestApp(
          child: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 520,
                child: HivePageHeader(
                  title: 'Agents',
                  actions: <Widget>[
                    HiveSegmentedControl<bool>(
                      segments: const <HiveSegment<bool>>[
                        HiveSegment<bool>(value: false, label: 'My Workspace'),
                        HiveSegment<bool>(value: true, label: 'Global'),
                      ],
                      selected: false,
                      semanticLabel: 'Agent scope',
                      onChanged: (_) {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      expect(
        tester.getRect(find.text('Global')).top,
        greaterThan(tester.getRect(find.text('Agents')).bottom),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('keeps title and actions on one row at 800px and 1x scale', (
      tester,
    ) async {
      await tester.pumpWidget(
        hiveTestApp(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              child: HivePageHeader(
                title: 'Runs',
                subtitle: 'Monitor active and recent workflow runs.',
                actions: <Widget>[
                  HiveButton(
                    label: 'Refresh',
                    icon: HiveIcons.refresh,
                    variant: HiveButtonVariant.secondary,
                    onPressed: () {},
                  ),
                  HiveButton(
                    label: 'New run',
                    icon: HiveIcons.play,
                    onPressed: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      final titleRect = tester.getRect(find.text('Runs'));
      final refreshRect = tester.getRect(find.text('Refresh'));
      final newRunRect = tester.getRect(find.text('New run'));
      expect(refreshRect.left, greaterThan(titleRect.right));
      expect(refreshRect.center.dy, closeTo(newRunRect.center.dy, 0.5));
      expect(tester.takeException(), isNull);
    });
  });
}
