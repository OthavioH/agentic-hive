import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Disabled controls are exempt from WCAG 1.4.3.
// `_DiffLine` uses `colors.success` and `colors.danger` as marker bars on
// `surface1`, and `colors.onSurface` for diff text.
void main() {
  for (final entry in <String, HiveColors>{
    'dark': HiveColors.dark,
    'light': HiveColors.light,
  }.entries) {
    final name = entry.key;
    final c = entry.value;

    group('chat & tool-call contrast ($name)', () {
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

      test('onSurface on hovered surface1 meets AA (4.5)', () {
        final hoveredSurface = hiveStateLayer(
          base: c.surface1,
          foreground: c.onSurface,
          states: const <WidgetState>{WidgetState.hovered},
          colors: c,
        );
        final ratio = HiveContrast.ratio(c.onSurface, hoveredSurface);
        expect(
          ratio,
          greaterThanOrEqualTo(4.5),
          reason:
              '$name onSurface/hovered surface1: ${ratio.toStringAsFixed(2)}',
        );
      });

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

      for (final accent in <String, Color>{
        'success': c.success,
        'danger': c.danger,
      }.entries) {
        test('${accent.key} diff marker on surface1 meets UI AA (3.0)', () {
          final ratio = HiveContrast.ratio(accent.value, c.surface1);
          expect(
            ratio,
            greaterThanOrEqualTo(3.0),
            reason: '$name ${accent.key}/surface1: ${ratio.toStringAsFixed(2)}',
          );
        });
      }

      test('onSurface on surface3 meets AA (4.5)', () {
        final ratio = HiveContrast.ratio(c.onSurface, c.surface3);
        expect(
          ratio,
          greaterThanOrEqualTo(4.5),
          reason: '$name onSurface/surface3: ${ratio.toStringAsFixed(2)}',
        );
      });

      test('warning on surface2 meets UI AA (3.0)', () {
        final ratio = HiveContrast.ratio(c.warning, c.surface2);
        expect(
          ratio,
          greaterThanOrEqualTo(3.0),
          reason: '$name warning/surface2: ${ratio.toStringAsFixed(2)}',
        );
      });

      for (final state in <WidgetState>[
        WidgetState.hovered,
        WidgetState.pressed,
      ]) {
        test('onSurface on ${state.name} surface2 meets AA (4.5)', () {
          final layer = hiveStateLayer(
            base: c.surface2,
            foreground: c.onSurface,
            states: <WidgetState>{state},
            colors: c,
          );
          final ratio = HiveContrast.ratio(c.onSurface, layer);
          expect(
            ratio,
            greaterThanOrEqualTo(4.5),
            reason:
                '$name onSurface/${state.name} surface2: '
                '${ratio.toStringAsFixed(2)}',
          );
        });
      }

      test('secondary button foreground on background meets AA (4.5)', () {
        final fg = HiveButtonVariant.secondary.foreground(c);
        final bg = HiveButtonVariant.secondary.background(c);
        final ratio = HiveContrast.ratio(fg, bg);
        expect(
          ratio,
          greaterThanOrEqualTo(4.5),
          reason: '$name secondary fg/bg: ${ratio.toStringAsFixed(2)}',
        );
      });

      test('focusRing on surface2 meets UI AA (3.0)', () {
        final ratio = HiveContrast.ratio(c.focusRing, c.surface2);
        expect(
          ratio,
          greaterThanOrEqualTo(3.0),
          reason: '$name focusRing/surface2: ${ratio.toStringAsFixed(2)}',
        );
      });
    });
  }
}
