import 'dart:ui' show Tristate;

import 'package:design_system/design_system.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/hive_test_harness.dart';

const String _longLabel =
    'Keep the legacy question and options shape as a single-question call so '
    'existing prompts and skills keep working without changes, and reject any '
    'call that sends both shapes at the same time.';

ShapeDecoration _decoration(WidgetTester tester) {
  final container = tester.widget<AnimatedContainer>(
    find
        .descendant(
          of: find.byType(HiveSuggestionButton),
          matching: find.byType(AnimatedContainer),
        )
        .first,
  );
  return container.decoration! as ShapeDecoration;
}

void main() {
  group('HiveSuggestionButton', () {
    testWidgets('long label wraps over multiple lines without ellipsis', (
      tester,
    ) async {
      await tester.pumpWidget(
        hiveTestApp(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                width: 240,
                child: HiveSuggestionButton(label: 'Short', onPressed: () {}),
              ),
              SizedBox(
                width: 240,
                child: HiveSuggestionButton(
                  label: _longLabel,
                  onPressed: () {},
                ),
              ),
            ],
          ),
        ),
      );

      final longText = tester.widget<Text>(find.text(_longLabel));
      expect(longText.maxLines, isNull);
      expect(longText.overflow, isNot(TextOverflow.ellipsis));

      final shortParagraph = tester.renderObject<RenderParagraph>(
        find.text('Short'),
      );
      final longParagraph = tester.renderObject<RenderParagraph>(
        find.text(_longLabel),
      );
      expect(longParagraph.didExceedMaxLines, isFalse);
      expect(
        longParagraph.size.height,
        greaterThan(shortParagraph.size.height * 2),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('long label wraps without clipping at 200% text scale', (
      tester,
    ) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: hiveTestApp(
            child: Center(
              child: SizedBox(
                width: 240,
                child: HiveSuggestionButton(
                  label: _longLabel,
                  onPressed: () {},
                ),
              ),
            ),
          ),
        ),
      );

      final paragraph = tester.renderObject<RenderParagraph>(
        find.text(_longLabel),
      );
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(tester.takeException(), isNull);

      final buttonRect = tester.getRect(find.byType(HiveSuggestionButton));
      final textRect = tester.getRect(find.text(_longLabel));
      expect(textRect.bottom, lessThanOrEqualTo(buttonRect.bottom));
      expect(textRect.top, greaterThanOrEqualTo(buttonRect.top));
    });

    testWidgets('exposes button semantics with full label and optional hint', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        hiveTestApp(
          child: HiveSuggestionButton(
            label: _longLabel,
            semanticHint: 'Fill answer for question 1',
            onPressed: () {},
          ),
        ),
      );

      final data = tester
          .getSemantics(find.bySemanticsLabel(_longLabel))
          .getSemanticsData();
      expect(data.label, _longLabel);
      expect(data.hint, 'Fill answer for question 1');
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.flagsCollection.isEnabled, Tristate.isTrue);
      expect(data.flagsCollection.isSelected, Tristate.none);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      handle.dispose();
    });

    testWidgets('null onPressed disables the button and ignores taps', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var enabledCalls = 0;
      await tester.pumpWidget(
        hiveTestApp(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              HiveSuggestionButton(
                label: 'Enabled',
                onPressed: () => enabledCalls++,
              ),
              const HiveSuggestionButton(label: 'Disabled', onPressed: null),
            ],
          ),
        ),
      );

      await tester.tap(find.text('Enabled'));
      await tester.tap(find.text('Disabled'), warnIfMissed: false);
      await tester.pump();

      expect(enabledCalls, 1);

      final opacity = tester.widget<Opacity>(
        find
            .descendant(
              of: find.widgetWithText(HiveSuggestionButton, 'Disabled'),
              matching: find.byType(Opacity),
            )
            .first,
      );
      expect(opacity.opacity, HiveColors.dark.disabledOpacity);

      final data = tester
          .getSemantics(find.bySemanticsLabel('Disabled'))
          .getSemanticsData();
      expect(data.flagsCollection.isEnabled, Tristate.isFalse);
      expect(data.hasAction(SemanticsAction.tap), isFalse);
      handle.dispose();
    });

    testWidgets('tap, Enter and Space activate onPressed', (tester) async {
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);
      var calls = 0;
      await tester.pumpWidget(
        hiveTestApp(
          child: HiveSuggestionButton(
            label: 'Yes, ship it',
            focusNode: focusNode,
            onPressed: () => calls++,
          ),
        ),
      );

      await tester.tap(find.byType(HiveSuggestionButton));
      await tester.pump();
      expect(calls, 1);

      focusNode.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();

      expect(calls, 3);
    });

    testWidgets('uses semantic tokens for surface, hover and focus ring', (
      tester,
    ) async {
      final controller = WidgetStatesController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        hiveTestApp(
          child: HiveSuggestionButton(
            label: 'Token check',
            statesController: controller,
            onPressed: () {},
          ),
        ),
      );

      final defaultDecoration = _decoration(tester);
      expect(defaultDecoration.color, HiveColors.dark.surface2);
      final shape = defaultDecoration.shape as RoundedRectangleBorder;
      expect(shape.side.color, HiveColors.dark.borderSubtle);
      expect(
        shape.borderRadius,
        BorderRadius.circular(HiveRadii.standard.radiusCard),
      );
      final text = tester.widget<Text>(find.text('Token check'));
      expect(text.style?.color, HiveColors.dark.onSurface);

      controller
        ..update(WidgetState.hovered, true)
        ..update(WidgetState.focused, true);
      await tester.pumpAndSettle();

      final expectedHoverColor = Color.alphaBlend(
        HiveColors.dark.onSurface.withValues(
          alpha: HiveColors.dark.hoverOpacity,
        ),
        HiveColors.dark.surface2,
      );
      expect(_decoration(tester).color, expectedHoverColor);
      expect(
        tester.widget<HiveFocusRing>(find.byType(HiveFocusRing)).focused,
        isTrue,
      );
    });
  });
}
