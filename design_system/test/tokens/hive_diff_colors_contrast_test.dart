import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('HiveDiffColors WCAG AA contrast', () {
    for (final entry in <String, HiveColors>{
      'dark': HiveColors.dark,
      'light': HiveColors.light,
    }.entries) {
      for (final pair in HiveDiffColors.from(entry.value).contrastPairs) {
        test(
          '${entry.key}: ${pair.foregroundRole} on ${pair.backgroundRole}',
          () {
            expect(
              pair.ratio,
              greaterThanOrEqualTo(pair.level.minimumRatio),
              reason: '${pair.ratio.toStringAsFixed(2)}:1',
            );
          },
        );
      }
    }
  });
}
