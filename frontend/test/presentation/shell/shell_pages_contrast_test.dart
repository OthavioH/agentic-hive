import 'dart:ui';

import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';

// Selected filter chips use the inverse pair covered by
// `design_system/test/tokens/hive_colors_contrast_test.dart` (`contrastPairs`).
// `borderSubtle` is the decorative hairline; `borderStrong` is the 3:1
// boundary.
void main() {
  for (final entry in <String, HiveColors>{
    'dark': HiveColors.dark,
    'light': HiveColors.light,
  }.entries) {
    final name = entry.key;
    final c = entry.value;

    group('shell pages contrast ($name)', () {
      for (final surface in <String, Color>{
        'background': c.background,
        'surface1': c.surface1,
        'surface2': c.surface2,
      }.entries) {
        test('onSurface on ${surface.key} meets AA (4.5)', () {
          final ratio = HiveContrast.ratio(c.onSurface, surface.value);
          expect(
            ratio,
            greaterThanOrEqualTo(4.5),
            reason:
                '$name onSurface/${surface.key}: ${ratio.toStringAsFixed(2)}',
          );
        });

        test('onSurfaceMuted on ${surface.key} meets AA (4.5)', () {
          final ratio = HiveContrast.ratio(c.onSurfaceMuted, surface.value);
          expect(
            ratio,
            greaterThanOrEqualTo(4.5),
            reason:
                '$name onSurfaceMuted/${surface.key}: '
                '${ratio.toStringAsFixed(2)}',
          );
        });
      }

      for (final surface in <String, Color>{
        'background': c.background,
        'surface1': c.surface1,
      }.entries) {
        test('focusRing on ${surface.key} meets UI AA (3.0)', () {
          final ratio = HiveContrast.ratio(c.focusRing, surface.value);
          expect(
            ratio,
            greaterThanOrEqualTo(3.0),
            reason:
                '$name focusRing/${surface.key}: ${ratio.toStringAsFixed(2)}',
          );
        });

        test('borderStrong on ${surface.key} meets UI AA (3.0)', () {
          final ratio = HiveContrast.ratio(c.borderStrong, surface.value);
          expect(
            ratio,
            greaterThanOrEqualTo(3.0),
            reason:
                '$name borderStrong/${surface.key}: '
                '${ratio.toStringAsFixed(2)}',
          );
        });
      }
    });
  }
}
