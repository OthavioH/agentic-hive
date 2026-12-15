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

    group('ask_human contrast ($name)', () {
      test(
        'A1/A7 question text, suggestion label and field label on surface2',
        () {
          checkRatio(
            reportRows,
            name,
            'A1',
            'onSurface / surface2',
            c.onSurface,
            c.surface2,
            HiveContrastLevel.text,
          );
        },
      );

      test('A2 number label and waiting text on surface2', () {
        checkRatio(
          reportRows,
          name,
          'A2',
          'onSurfaceMuted / surface2',
          c.onSurfaceMuted,
          c.surface2,
          HiveContrastLevel.text,
        );
      });

      test('A3 suggestion hovered and pressed on surface2', () {
        final hoverBg = layer(c, c.surface2, c.onSurface, const <WidgetState>{
          WidgetState.hovered,
        });
        final pressBg = layer(c, c.surface2, c.onSurface, const <WidgetState>{
          WidgetState.pressed,
        });
        checkRatio(
          reportRows,
          name,
          'A3',
          'suggestion hovered',
          c.onSurface,
          hoverBg,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'A3',
          'suggestion pressed',
          c.onSurface,
          pressBg,
          HiveContrastLevel.text,
        );
      });

      test('A4 suggestion disabled / busy on surface2 (report only)', () {
        final disabledFg = over(
          c.onSurface.withValues(alpha: c.disabledOpacity),
          c.surface2,
        );
        checkRatio(
          reportRows,
          name,
          'A4',
          'suggestion disabled / busy',
          disabledFg,
          c.surface2,
          HiveContrastLevel.text,
          reportOnly: true,
        );
      });

      test('A5 focus ring on card surface2', () {
        checkRatio(
          reportRows,
          name,
          'A5',
          'focusRing / surface2',
          c.focusRing,
          c.surface2,
          HiveContrastLevel.ui,
        );
      });

      test('A6 answer field text and hint on surface3 rest and hovered', () {
        final hoverBg = layer(c, c.surface3, c.onSurface, const <WidgetState>{
          WidgetState.hovered,
        });
        checkRatio(
          reportRows,
          name,
          'A6',
          'onSurface / surface3',
          c.onSurface,
          c.surface3,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'A6',
          'onSurfaceMuted / surface3',
          c.onSurfaceMuted,
          c.surface3,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'A6',
          'onSurface / surface3 hovered',
          c.onSurface,
          hoverBg,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'A6',
          'onSurfaceMuted / surface3 hovered',
          c.onSurfaceMuted,
          hoverBg,
          HiveContrastLevel.text,
        );
      });

      test('A8 all-blank error and error border on surface2', () {
        checkRatio(
          reportRows,
          name,
          'A8',
          'danger / surface2',
          c.danger,
          c.surface2,
          HiveContrastLevel.text,
        );
      });

      test('A9 submit primary button rest, hovered, disabled / busy', () {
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
          'A9',
          'primary rest',
          fg,
          restBg,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'A9',
          'primary hovered',
          fg,
          hoverBg,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'A9',
          'primary disabled / busy',
          disabledFg,
          disabledBg,
          HiveContrastLevel.text,
          reportOnly: true,
        );
      });

      test('A10 hairline borderSubtle on surface2 (report only)', () {
        checkRatio(
          reportRows,
          name,
          'A10',
          'borderSubtle / surface2',
          c.borderSubtle,
          c.surface2,
          HiveContrastLevel.ui,
          reportOnly: true,
        );
      });
    });
  }

  tearDownAll(() {
    reportRows.forEach(debugPrint);
  });
}
