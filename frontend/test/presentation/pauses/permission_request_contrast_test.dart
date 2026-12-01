import 'dart:ui' as ui show Color;

import 'package:design_system/design_system.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Color over(Color top, Color base) => ui.Color.alphaBlend(top, base);

  Color layer(HiveColors c, Color base, Color fg, Set<WidgetState> states) =>
      hiveStateLayer(base: base, foreground: fg, states: states, colors: c);

  void checkRatio(
    List<String> rows,
    String themeName,
    String id,
    String label,
    Color fg,
    Color bg,
    HiveContrastLevel level, {
    bool reportOnly = false,
  }) {
    final ratio = HiveContrast.ratio(fg, bg);
    final min = level == HiveContrastLevel.text ? 4.5 : 3.0;
    final pass = ratio >= min;
    rows.add(
      '| $themeName | $id | $label | ${ratio.toStringAsFixed(2)}:1 '
      '| ${min.toStringAsFixed(1)}:1 | '
      '${reportOnly ? 'report-only' : (pass ? 'PASS' : 'FAIL')} |',
    );
    if (!reportOnly) {
      expect(
        ratio,
        greaterThanOrEqualTo(min),
        reason: '$themeName $id ($label): ${ratio.toStringAsFixed(2)} < $min',
      );
    }
  }

  final reportRows = <String>[];

  for (final entry in <String, HiveColors>{
    'dark': HiveColors.dark,
    'light': HiveColors.light,
  }.entries) {
    final name = entry.key;
    final c = entry.value;

    group('permission request contrast ($name)', () {
      test('R1 header and tool title on card surface2', () {
        checkRatio(
          reportRows,
          name,
          'R1',
          'onSurface / surface2',
          c.onSurface,
          c.surface2,
          HiveContrastLevel.text,
        );
      });

      test('R2 tool kind, no-details and no-options text on surface2', () {
        checkRatio(
          reportRows,
          name,
          'R2',
          'onSurfaceMuted / surface2',
          c.onSurfaceMuted,
          c.surface2,
          HiveContrastLevel.text,
        );
      });

      test('R3 details code block text on surface1', () {
        checkRatio(
          reportRows,
          name,
          'R3',
          'onSurface / surface1',
          c.onSurface,
          c.surface1,
          HiveContrastLevel.text,
        );
      });

      test('R4 code block hairline borderSubtle on surface2 (report only)', () {
        checkRatio(
          reportRows,
          name,
          'R4',
          'borderSubtle / surface2',
          c.borderSubtle,
          c.surface2,
          HiveContrastLevel.ui,
          reportOnly: true,
        );
      });

      test('R5 tooltip text on surface3', () {
        checkRatio(
          reportRows,
          name,
          'R5',
          'onSurface / surface3',
          c.onSurface,
          c.surface3,
          HiveContrastLevel.text,
        );
      });

      test('R6 focus ring on card surface2', () {
        checkRatio(
          reportRows,
          name,
          'R6',
          'focusRing / surface2',
          c.focusRing,
          c.surface2,
          HiveContrastLevel.ui,
        );
      });

      test('R7 primary option button rest, hovered, disabled', () {
        final fg = HiveButtonVariant.primary.foreground(c);
        final restBg = HiveButtonVariant.primary.background(c);
        final hoverBg = layer(c, restBg, fg, const <WidgetState>{
          WidgetState.hovered,
        });
        final disabledBg = over(
          restBg.withValues(alpha: c.disabledOpacity),
          c.surface2,
        );
        final disabledFg = over(
          fg.withValues(alpha: c.disabledOpacity),
          disabledBg,
        );
        checkRatio(
          reportRows,
          name,
          'R7',
          'primary rest',
          fg,
          restBg,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'R7',
          'primary hovered',
          fg,
          hoverBg,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'R7',
          'primary disabled',
          disabledFg,
          disabledBg,
          HiveContrastLevel.text,
          reportOnly: true,
        );
      });

      test('R8 secondary option button rest, hovered, disabled', () {
        final fg = HiveButtonVariant.secondary.foreground(c);
        final restBg = HiveButtonVariant.secondary.background(c);
        final hoverBg = layer(c, restBg, fg, const <WidgetState>{
          WidgetState.hovered,
        });
        final disabledBg = over(
          restBg.withValues(alpha: c.disabledOpacity),
          c.surface2,
        );
        final disabledFg = over(
          fg.withValues(alpha: c.disabledOpacity),
          disabledBg,
        );
        checkRatio(
          reportRows,
          name,
          'R8',
          'secondary rest',
          fg,
          restBg,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'R8',
          'secondary hovered',
          fg,
          hoverBg,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'R8',
          'secondary disabled',
          disabledFg,
          disabledBg,
          HiveContrastLevel.text,
          reportOnly: true,
        );
      });

      test('R9 copy icon button glyph on surface1 rest and hovered', () {
        final fg = HiveButtonVariant.ghost.foreground(c);
        final restBg = over(HiveButtonVariant.ghost.background(c), c.surface1);
        final hoverBg = layer(c, restBg, fg, const <WidgetState>{
          WidgetState.hovered,
        });
        checkRatio(
          reportRows,
          name,
          'R9',
          'copy icon rest',
          fg,
          restBg,
          HiveContrastLevel.ui,
        );
        checkRatio(
          reportRows,
          name,
          'R9',
          'copy icon hovered',
          fg,
          hoverBg,
          HiveContrastLevel.ui,
        );
      });

      test('R10 busy spinner foreground over background', () {
        final primaryFg = HiveButtonVariant.primary.foreground(c);
        final primaryBg = HiveButtonVariant.primary.background(c);
        final secondaryFg = HiveButtonVariant.secondary.foreground(c);
        final secondaryBg = HiveButtonVariant.secondary.background(c);
        checkRatio(
          reportRows,
          name,
          'R10',
          'primary busy spinner',
          primaryFg,
          primaryBg,
          HiveContrastLevel.ui,
        );
        checkRatio(
          reportRows,
          name,
          'R10',
          'secondary busy spinner',
          secondaryFg,
          secondaryBg,
          HiveContrastLevel.ui,
        );
      });
    });
  }

  tearDownAll(() {
    reportRows.forEach(debugPrint);
  });
}
