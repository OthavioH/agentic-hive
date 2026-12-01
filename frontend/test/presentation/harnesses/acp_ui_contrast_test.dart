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

    group('ACP UI contrast ($name)', () {
      test('A1 ACP badge foreground on badge background (text 4.5:1)', () {
        for (final tone in <HiveBadgeTone>[
          HiveBadgeTone.success,
          HiveBadgeTone.neutral,
          HiveBadgeTone.warning,
        ]) {
          checkRatio(
            reportRows,
            name,
            'A1',
            '${tone.name} badge fg / bg',
            tone.foreground(c),
            tone.background(c),
            HiveContrastLevel.text,
          );
        }
      });

      test('A2 ACP badge boundary on panel surface2 (UI 3.0:1)', () {
        for (final tone in <HiveBadgeTone>[
          HiveBadgeTone.success,
          HiveBadgeTone.neutral,
          HiveBadgeTone.warning,
        ]) {
          final boundary = tone.border ?? tone.background;
          checkRatio(
            reportRows,
            name,
            'A2',
            '${tone.name} badge boundary / surface2',
            boundary(c),
            c.surface2,
            HiveContrastLevel.ui,
          );
        }
      });

      test('A3 guidance text on panel surface2 (text 4.5:1)', () {
        checkRatio(
          reportRows,
          name,
          'A3',
          'onSurfaceMuted / surface2',
          c.onSurfaceMuted,
          c.surface2,
          HiveContrastLevel.text,
        );
      });

      test('A4 install command on surface1 and decorative hairline', () {
        checkRatio(
          reportRows,
          name,
          'A4',
          'onSurface / surface1',
          c.onSurface,
          c.surface1,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'A4',
          'borderSubtle / surface2',
          c.borderSubtle,
          c.surface2,
          HiveContrastLevel.ui,
          exemptionNote: 'decorative hairline',
        );
      });

      test('A5 code-block copy icon button states on surface1 (UI 3.0:1)', () {
        // HiveIconButton defaults to HiveButtonVariant.ghost.
        final fg = HiveButtonVariant.ghost.foreground(c);
        final base = over(HiveButtonVariant.ghost.background(c), c.surface1);
        for (final stateEntry in <String, Set<WidgetState>>{
          'default': <WidgetState>{},
          'hover': <WidgetState>{WidgetState.hovered},
          'pressed': <WidgetState>{WidgetState.pressed},
          'focus': <WidgetState>{WidgetState.focused},
        }.entries) {
          final bg = layer(c, base, fg, stateEntry.value);
          checkRatio(
            reportRows,
            name,
            'A5',
            'copy icon ${stateEntry.key} / surface1',
            fg,
            bg,
            HiveContrastLevel.ui,
          );
        }
      });

      test('A6 Antigravity warning banner on surface2', () {
        checkRatio(
          reportRows,
          name,
          'A6',
          'banner title onSurface / surface2',
          c.onSurface,
          c.surface2,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'A6',
          'banner message onSurfaceMuted / surface2',
          c.onSurfaceMuted,
          c.surface2,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'A6',
          'warning border / surface2',
          HiveFeedbackTone.warning.color(c),
          c.surface2,
          HiveContrastLevel.ui,
        );
        checkRatio(
          reportRows,
          name,
          'A6',
          'warning icon onColor / color',
          HiveFeedbackTone.warning.onColor(c),
          HiveFeedbackTone.warning.color(c),
          HiveContrastLevel.ui,
        );
      });

      test('A7 FAQ ghost button states on banner surface2 (text 4.5:1)', () {
        final fg = HiveButtonVariant.ghost.foreground(c);
        final base = over(HiveButtonVariant.ghost.background(c), c.surface2);
        for (final stateEntry in <String, Set<WidgetState>>{
          'default': <WidgetState>{},
          'hover': <WidgetState>{WidgetState.hovered},
          'pressed': <WidgetState>{WidgetState.pressed},
          'focus': <WidgetState>{WidgetState.focused},
        }.entries) {
          final bg = layer(c, base, fg, stateEntry.value);
          checkRatio(
            reportRows,
            name,
            'A7',
            'FAQ ghost ${stateEntry.key}',
            fg,
            bg,
            HiveContrastLevel.text,
          );
        }

        final disabledFg = over(
          c.onSurface.withValues(alpha: c.disabledOpacity),
          c.surface2,
        );
        checkRatio(
          reportRows,
          name,
          'A7',
          'FAQ ghost disabled / surface2',
          disabledFg,
          c.surface2,
          HiveContrastLevel.text,
          exemptionNote: 'exempt (disabled)',
        );
      });

      test('A8 focus ring against surface1 and surface2 (UI 3.0:1)', () {
        checkRatio(
          reportRows,
          name,
          'A8',
          'focusRing / surface1',
          c.focusRing,
          c.surface1,
          HiveContrastLevel.ui,
        );
        checkRatio(
          reportRows,
          name,
          'A8',
          'focusRing / surface2',
          c.focusRing,
          c.surface2,
          HiveContrastLevel.ui,
        );
      });
    });
  }

  tearDownAll(() {
    reportRows.forEach(debugPrint);
  });
}
