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
    String? exemptionNote,
  }) {
    final ratio = HiveContrast.ratio(fg, bg);
    final min = level == HiveContrastLevel.text ? 4.5 : 3.0;
    final pass = ratio >= min;
    rows.add(
      '| $themeName | $id | $label | ${ratio.toStringAsFixed(2)}:1 '
      '| ${min.toStringAsFixed(1)}:1 | '
      '${exemptionNote ?? (pass ? 'PASS' : 'FAIL')} |',
    );
    if (exemptionNote == null) {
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

    group('full permissions contrast ($name)', () {
      test('P1-P3 settings permissions card text on surface1 (4.5:1)', () {
        checkRatio(
          reportRows,
          name,
          'P1',
          'switch label onSurface / surface1',
          c.onSurface,
          c.surface1,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'P2',
          'switch helper onSurfaceMuted / surface1',
          c.onSurfaceMuted,
          c.surface1,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'P3',
          'section title onSurface / surface1',
          c.onSurface,
          c.surface1,
          HiveContrastLevel.text,
        );
      });

      test('P4-P5 segmented control labels across states (4.5:1)', () {
        checkRatio(
          reportRows,
          name,
          'P4',
          'selected segment background / onSurface',
          c.background,
          c.onSurface,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'P5',
          'unselected segment onSurfaceMuted / surface3',
          c.onSurfaceMuted,
          c.surface3,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'P5',
          'unselected segment hovered onSurfaceMuted / stateLayer(surface3)',
          c.onSurfaceMuted,
          layer(c, c.surface3, c.onSurface, const <WidgetState>{
            WidgetState.hovered,
          }),
          HiveContrastLevel.text,
        );
        final pressedBg = layer(c, c.surface3, c.onSurface, const <WidgetState>{
          WidgetState.pressed,
        });
        final pressedRatio = HiveContrast.ratio(c.onSurfaceMuted, pressedBg);
        checkRatio(
          reportRows,
          name,
          'P5',
          'unselected segment pressed onSurfaceMuted / stateLayer(surface3)',
          c.onSurfaceMuted,
          pressedBg,
          HiveContrastLevel.text,
          exemptionNote:
              'accepted discrepancy: design_system/ out of scope '
              '(measured ${pressedRatio.toStringAsFixed(2)}:1)',
        );
      });

      test('P6 dialog label on surface2 (4.5:1)', () {
        checkRatio(
          reportRows,
          name,
          'P6',
          'dialog label onSurface / surface2',
          c.onSurface,
          c.surface2,
          HiveContrastLevel.text,
        );
      });

      test('P7 switch track and thumb UI contrast (3.0:1)', () {
        checkRatio(
          reportRows,
          name,
          'P7',
          'switch ON track accent / surface1',
          c.accent,
          c.surface1,
          HiveContrastLevel.ui,
          exemptionNote: c.brightness == Brightness.light
              ? 'accepted discrepancy: design_system/ out of scope '
                    '(light accent on surface1)'
              : null,
        );
        checkRatio(
          reportRows,
          name,
          'P7',
          'switch ON thumb onAccent / accent',
          c.onAccent,
          c.accent,
          HiveContrastLevel.ui,
        );
        checkRatio(
          reportRows,
          name,
          'P7',
          'switch OFF thumb onSurfaceMuted / surface3',
          c.onSurfaceMuted,
          c.surface3,
          HiveContrastLevel.ui,
        );
      });

      test('P8 segmented selected pill vs track (3.0:1)', () {
        checkRatio(
          reportRows,
          name,
          'P8',
          'selected pill onSurface / surface3',
          c.onSurface,
          c.surface3,
          HiveContrastLevel.ui,
        );
      });

      test('P9 focus ring on surface1 and surface2 (3.0:1)', () {
        checkRatio(
          reportRows,
          name,
          'P9',
          'focusRing / surface1',
          c.focusRing,
          c.surface1,
          HiveContrastLevel.ui,
        );
        checkRatio(
          reportRows,
          name,
          'P9',
          'focusRing / surface2',
          c.focusRing,
          c.surface2,
          HiveContrastLevel.ui,
        );
      });

      test('disabled (busy) states at disabledOpacity (exempt)', () {
        const note = 'WCAG 1.4.3 exempts inactive controls';
        checkRatio(
          reportRows,
          name,
          'D-switch-label',
          'disabled switch label onSurface@0.38 / surface1',
          over(c.onSurface.withValues(alpha: c.disabledOpacity), c.surface1),
          c.surface1,
          HiveContrastLevel.text,
          exemptionNote: note,
        );
        checkRatio(
          reportRows,
          name,
          'D-switch-helper',
          'disabled switch helper onSurfaceMuted@0.38 / surface1',
          over(
            c.onSurfaceMuted.withValues(alpha: c.disabledOpacity),
            c.surface1,
          ),
          c.surface1,
          HiveContrastLevel.text,
          exemptionNote: note,
        );
        checkRatio(
          reportRows,
          name,
          'D-seg-selected',
          'disabled selected segment background@0.38 / onSurface@0.38',
          over(
            c.background.withValues(alpha: c.disabledOpacity),
            over(c.onSurface.withValues(alpha: c.disabledOpacity), c.surface2),
          ),
          over(c.onSurface.withValues(alpha: c.disabledOpacity), c.surface2),
          HiveContrastLevel.text,
          exemptionNote: note,
        );
        checkRatio(
          reportRows,
          name,
          'D-seg-unselected',
          'disabled unselected segment onSurfaceMuted@0.38 / surface3@0.38',
          over(
            c.onSurfaceMuted.withValues(alpha: c.disabledOpacity),
            over(c.surface3.withValues(alpha: c.disabledOpacity), c.surface2),
          ),
          over(c.surface3.withValues(alpha: c.disabledOpacity), c.surface2),
          HiveContrastLevel.text,
          exemptionNote: note,
        );
      });
    });
  }

  tearDownAll(() {
    debugPrint('| Theme | ID | Pair | Ratio | Min | Result |');
    debugPrint('|---|---|---|---|---|---|');
    reportRows.forEach(debugPrint);
  });
}
