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
    String surfaceName,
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
      '| $themeName | $surfaceName | $id | $label '
      '| ${ratio.toStringAsFixed(2)}:1 | ${min.toStringAsFixed(1)}:1 | '
      '${reportOnly ? 'report-only' : (pass ? 'PASS' : 'FAIL')} |',
    );
    if (!reportOnly) {
      expect(
        ratio,
        greaterThanOrEqualTo(min),
        reason:
            '$themeName $surfaceName $id ($label): '
            '${ratio.toStringAsFixed(2)} < $min',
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
    final surfaces = <String, Color>{
      'surface1': c.surface1,
      'surface2': c.surface2,
    };

    group('model effort picker contrast ($name)', () {
      for (final s in surfaces.entries) {
        final sName = s.key;
        final panel = s.value;

        test('P1 info message onSurfaceMuted on $sName', () {
          checkRatio(
            reportRows,
            name,
            sName,
            'P1',
            'info message onSurfaceMuted / $sName',
            c.onSurfaceMuted,
            panel,
            HiveContrastLevel.text,
          );
        });

        test('P2 not-offered errorText and glyph danger on $sName', () {
          checkRatio(
            reportRows,
            name,
            sName,
            'P2',
            'errorText danger / $sName',
            c.danger,
            panel,
            HiveContrastLevel.text,
          );
          checkRatio(
            reportRows,
            name,
            sName,
            'P2',
            'warning glyph danger / $sName',
            c.danger,
            panel,
            HiveContrastLevel.ui,
          );
        });

        test('P4 busy status text and spinner onSurfaceMuted on $sName', () {
          checkRatio(
            reportRows,
            name,
            sName,
            'P4',
            'busy text onSurfaceMuted / $sName',
            c.onSurfaceMuted,
            panel,
            HiveContrastLevel.text,
          );
          checkRatio(
            reportRows,
            name,
            sName,
            'P4',
            'busy spinner onSurfaceMuted / $sName',
            c.onSurfaceMuted,
            panel,
            HiveContrastLevel.ui,
          );
        });

        test(
          'P5 disabled select value over surface3 on $sName (report-only)',
          () {
            final disabledFg = over(
              c.onSurface.withValues(alpha: c.disabledOpacity),
              c.surface3,
            );
            checkRatio(
              reportRows,
              name,
              sName,
              'P5',
              'disabled value / surface3 ($sName)',
              disabledFg,
              c.surface3,
              HiveContrastLevel.ui,
              reportOnly: true,
            );
          },
        );

        test('P6 disabled and enabled refresh icon on $sName', () {
          final disabledIcon = over(
            c.onSurface.withValues(alpha: c.disabledOpacity),
            panel,
          );
          checkRatio(
            reportRows,
            name,
            sName,
            'P6',
            'disabled refresh icon / $sName',
            disabledIcon,
            panel,
            HiveContrastLevel.ui,
            reportOnly: true,
          );
          checkRatio(
            reportRows,
            name,
            sName,
            'P6',
            'enabled refresh icon onSurface / $sName',
            c.onSurface,
            panel,
            HiveContrastLevel.ui,
          );
        });

        test('P7 effort helperText onSurfaceMuted on $sName', () {
          checkRatio(
            reportRows,
            name,
            sName,
            'P7',
            'effort helperText onSurfaceMuted / $sName',
            c.onSurfaceMuted,
            panel,
            HiveContrastLevel.text,
          );
        });
      }

      test('P3 not-offered menu option label on surface2 rest/hover/focus', () {
        final hoverBg = layer(c, c.surface2, c.onSurface, const <WidgetState>{
          WidgetState.hovered,
        });
        final focusBg = layer(c, c.surface2, c.onSurface, const <WidgetState>{
          WidgetState.focused,
          WidgetState.hovered,
        });
        checkRatio(
          reportRows,
          name,
          'surface2',
          'P3',
          'not-offered option rest',
          c.onSurface,
          c.surface2,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'surface2',
          'P3',
          'not-offered option hover',
          c.onSurface,
          hoverBg,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'surface2',
          'P3',
          'not-offered option focus',
          c.onSurface,
          focusBg,
          HiveContrastLevel.text,
        );
      });
    });
  }

  tearDownAll(() {
    reportRows.forEach(debugPrint);
  });
}
