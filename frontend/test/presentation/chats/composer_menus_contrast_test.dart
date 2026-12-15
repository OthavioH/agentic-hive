import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Disabled controls are exempt from WCAG 1.4.3.
void main() {
  for (final entry in <String, HiveColors>{
    'dark': HiveColors.dark,
    'light': HiveColors.light,
  }.entries) {
    final name = entry.key;
    final c = entry.value;

    group('composer & menus contrast ($name)', () {
      for (final surface in <String, Color>{
        'surface2': c.surface2,
        'surface3': c.surface3,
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

      for (final state in <String, Set<WidgetState>>{
        'hovered': const <WidgetState>{WidgetState.hovered},
        'pressed': const <WidgetState>{WidgetState.pressed},
      }.entries) {
        test('onSurface on ${state.key} surface2 meets AA (4.5)', () {
          final layered = hiveStateLayer(
            base: c.surface2,
            foreground: c.onSurface,
            states: state.value,
            colors: c,
          );
          final ratio = HiveContrast.ratio(c.onSurface, layered);
          expect(
            ratio,
            greaterThanOrEqualTo(4.5),
            reason:
                '$name onSurface/${state.key} surface2: '
                '${ratio.toStringAsFixed(2)}',
          );
        });
      }

      for (final surface in <String, Color>{
        'background': c.background,
        'surface1': c.surface1,
        'surface2': c.surface2,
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
      }

      test(
        'Send/Stop primary HiveIconButton icon on fill meets UI AA (3.0)',
        () {
          final fg = HiveButtonVariant.primary.foreground(c);
          final bg = HiveButtonVariant.primary.background(c);
          final ratio = HiveContrast.ratio(fg, bg);
          expect(
            ratio,
            greaterThanOrEqualTo(3.0),
            reason: '$name primary button fg/bg: ${ratio.toStringAsFixed(2)}',
          );
        },
      );
    });
  }
}
