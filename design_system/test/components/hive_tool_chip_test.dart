import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';

ShapeDecoration _chipDecoration(WidgetTester tester) {
  final container = tester.widget<AnimatedContainer>(
    find
        .descendant(
          of: find.byType(HiveToolChip),
          matching: find.byType(AnimatedContainer),
        )
        .first,
  );
  return container.decoration! as ShapeDecoration;
}

void main() {
  group('HiveToolChip', () {
    testWidgets(
      'height is 32, width is <= 200 with 300-char label and ellipsis',
      (tester) async {
        final longLabel = 'x' * 300;
        await tester.pumpWidget(
          hiveTestApp(
            child: Center(
              child: HiveToolChip(
                label: longLabel,
                semanticLabel: 'Model settings',
                icon: HiveIcons.model,
                onPressed: () {},
              ),
            ),
          ),
        );

        final size = tester.getSize(find.byType(HiveToolChip));
        expect(size.height, 32);
        expect(size.width, lessThanOrEqualTo(200));

        final text = tester.widget<Text>(find.text(longLabel));
        expect(text.overflow, TextOverflow.ellipsis);
        expect(text.maxLines, 1);
      },
    );

    testWidgets('grows past 200px when not capped', (tester) async {
      await tester.pumpWidget(
        hiveTestApp(
          child: Center(
            child: HiveToolChip(
              label: 'x' * 300,
              semanticLabel: 'Model settings',
              capped: false,
              onPressed: () {},
            ),
          ),
        ),
      );
      expect(tester.getSize(find.byType(HiveToolChip)).width, greaterThan(200));
    });

    testWidgets(
      'HiveToolbarCollapsible turns a chip without room into a named round '
      'icon',
      (tester) async {
        final handle = tester.ensureSemantics();
        Future<void> pumpAt(double width) => tester.pumpWidget(
          hiveTestApp(
            child: Center(
              child: SizedBox(
                width: width,
                child: Align(
                  child: HiveToolbarCollapsible(
                    child: HiveToolChip(
                      label: 'Extra high',
                      semanticLabel: 'Effort',
                      tooltip: 'Effort',
                      icon: HiveIcons.effort,
                      onPressed: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await pumpAt(400);
        expect(find.text('Extra high'), findsOneWidget);
        expect(
          tester.widget<HiveTooltip>(find.byType(HiveTooltip)).message,
          'Effort',
        );

        await pumpAt(80);
        await tester.pumpAndSettle();
        expect(find.text('Extra high'), findsNothing);
        expect(find.byType(HiveIcon), findsOneWidget);
        expect(
          tester.getSize(find.byType(HiveToolChip)),
          const Size.square(32),
        );
        expect(_chipDecoration(tester).shape, isA<CircleBorder>());
        expect(
          tester.widget<HiveTooltip>(find.byType(HiveTooltip)).message,
          'Effort\nExtra high',
        );
        expect(
          tester.getSemantics(find.byType(HiveToolChip)),
          isSemantics(label: 'Effort', value: 'Extra high', hint: ''),
        );
        handle.dispose();
      },
    );

    testWidgets(
      'truncated label shows Tooltip with full label; short label has none',
      (tester) async {
        final longLabel = 'Claude Code · Opus 4.6 · High · ${'x' * 200}';
        await tester.pumpWidget(
          hiveTestApp(
            child: Center(
              child: HiveToolChip(
                label: longLabel,
                semanticLabel: 'Model settings',
                onPressed: () {},
              ),
            ),
          ),
        );

        final tooltip = tester.widget<Tooltip>(find.byType(Tooltip));
        expect(tooltip.message, longLabel);

        await tester.pumpWidget(
          hiveTestApp(
            child: Center(
              child: HiveToolChip(
                label: 'Opus 4.6',
                semanticLabel: 'Model settings',
                onPressed: () {},
              ),
            ),
          ),
        );

        expect(find.byType(Tooltip), findsNothing);
      },
    );

    testWidgets(
      'semantics expose semanticLabel, full label value, and expanded',
      (tester) async {
        final handle = tester.ensureSemantics();
        final longLabel = 'Model ${'a' * 250}';
        await tester.pumpWidget(
          hiveTestApp(
            child: Center(
              child: HiveToolChip(
                label: longLabel,
                semanticLabel: 'Model settings',
                open: true,
                onPressed: () {},
              ),
            ),
          ),
        );

        expect(
          tester.getSemantics(find.byType(HiveToolChip)),
          matchesSemantics(
            label: 'Model settings',
            value: longLabel,
            isButton: true,
            isEnabled: true,
            hasEnabledState: true,
            hasExpandedState: true,
            isExpanded: true,
            hasTapAction: true,
          ),
        );
        handle.dispose();
      },
    );

    testWidgets(
      'open uses surface3 + borderStrong; idle uses surface2 + borderSubtle',
      (tester) async {
        await tester.pumpWidget(
          hiveTestApp(
            child: Center(
              child: HiveToolChip(
                label: 'Opus 4.6',
                semanticLabel: 'Model settings',
                onPressed: () {},
              ),
            ),
          ),
        );

        var decoration = _chipDecoration(tester);
        expect(decoration.color, HiveColors.dark.surface2);
        expect(
          (decoration.shape as OutlinedBorder).side.color,
          HiveColors.dark.borderSubtle,
        );

        await tester.pumpWidget(
          hiveTestApp(
            child: Center(
              child: HiveToolChip(
                label: 'Opus 4.6',
                semanticLabel: 'Model settings',
                open: true,
                onPressed: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        decoration = _chipDecoration(tester);
        expect(decoration.color, HiveColors.dark.surface3);
        expect(
          (decoration.shape as OutlinedBorder).side.color,
          HiveColors.dark.borderStrong,
        );
      },
    );

    testWidgets(
      'read-only chip hides chevron, skips focus, shows tooltip, and contrast',
      (tester) async {
        final handle = tester.ensureSemantics();
        final nextFocus = FocusNode();
        addTearDown(nextFocus.dispose);

        await tester.pumpWidget(
          hiveTestApp(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const HiveToolChip(
                    label: 'my-repo',
                    semanticLabel: 'Folder',
                    icon: HiveIcons.folder,
                    tooltip: 'A chat stays in its folder',
                  ),
                  HiveButton(
                    label: 'Next',
                    focusNode: nextFocus,
                    onPressed: () {},
                  ),
                ],
              ),
            ),
          ),
        );

        // No chevron icon.
        expect(
          find.byWidgetPredicate(
            (w) => w is HiveIcon && w.icon == HiveIcons.chevronDown,
          ),
          findsNothing,
        );

        // Tooltip is present.
        final tooltip = tester.widget<Tooltip>(find.byType(Tooltip));
        expect(tooltip.message, 'A chat stays in its folder');

        // Not focusable: Tab skips the read-only chip and focuses Next.
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(nextFocus.hasFocus, isTrue);

        // Contrast guideline passes.
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      },
    );

    testWidgets(
      'Enter and Space trigger onPressed and passes labeledTapTargetGuideline',
      (tester) async {
        final handle = tester.ensureSemantics();
        var count = 0;
        final focusNode = FocusNode();
        addTearDown(focusNode.dispose);

        await tester.pumpWidget(
          hiveTestApp(
            child: Center(
              child: HiveToolChip(
                label: 'Opus 4.6',
                semanticLabel: 'Model settings',
                focusNode: focusNode,
                onPressed: () => count++,
              ),
            ),
          ),
        );

        focusNode.requestFocus();
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(count, 1);

        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(count, 2);

        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      },
    );
  });
}
