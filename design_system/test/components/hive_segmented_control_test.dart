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

  group('HiveSegmentedControl sizing and text scale', () {
    const segments = <HiveSegment<String>>[
      HiveSegment<String>(value: 'raw', label: 'Raw'),
      HiveSegment<String>(value: 'preview', label: 'Preview'),
    ];

    double unclippedTextHeight(WidgetTester tester, Finder textFinder) {
      final paragraph = tester.renderObject<RenderBox>(textFinder);
      return paragraph.getMaxIntrinsicHeight(double.infinity);
    }

    testWidgets('grows vertically to fit label at 2x text scale', (
      tester,
    ) async {
      await tester.pumpWidget(
        hiveTestApp(
          child: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Center(
              child: HiveSegmentedControl<String>(
                segments: segments,
                selected: 'raw',
                semanticLabel: 'Prompt view',
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );

      final segmentContainer = find.descendant(
        of: find.byType(HiveSegmentedControl<String>),
        matching: find.byType(AnimatedContainer),
      );
      final segmentHeight = tester.getSize(segmentContainer.first).height;
      final textHeight = unclippedTextHeight(tester, find.text('Raw'));
      expect(
        segmentHeight,
        greaterThanOrEqualTo(textHeight + HiveSpacing.standard.spaceHalf * 2),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('segment height matches small HiveButton at 1x, 1.3x, and 2x', (
      tester,
    ) async {
      for (final scale in <double>[1, 1.3, 2]) {
        await tester.pumpWidget(
          hiveTestApp(
            child: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    HiveSegmentedControl<String>(
                      segments: segments,
                      selected: 'raw',
                      semanticLabel: 'Prompt view',
                      onChanged: (_) {},
                    ),
                    const SizedBox(width: 8),
                    HiveButton(
                      label: 'Raw',
                      size: HiveButtonSize.small,
                      onPressed: () {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        final segmentContainer = find.descendant(
          of: find.byType(HiveSegmentedControl<String>),
          matching: find.byType(AnimatedContainer),
        );
        final buttonContainer = find.descendant(
          of: find.byType(HiveButton),
          matching: find.byType(AnimatedContainer),
        );

        final segmentHeight = tester.getSize(segmentContainer.first).height;
        final buttonHeight = tester.getSize(buttonContainer).height;

        if (scale == 1) {
          expect(segmentHeight, HiveSpacing.standard.space4);
        }
        expect(
          segmentHeight,
          buttonHeight,
          reason:
              'segment height ($segmentHeight) must match small HiveButton '
              '($buttonHeight) at ${scale}x',
        );
        expect(tester.takeException(), isNull);
      }
    });
  });
}
