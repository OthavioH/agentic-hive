import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('WCAG AA contrast', () {
    for (final entry in <String, HiveColors>{
      'dark': HiveColors.dark,
      'light': HiveColors.light,
    }.entries) {
      group('${entry.key} palette', () {
        for (final pair in entry.value.contrastPairs) {
          test('${pair.foregroundRole} on ${pair.backgroundRole} '
              '(${pair.level.name} >= ${pair.level.minimumRatio}:1)', () {
            expect(
              pair.ratio,
              greaterThanOrEqualTo(pair.level.minimumRatio),
              reason:
                  '${entry.key}: ${pair.foregroundRole} on '
                  '${pair.backgroundRole} is '
                  '${pair.ratio.toStringAsFixed(2)}:1, '
                  'expected >= ${pair.level.minimumRatio}:1',
            );
            expect(pair.passes, isTrue);
          });
        }

        test(
          'covers inverse pair, feedback tones, borderStrong on every surface',
          () {
            final pairs = entry.value.contrastPairs;
            expect(
              pairs.any(
                (p) =>
                    p.foregroundRole == 'background' &&
                    p.backgroundRole == 'onSurface' &&
                    p.level == HiveContrastLevel.text,
              ),
              isTrue,
            );
            for (final role in <String>[
              'success',
              'warning',
              'danger',
              'info',
              'borderStrong',
            ]) {
              for (final surface in entry.value.surfaces.keys) {
                expect(
                  pairs.any(
                    (p) =>
                        p.foregroundRole == role &&
                        p.backgroundRole == surface &&
                        p.level == HiveContrastLevel.ui,
                  ),
                  isTrue,
                  reason: '$role on $surface is not tested',
                );
              }
            }
          },
        );

        test('covers pairs used by transcript chat blocks', () {
          final pairs = entry.value.contrastPairs;
          for (final surface in <String>['surface1', 'surface2']) {
            for (final role in <String>['onSurface', 'onSurfaceMuted']) {
              expect(
                pairs.any(
                  (p) =>
                      p.foregroundRole == role &&
                      p.backgroundRole == surface &&
                      p.level == HiveContrastLevel.text &&
                      p.passes,
                ),
                isTrue,
                reason: '$role on $surface (text) is not covered or fails',
              );
            }
            for (final role in <String>['success', 'danger', 'statusRunning']) {
              expect(
                pairs.any(
                  (p) =>
                      p.foregroundRole == role &&
                      p.backgroundRole == surface &&
                      p.level == HiveContrastLevel.ui &&
                      p.passes,
                ),
                isTrue,
                reason: '$role on $surface (ui) is not covered or fails',
              );
            }
          }
        });

        test(
          'round accent icon button foreground meets 4.5:1 in rest, hover and '
          'pressed',
          () {
            final c = entry.value;
            for (final states in <Set<WidgetState>>[
              <WidgetState>{},
              <WidgetState>{WidgetState.hovered},
              <WidgetState>{WidgetState.pressed},
            ]) {
              final bg = hiveStateLayer(
                base: c.accent,
                foreground: c.onAccent,
                states: states,
                colors: c,
              );
              final ratio = HiveContrast.ratio(c.onAccent, bg);
              expect(
                ratio,
                greaterThanOrEqualTo(HiveContrastLevel.text.minimumRatio),
                reason:
                    '${entry.key} onAccent on accent ($states) is '
                    '${ratio.toStringAsFixed(2)}:1',
              );
            }
          },
        );
      });
    }
  });
}
