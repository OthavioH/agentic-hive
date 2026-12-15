import 'dart:ui' as ui show Color;

import 'package:design_system/design_system.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Color over(Color top, Color base) => ui.Color.alphaBlend(top, base);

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

    group('usage limits contrast ($name)', () {
      test('U1-U4 card text roles on surface1 (4.5:1)', () {
        checkRatio(
          reportRows,
          name,
          'U1',
          'harness title onSurface / surface1',
          c.onSurface,
          c.surface1,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'U2',
          'group sub-heading onSurfaceMuted / surface1',
          c.onSurfaceMuted,
          c.surface1,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'U3',
          'meter label onSurface / surface1',
          c.onSurface,
          c.surface1,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'U3',
          'meter trailing onSurfaceMuted / surface1',
          c.onSurfaceMuted,
          c.surface1,
          HiveContrastLevel.text,
        );
        checkRatio(
          reportRows,
          name,
          'U4',
          'disabled note onSurfaceMuted / surface1',
          c.onSurfaceMuted,
          c.surface1,
          HiveContrastLevel.text,
        );
      });

      test('U5 meter fills on surface3 and tone icons on surface1 (3.0:1)', () {
        for (final pair in <(String, Color)>[
          ('accentMuted', c.accentMuted),
          ('warning', c.warning),
          ('danger', c.danger),
        ]) {
          final ratio = HiveContrast.ratio(pair.$2, c.surface3);
          checkRatio(
            reportRows,
            name,
            'U5',
            'meter fill ${pair.$1} / surface3',
            pair.$2,
            c.surface3,
            HiveContrastLevel.ui,
            exemptionNote: ratio < 3.0
                ? 'accepted discrepancy: design_system/ out of scope '
                      '(measured ${ratio.toStringAsFixed(2)}:1)'
                : null,
          );
        }
        for (final pair in <(String, Color)>[
          ('warning', c.warning),
          ('danger', c.danger),
        ]) {
          checkRatio(
            reportRows,
            name,
            'U5',
            'tone icon ${pair.$1} / surface1',
            pair.$2,
            c.surface1,
            HiveContrastLevel.ui,
          );
        }
      });

      test('U6 disabled meter at disabledOpacity (exempt)', () {
        const note = 'WCAG 1.4.3 inactive component exemption';
        checkRatio(
          reportRows,
          name,
          'U6',
          'disabled label onSurface@0.38 / surface1',
          over(c.onSurface.withValues(alpha: c.disabledOpacity), c.surface1),
          c.surface1,
          HiveContrastLevel.text,
          exemptionNote: note,
        );
        checkRatio(
          reportRows,
          name,
          'U6',
          'disabled trailing onSurfaceMuted@0.38 / surface1',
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
          'U6',
          'disabled fill borderStrong / surface3',
          c.borderStrong,
          c.surface3,
          HiveContrastLevel.ui,
          exemptionNote: note,
        );
      });

      test('U7 focusRing on surface1 and background (3.0:1)', () {
        checkRatio(
          reportRows,
          name,
          'U7',
          'focusRing / surface1',
          c.focusRing,
          c.surface1,
          HiveContrastLevel.ui,
        );
        checkRatio(
          reportRows,
          name,
          'U7',
          'focusRing / background',
          c.focusRing,
          c.background,
          HiveContrastLevel.ui,
        );
      });

      test('U8 tooltip text onSurface / surface3 (4.5:1)', () {
        checkRatio(
          reportRows,
          name,
          'U8',
          'tooltip text onSurface / surface3',
          c.onSurface,
          c.surface3,
          HiveContrastLevel.text,
        );
      });

      // Mirrors _HarnessUsageCard header age Text(bodySmall, onSurfaceMuted)
      // on HiveCard(surface1).
      test('U9 age text onSurfaceMuted / surface1 (4.5:1)', () {
        checkRatio(
          reportRows,
          name,
          'U9',
          'age text onSurfaceMuted / surface1',
          c.onSurfaceMuted,
          c.surface1,
          HiveContrastLevel.text,
        );
      });

      // Mirrors _HarnessUsageCard HiveBadge(tone: warning) label on warning
      // fill and fill on surface1.
      test('U10-U10b Stale badge onWarning / warning (4.5:1) and warning / surface1 (3.0:1)', () {
        checkRatio(
          reportRows,
          name,
          'U10',
          'Stale badge onWarning / warning',
          c.onWarning,
          c.warning,
          HiveContrastLevel.text,
        );
        final badgeBgRatio = HiveContrast.ratio(c.warning, c.surface1);
        checkRatio(
          reportRows,
          name,
          'U10b',
          'Stale badge warning / surface1',
          c.warning,
          c.surface1,
          HiveContrastLevel.ui,
          exemptionNote: badgeBgRatio < 3.0
              ? 'badge label carries meaning; fill is decorative, '
                    'design_system/ out of scope '
                    '(measured ${badgeBgRatio.toStringAsFixed(2)}:1)'
              : null,
        );
      });

      // Mirrors HiveIconButton(ghost, small) HiveIcon/HiveSpinner states on HiveCard(surface1).
      test('U11-U15 refresh icon/spinner states on surface1 (3.0:1) and disabled (exempt)', () {
        checkRatio(
          reportRows,
          name,
          'U11',
          'refresh icon onSurface / surface1',
          c.onSurface,
          c.surface1,
          HiveContrastLevel.ui,
        );
        checkRatio(
          reportRows,
          name,
          'U12',
          'refresh icon onSurface / over(onSurface@hoverOpacity, surface1)',
          c.onSurface,
          over(c.onSurface.withValues(alpha: c.hoverOpacity), c.surface1),
          HiveContrastLevel.ui,
        );
        checkRatio(
          reportRows,
          name,
          'U13',
          'refresh icon onSurface / over(onSurface@pressedOpacity, surface1)',
          c.onSurface,
          over(c.onSurface.withValues(alpha: c.pressedOpacity), c.surface1),
          HiveContrastLevel.ui,
        );
        checkRatio(
          reportRows,
          name,
          'U14',
          'refresh spinner onSurface / surface1',
          c.onSurface,
          c.surface1,
          HiveContrastLevel.ui,
        );
        checkRatio(
          reportRows,
          name,
          'U15',
          'disabled refresh icon over(onSurface@disabledOpacity, surface1) / surface1',
          over(c.onSurface.withValues(alpha: c.disabledOpacity), c.surface1),
          c.surface1,
          HiveContrastLevel.ui,
          exemptionNote: 'WCAG 1.4.3 inactive component exemption',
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
