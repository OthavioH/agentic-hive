import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('HiveSyntaxColors WCAG AA contrast', () {
    for (final entry in <String, HiveColors>{
      'dark': HiveColors.dark,
      'light': HiveColors.light,
    }.entries) {
      for (final pair in HiveSyntaxColors.from(entry.value).contrastPairs) {
        test('${entry.key}: ${pair.foregroundRole} on code surface', () {
          expect(
            pair.ratio,
            greaterThanOrEqualTo(pair.level.minimumRatio),
            reason: '${pair.ratio.toStringAsFixed(2)}:1',
          );
        });
      }
    }

    test('the innermost known scope picks the color', () {
      final syntax = HiveSyntaxColors.from(HiveColors.dark);
      expect(
        syntax.colorFor(<String>['string', 'string.escape']),
        syntax.string,
      );
      expect(
        syntax.colorFor(<String>['string', 'interpolation']),
        syntax.string,
      );
      expect(syntax.colorFor(<String>['keyword']), syntax.keyword);
      expect(syntax.colorFor(const <String>[]), syntax.plain);
      expect(syntax.colorFor(<String>['punctuation']), syntax.plain);
    });
  });
}
