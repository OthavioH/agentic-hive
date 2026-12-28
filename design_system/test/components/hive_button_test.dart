// Not bundled by very_good test: the real Geist loaded here would leak
// into other tests' text metrics and contrast checks.
@Tags(<String>['skip_very_good_optimization'])
library;

import 'dart:ui';

import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';

void main() {
  setUpAll(() async {
    await loadHiveFonts();
    await loadPackageGeist();
  });

  group('HiveButton', () {
    testWidgets('fires onPressed when enabled', (tester) async {
      var tapped = 0;
      await tester.pumpWidget(
        hiveTestApp(
          child: HiveButton(label: 'Run workflow', onPressed: () => tapped++),
        ),
      );

      await tester.tap(find.text('Run workflow'));
      await tester.pump();

      expect(tapped, 1);
    });

    testWidgets('ignores taps when disabled (onPressed is null)', (
      tester,
    ) async {
      await tester.pumpWidget(
        hiveTestApp(
          child: const HiveButton(label: 'Disabled', onPressed: null),
        ),
      );

      await tester.tap(find.text('Disabled'));
      await tester.pump();

      final semantics = tester.getSemantics(find.byType(HiveButton));
      expect(semantics.label, 'Disabled');
    });

    testWidgets('shows spinner and ignores taps when loading', (tester) async {
      var tapped = 0;
      await tester.pumpWidget(
        hiveTestApp(
          child: HiveButton(
            label: 'Saving',
            loading: true,
            onPressed: () => tapped++,
          ),
        ),
      );

      // The spinner is the only painter inside the label row (the focus
      // ring's painter wraps the whole button).
      expect(
        find.descendant(
          of: find.byType(Row),
          matching: find.byType(CustomPaint),
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Saving'));
      await tester.pump();

      expect(tapped, 0);
    });

    testWidgets('activates via keyboard Enter when focused', (tester) async {
      var tapped = 0;
      await tester.pumpWidget(
        hiveTestApp(
          child: HiveButton(
            label: 'Confirm',
            autofocus: true,
            onPressed: () => tapped++,
          ),
        ),
      );
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(tapped, 1);
    });

    testWidgets('uses custom semanticLabel when provided', (tester) async {
      await tester.pumpWidget(
        hiveTestApp(
          child: HiveButton(
            label: 'Run',
            semanticLabel: 'Run selected workflow',
            onPressed: () {},
          ),
        ),
      );

      expect(find.bySemanticsLabel('Run selected workflow'), findsOneWidget);
    });

    group('sizing and text scale', () {
      const expected1xHeights = <HiveButtonSize, double>{
        HiveButtonSize.small: 32,
        HiveButtonSize.medium: 40,
        HiveButtonSize.large: 48,
      };

      double unclippedTextHeight(WidgetTester tester, Finder textFinder) {
        final paragraph = tester.renderObject<RenderBox>(textFinder);
        return paragraph.getMaxIntrinsicHeight(double.infinity);
      }

      for (final size in HiveButtonSize.values) {
        testWidgets('${size.name} keeps ${expected1xHeights[size]}px at 1x '
            'inside loose bounded height', (tester) async {
          await tester.pumpWidget(
            hiveTestApp(
              child: Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 200),
                  child: HiveButton(
                    label: 'Change harness',
                    size: size,
                    onPressed: () {},
                  ),
                ),
              ),
            ),
          );

          final buttonSize = tester.getSize(find.byType(HiveButton));
          expect(buttonSize.height, expected1xHeights[size]);
        });

        testWidgets(
          '${size.name} grows to fit label without clipping at 2x text scale',
          (tester) async {
            await tester.pumpWidget(
              hiveTestApp(
                child: MediaQuery(
                  data: const MediaQueryData(textScaler: TextScaler.linear(2)),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 200),
                      child: HiveButton(
                        label: 'Change harness',
                        size: size,
                        onPressed: () {},
                      ),
                    ),
                  ),
                ),
              ),
            );

            final buttonSize = tester.getSize(find.byType(HiveButton));
            final textHeight = unclippedTextHeight(
              tester,
              find.text('Change harness'),
            );
            expect(
              buttonSize.height,
              greaterThanOrEqualTo(
                textHeight + HiveSpacing.standard.spaceHalf * 2,
              ),
            );
            expect(
              buttonSize.height,
              greaterThanOrEqualTo(expected1xHeights[size]!),
            );
            expect(buttonSize.height, lessThan(200));
            expect(tester.takeException(), isNull);
          },
        );
      }

      for (final scale in <double>[1, 1.3, 2]) {
        for (final size in HiveButtonSize.values) {
          testWidgets(
            'all variants share equal ${size.name} height at ${scale}x',
            (tester) async {
              final sizes = <HiveButtonVariant, Size>{};
              for (final variant in HiveButtonVariant.values) {
                await tester.pumpWidget(
                  hiveTestApp(
                    child: MediaQuery(
                      data: MediaQueryData(
                        textScaler: TextScaler.linear(scale),
                      ),
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 200),
                          child: HiveButton(
                            key: ValueKey<HiveButtonVariant>(variant),
                            label: 'Change harness',
                            variant: variant,
                            size: size,
                            onPressed: () {},
                          ),
                        ),
                      ),
                    ),
                  ),
                );
                sizes[variant] = tester.getSize(find.byType(HiveButton));
                if (scale == 1) {
                  expect(
                    sizes[variant]!.height,
                    expected1xHeights[size],
                    reason:
                        '${variant.name} ${size.name} should stay '
                        '${expected1xHeights[size]}px at 1x',
                  );
                }
              }

              final primarySize = sizes[HiveButtonVariant.primary]!;
              for (final entry in sizes.entries) {
                expect(
                  entry.value.height,
                  primarySize.height,
                  reason:
                      '${entry.key.name} ${size.name} height '
                      '(${entry.value.height}) must match primary '
                      '(${primarySize.height}) at ${scale}x',
                );
              }
              expect(
                sizes[HiveButtonVariant.secondary]!.width,
                primarySize.width + 2 * HiveElevation.dark.hairline,
                reason:
                    'secondary ${size.name} should be 2*hairline wider than '
                    'primary at ${scale}x (matching development)',
              );
            },
          );
        }
      }

      testWidgets(
        'loading, disabled, and icon variants keep 1x height and grow at 2x',
        (tester) async {
          final variants = <({String name, Widget widget})>[
            (
              name: 'loading',
              widget: HiveButton(
                label: 'Change harness',
                loading: true,
                onPressed: () {},
              ),
            ),
            (
              name: 'disabled',
              widget: const HiveButton(
                label: 'Change harness',
                onPressed: null,
              ),
            ),
            (
              name: 'icon',
              widget: HiveButton(
                label: 'Change harness',
                icon: HiveIcons.settings,
                onPressed: () {},
              ),
            ),
          ];

          for (final variant in variants) {
            await tester.pumpWidget(
              hiveTestApp(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 200),
                    child: variant.widget,
                  ),
                ),
              ),
            );
            expect(
              tester.getSize(find.byType(HiveButton)).height,
              40,
              reason: '${variant.name} should stay 40px at 1x',
            );

            await tester.pumpWidget(
              hiveTestApp(
                child: MediaQuery(
                  data: const MediaQueryData(textScaler: TextScaler.linear(2)),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 200),
                      child: variant.widget,
                    ),
                  ),
                ),
              ),
            );
            final buttonHeight = tester.getSize(find.byType(HiveButton)).height;
            final textHeight = unclippedTextHeight(
              tester,
              find.text('Change harness'),
            );
            expect(
              buttonHeight,
              greaterThanOrEqualTo(textHeight),
              reason: '${variant.name} should fit label at 2x',
            );
            expect(buttonHeight, lessThan(200));
            expect(tester.takeException(), isNull);
          }
        },
      );

      testWidgets('centers content horizontally when stretched in a column', (
        tester,
      ) async {
        const labelOnlyKey = ValueKey<String>('stretched-label');
        const withIconKey = ValueKey<String>('stretched-icon');
        await tester.pumpWidget(
          hiveTestApp(
            child: Center(
              child: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    HiveButton(
                      key: labelOnlyKey,
                      label: 'Change harness',
                      variant: HiveButtonVariant.secondary,
                      onPressed: () {},
                    ),
                    HiveButton(
                      key: withIconKey,
                      label: 'Delete node',
                      icon: HiveIcons.delete,
                      variant: HiveButtonVariant.danger,
                      onPressed: () {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        final labelButtonRect = tester.getRect(find.byKey(labelOnlyKey));
        final labelTextRect = tester.getRect(find.text('Change harness'));
        expect(
          labelTextRect.center.dx,
          closeTo(labelButtonRect.center.dx, 0.5),
        );

        final iconButtonRect = tester.getRect(find.byKey(withIconKey));
        final iconRect = tester.getRect(
          find.descendant(
            of: find.byKey(withIconKey),
            matching: find.byType(HiveIcon),
          ),
        );
        final iconTextRect = tester.getRect(find.text('Delete node'));
        final contentCenterDx = (iconRect.left + iconTextRect.right) / 2;
        expect(contentCenterDx, closeTo(iconButtonRect.center.dx, 0.5));
      });
    });
  });

  group('HiveIconButton', () {
    testWidgets('fires onPressed when enabled and exposes semanticLabel', (
      tester,
    ) async {
      var tapped = 0;
      await tester.pumpWidget(
        hiveTestApp(
          child: HiveIconButton(
            icon: HiveIcons.settings,
            semanticLabel: 'Open settings',
            onPressed: () => tapped++,
          ),
        ),
      );

      expect(find.bySemanticsLabel('Open settings'), findsOneWidget);

      await tester.tap(find.byType(HiveIconButton));
      await tester.pump();

      expect(tapped, 1);
    });

    testWidgets('ignores taps when disabled', (tester) async {
      await tester.pumpWidget(
        hiveTestApp(
          child: const HiveIconButton(
            icon: HiveIcons.settings,
            semanticLabel: 'Disabled settings',
            onPressed: null,
          ),
        ),
      );

      await tester.tap(find.byType(HiveIconButton));
      await tester.pump();

      expect(find.bySemanticsLabel('Disabled settings'), findsOneWidget);
    });

    testWidgets('shows a spinner and ignores taps and keys when loading', (
      tester,
    ) async {
      var tapped = 0;
      await tester.pumpWidget(
        hiveTestApp(
          child: HiveIconButton(
            icon: HiveIcons.refresh,
            semanticLabel: 'Re-check Claude Code',
            loading: true,
            autofocus: true,
            onPressed: () => tapped++,
          ),
        ),
      );
      await tester.pump();

      final inButton = find.byType(HiveIconButton);
      expect(
        find.descendant(of: inButton, matching: find.byType(HiveIcon)),
        findsNothing,
      );
      expect(
        find.descendant(
          of: inButton,
          matching: find.byType(RotationTransition),
        ),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Re-check Claude Code'), findsOneWidget);

      await tester.tap(inButton);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(tapped, 0);
    });

    testWidgets('restores the icon and activation after loading', (
      tester,
    ) async {
      var tapped = 0;
      Widget button({required bool loading}) => hiveTestApp(
        child: HiveIconButton(
          icon: HiveIcons.refresh,
          semanticLabel: 'Re-check Codex',
          loading: loading,
          onPressed: () => tapped++,
        ),
      );

      await tester.pumpWidget(button(loading: true));
      await tester.pumpWidget(button(loading: false));

      expect(
        find.descendant(
          of: find.byType(HiveIconButton),
          matching: find.byType(HiveIcon),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byType(HiveIconButton));
      await tester.pump();

      expect(tapped, 1);
    });

    testWidgets('keeps its diameter while loading', (tester) async {
      Widget button({required bool loading}) => hiveTestApp(
        child: Center(
          child: HiveIconButton(
            icon: HiveIcons.refresh,
            semanticLabel: 'Re-check Gemini CLI',
            loading: loading,
            onPressed: () {},
          ),
        ),
      );

      await tester.pumpWidget(button(loading: false));
      final resting = tester.getSize(find.byType(HiveIconButton));
      await tester.pumpWidget(button(loading: true));

      expect(tester.getSize(find.byType(HiveIconButton)), resting);
    });

    testWidgets('dangerHover uses danger/onDanger on hover and pressed', (
      tester,
    ) async {
      final controller = WidgetStatesController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        hiveTestApp(
          child: HiveIconButton.dangerHover(
            icon: HiveIcons.close,
            semanticLabel: 'Close to tray',
            statesController: controller,
            onPressed: () {},
          ),
        ),
      );

      const colors = HiveColors.dark;
      ShapeDecoration decoration() =>
          tester
                  .widget<AnimatedContainer>(
                    find.descendant(
                      of: find.byType(HiveIconButton),
                      matching: find.byType(AnimatedContainer),
                    ),
                  )
                  .decoration!
              as ShapeDecoration;

      HiveIcon iconWidget() => tester.widget<HiveIcon>(
        find.descendant(
          of: find.byType(HiveIconButton),
          matching: find.byType(HiveIcon),
        ),
      );

      // Resting: transparent background, onSurface icon, CircleBorder.
      expect(decoration().color, colors.background.withValues(alpha: 0));
      expect(decoration().shape, isA<CircleBorder>());
      expect(iconWidget().color, colors.onSurface);
      expect(find.bySemanticsLabel('Close to tray'), findsOneWidget);

      // Hovered: danger background, onDanger icon.
      controller.update(WidgetState.hovered, true);
      await tester.pump();
      expect(decoration().color, colors.danger);
      expect(iconWidget().color, colors.onDanger);

      // Pressed: pressed state layer over danger, onDanger icon.
      controller.update(WidgetState.pressed, true);
      await tester.pump();
      expect(
        decoration().color,
        Color.alphaBlend(
          colors.onDanger.withValues(alpha: colors.pressedOpacity),
          colors.danger,
        ),
      );
      expect(iconWidget().color, colors.onDanger);
    });

    testWidgets('dangerHover uses light theme danger/onDanger on hover', (
      tester,
    ) async {
      final controller = WidgetStatesController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        hiveTestApp(
          theme: HiveTheme.light(),
          child: HiveIconButton.dangerHover(
            icon: HiveIcons.close,
            semanticLabel: 'Close window',
            statesController: controller,
            onPressed: () {},
          ),
        ),
      );

      const colors = HiveColors.light;
      ShapeDecoration decoration() =>
          tester
                  .widget<AnimatedContainer>(
                    find.descendant(
                      of: find.byType(HiveIconButton),
                      matching: find.byType(AnimatedContainer),
                    ),
                  )
                  .decoration!
              as ShapeDecoration;

      HiveIcon iconWidget() => tester.widget<HiveIcon>(
        find.descendant(
          of: find.byType(HiveIconButton),
          matching: find.byType(HiveIcon),
        ),
      );

      expect(decoration().color, colors.background.withValues(alpha: 0));
      expect(iconWidget().color, colors.onSurface);

      controller.update(WidgetState.hovered, true);
      await tester.pump();
      expect(decoration().color, colors.danger);
      expect(iconWidget().color, colors.onDanger);
    });

    testWidgets('dangerHover keeps ghost look when disabled', (tester) async {
      final controller = WidgetStatesController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        hiveTestApp(
          child: HiveIconButton.dangerHover(
            icon: HiveIcons.close,
            semanticLabel: 'Close disabled',
            statesController: controller,
            onPressed: null,
          ),
        ),
      );

      const colors = HiveColors.dark;
      ShapeDecoration decoration() =>
          tester
                  .widget<AnimatedContainer>(
                    find.descendant(
                      of: find.byType(HiveIconButton),
                      matching: find.byType(AnimatedContainer),
                    ),
                  )
                  .decoration!
              as ShapeDecoration;

      HiveIcon iconWidget() => tester.widget<HiveIcon>(
        find.descendant(
          of: find.byType(HiveIconButton),
          matching: find.byType(HiveIcon),
        ),
      );

      expect(find.bySemanticsLabel('Close disabled'), findsOneWidget);
      expect(decoration().color, colors.background.withValues(alpha: 0));
      expect(iconWidget().color, colors.onSurface);

      controller
        ..update(WidgetState.hovered, true)
        ..update(WidgetState.pressed, true);
      await tester.pump();
      expect(decoration().color, colors.background.withValues(alpha: 0));
      expect(iconWidget().color, colors.onSurface);
    });

    testWidgets('window caption icons render and are listed in interface', (
      tester,
    ) async {
      expect(HiveIcons.interface['minimize'], HiveIcons.minimize);
      expect(HiveIcons.interface['maximize'], HiveIcons.maximize);
      expect(HiveIcons.interface['restore'], HiveIcons.restore);

      await tester.pumpWidget(
        hiveTestApp(
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              HiveIcon(HiveIcons.minimize, semanticLabel: 'Minimize'),
              HiveIcon(HiveIcons.maximize, semanticLabel: 'Maximize'),
              HiveIcon(HiveIcons.restore, semanticLabel: 'Restore'),
            ],
          ),
        ),
      );

      expect(find.byType(HiveIcon), findsNWidgets(3));
      expect(find.bySemanticsLabel('Minimize'), findsOneWidget);
      expect(find.bySemanticsLabel('Maximize'), findsOneWidget);
      expect(find.bySemanticsLabel('Restore'), findsOneWidget);
    });

    testWidgets('move icons render and are listed in interface', (
      tester,
    ) async {
      expect(HiveIcons.interface['moveUp'], HiveIcons.moveUp);
      expect(HiveIcons.interface['moveDown'], HiveIcons.moveDown);

      await tester.pumpWidget(
        hiveTestApp(
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              HiveIcon(HiveIcons.moveUp, semanticLabel: 'Move up'),
              HiveIcon(HiveIcons.moveDown, semanticLabel: 'Move down'),
            ],
          ),
        ),
      );

      expect(find.byType(HiveIcon), findsNWidgets(2));
      expect(find.bySemanticsLabel('Move up'), findsOneWidget);
      expect(find.bySemanticsLabel('Move down'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('disabled button announces disabledReason as its hint', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        const reason = 'Unavailable while the workflow is being deleted.';
        await tester.pumpWidget(
          hiveTestApp(
            child: const HiveIconButton(
              icon: HiveIcons.copy,
              semanticLabel: 'Duplicate workflow',
              onPressed: null,
              disabledReason: reason,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester.getSemantics(find.bySemanticsLabel('Duplicate workflow')),
          isSemantics(
            label: 'Duplicate workflow',
            hint: reason,
            isButton: true,
            hasEnabledState: true,
            isEnabled: false,
          ),
        );
      } finally {
        handle.dispose();
      }
    });

    testWidgets('disabled button shows disabledReason in a tooltip on hover', (
      tester,
    ) async {
      const reason = 'Unavailable while the workflow is being deleted.';
      await tester.pumpWidget(
        hiveTestApp(
          child: const HiveIconButton(
            icon: HiveIcons.copy,
            semanticLabel: 'Duplicate workflow',
            onPressed: null,
            disabledReason: reason,
          ),
        ),
      );

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await tester.pump();
      await gesture.moveTo(tester.getCenter(find.byType(HiveIconButton)));
      await tester.pump(HiveMotionTokens.standard.long);
      await tester.pumpAndSettle();

      expect(find.text(reason), findsOneWidget);
    });

    testWidgets('the tooltip adds no semantics node', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        const reason = 'Unavailable while the workflow is being deleted.';
        await tester.pumpWidget(
          hiveTestApp(
            child: const HiveIconButton(
              icon: HiveIcons.copy,
              semanticLabel: 'Duplicate workflow',
              onPressed: null,
              disabledReason: reason,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.bySemanticsLabel(reason), findsNothing);
      } finally {
        handle.dispose();
      }
    });

    testWidgets('tooltip uses surface3, onSurface bodySmall text', (
      tester,
    ) async {
      const reason = 'Unavailable while the workflow is being deleted.';
      for (final theme in <ThemeData>[HiveTheme.dark(), HiveTheme.light()]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const Scaffold(
              body: Center(
                child: HiveIconButton(
                  icon: HiveIcons.copy,
                  semanticLabel: 'Duplicate workflow',
                  onPressed: null,
                  disabledReason: reason,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final colors = theme.extension<HiveColors>()!;
        final tooltip = tester.widget<Tooltip>(find.byType(Tooltip));
        final decoration = tooltip.decoration! as ShapeDecoration;
        expect(decoration.color, colors.surface3);
        final border = decoration.shape as RoundedRectangleBorder;
        expect(border.borderRadius, HiveRadii.standard.control);
        expect(border.side.color, colors.borderSubtle);
        expect(tooltip.textStyle!.color, colors.onSurface);
      }
    });

    testWidgets('enabled button ignores disabledReason', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        const reason = 'Unavailable while the workflow is being deleted.';
        for (final loading in <bool>[false, true]) {
          await tester.pumpWidget(
            hiveTestApp(
              child: HiveIconButton(
                icon: HiveIcons.copy,
                semanticLabel: 'Duplicate workflow',
                onPressed: () {},
                loading: loading,
                disabledReason: reason,
              ),
            ),
          );

          expect(find.byType(Tooltip), findsNothing);
          expect(
            tester
                .getSemantics(find.bySemanticsLabel('Duplicate workflow'))
                .hint,
            isEmpty,
          );
        }
      } finally {
        handle.dispose();
      }
    });

    testWidgets('dangerHover accepts disabledReason', (tester) async {
      await tester.pumpWidget(
        hiveTestApp(
          child: const HiveIconButton.dangerHover(
            icon: HiveIcons.close,
            semanticLabel: 'Close',
            onPressed: null,
            disabledReason: 'Unavailable',
          ),
        ),
      );

      expect(find.byType(Tooltip), findsOneWidget);
    });

    testWidgets('tooltip waits zero when animations are disabled', (
      tester,
    ) async {
      await tester.pumpWidget(
        hiveTestApp(
          child: const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: HiveIconButton(
              icon: HiveIcons.copy,
              semanticLabel: 'Duplicate workflow',
              onPressed: null,
              disabledReason: 'Unavailable',
            ),
          ),
        ),
      );

      final tooltip = tester.widget<Tooltip>(find.byType(Tooltip));
      expect(tooltip.waitDuration, Duration.zero);
    });
  });

  group('HiveIconButton round accent', () {
    testWidgets('is 40x40 and round', (tester) async {
      await tester.pumpWidget(
        hiveTestApp(
          child: Center(
            child: HiveIconButton(
              icon: HiveIcons.send,
              semanticLabel: 'Send',
              variant: HiveButtonVariant.primary,
              onPressed: () {},
            ),
          ),
        ),
      );

      final buttonFinder = find.byType(HiveIconButton);
      expect(tester.getSize(buttonFinder), const Size(40, 40));

      final container = tester.widget<AnimatedContainer>(
        find.descendant(
          of: buttonFinder,
          matching: find.byType(AnimatedContainer),
        ),
      );
      final decoration = container.decoration! as ShapeDecoration;
      expect(decoration.shape, isA<CircleBorder>());
      expect(decoration.color, HiveColors.dark.accent);
    });

    testWidgets('disabled ignores taps', (tester) async {
      await tester.pumpWidget(
        hiveTestApp(
          child: const HiveIconButton(
            icon: HiveIcons.send,
            semanticLabel: 'Send',
            variant: HiveButtonVariant.primary,
            onPressed: null,
          ),
        ),
      );

      await tester.tap(find.byType(HiveIconButton));
      await tester.pump();

      expect(
        tester.widget<HiveIconButton>(find.byType(HiveIconButton)).onPressed,
        isNull,
      );
      expect(find.bySemanticsLabel('Send'), findsOneWidget);
    });

    testWidgets('loading shows spinner and blocks taps', (tester) async {
      var tapped = 0;
      await tester.pumpWidget(
        hiveTestApp(
          child: HiveIconButton(
            icon: HiveIcons.send,
            semanticLabel: 'Send',
            variant: HiveButtonVariant.primary,
            loading: true,
            onPressed: () => tapped++,
          ),
        ),
      );
      await tester.pump();

      final inButton = find.byType(HiveIconButton);
      expect(
        find.descendant(of: inButton, matching: find.byType(HiveIcon)),
        findsNothing,
      );
      expect(
        find.descendant(
          of: inButton,
          matching: find.byType(RotationTransition),
        ),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Send'), findsOneWidget);

      await tester.tap(inButton);
      await tester.pump();

      expect(tapped, 0);
    });

    testWidgets('stop state renders stop icon and fires onPressed', (
      tester,
    ) async {
      var tapped = 0;
      await tester.pumpWidget(
        hiveTestApp(
          child: HiveIconButton(
            icon: HiveIcons.stop,
            semanticLabel: 'Stop',
            variant: HiveButtonVariant.primary,
            onPressed: () => tapped++,
          ),
        ),
      );

      expect(find.bySemanticsLabel('Stop'), findsOneWidget);
      await tester.tap(find.byType(HiveIconButton));
      await tester.pump();

      expect(tapped, 1);
    });

    testWidgets('disabled reason shows tooltip and semantics hint', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          hiveTestApp(
            child: const HiveIconButton(
              icon: HiveIcons.send,
              semanticLabel: 'Send',
              variant: HiveButtonVariant.primary,
              onPressed: null,
              disabledReason: 'x',
            ),
          ),
        );

        final tooltip = tester.widget<Tooltip>(find.byType(Tooltip));
        expect(tooltip.message, 'x');
        expect(tester.getSemantics(find.bySemanticsLabel('Send')).hint, 'x');
      } finally {
        handle.dispose();
      }
    });

    test('exposes chat icons in HiveIcons.interface', () {
      expect(HiveIcons.interface['global'], HiveIcons.global);
      expect(HiveIcons.interface['model'], HiveIcons.model);
      expect(HiveIcons.interface['effort'], HiveIcons.effort);
      expect(
        HiveIcons.interface['worktreeExisting'],
        HiveIcons.worktreeExisting,
      );
      expect(HiveIcons.interface['send'], HiveIcons.send);
      expect(HiveIcons.interface['chat'], HiveIcons.chat);
      expect(HiveIcons.interface['contextUsage'], HiveIcons.contextUsage);
    });
  });
}
