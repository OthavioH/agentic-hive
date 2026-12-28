import 'package:design_system/src/tokens/hive_colors.dart';
import 'package:design_system/src/tokens/hive_terminal_colors.dart';
import 'package:material_ui/material_ui.dart';

/// The syntax colors of highlighted code, derived from a [HiveColors]
/// palette and the [HiveTerminalColors] hues for the same brightness.
///
/// Each token scope of a highlighter falls into one of seven groups: plain
/// text, comment, keyword, string, number, type and function. Every group
/// reaches 4.5:1 on the code surface (`surface2`) in both themes. See
/// [contrastPairs].
@immutable
class HiveSyntaxColors {
  /// Creates a palette. Prefer [HiveSyntaxColors.from].
  const new({
    required this.surface,
    required this.plain,
    required this.comment,
    required this.keyword,
    required this.string,
    required this.number,
    required this.type,
    required this.function,
  });

  /// Derives the syntax palette from the app palette [colors].
  factory from(HiveColors colors) {
    final terminal = HiveTerminalColors.from(colors);
    final light = colors.brightness == Brightness.light;
    return HiveSyntaxColors(
      surface: colors.surface2,
      plain: colors.onSurface,
      comment: colors.onSurfaceMuted,
      keyword: terminal.magenta,
      // Light `success` and `warning` miss 4.5:1 on `surface2`; the darker
      // terminal steps pass.
      string: light ? terminal.brightGreen : colors.success,
      number: light ? terminal.brightYellow : colors.warning,
      type: colors.info,
      function: terminal.cyan,
    );
  }

  /// Code surface the colors are held against (`surface2`).
  final Color surface;

  /// Text without a scope, and punctuation (`onSurface`).
  final Color plain;

  /// Comments (`onSurfaceMuted`).
  final Color comment;

  /// Keywords, literals, tags and operators.
  final Color keyword;

  /// Strings and regular expressions (`success`, darker in light).
  final Color string;

  /// Numbers (`warning`, darker in light).
  final Color number;

  /// Types, attributes and properties (`info`).
  final Color type;

  /// Function names and calls.
  final Color function;

  // Roots of the highlighter's scope names, which are dotted: `string.escape`.
  static const Map<String, int> _groupByRoot = <String, int>{
    'comment': 1,
    'keyword': 2,
    'literal': 2,
    'tag': 2,
    'operator': 2,
    'string': 3,
    'regexp': 3,
    'number': 4,
    'type': 5,
    'attribute': 5,
    'property': 5,
    'function': 6,
  };

  /// The color of a token whose [scopes] run from the outermost to the
  /// innermost; the innermost known scope wins, else [plain].
  Color colorFor(List<String> scopes) {
    final palette = <Color>[
      plain,
      comment,
      keyword,
      string,
      number,
      type,
      function,
    ];
    for (final scope in scopes.reversed) {
      final group = _groupByRoot[scope.split('.').first];
      if (group != null) {
        return palette[group];
      }
    }
    return plain;
  }

  /// Every syntax color on the code [surface], held to WCAG AA text contrast.
  List<HiveContrastPair> get contrastPairs => <HiveContrastPair>[
    for (final entry in <String, Color>{
      'plain': plain,
      'comment': comment,
      'keyword': keyword,
      'string': string,
      'number': number,
      'type': type,
      'function': function,
    }.entries)
      HiveContrastPair(
        foregroundRole: entry.key,
        backgroundRole: 'surface',
        foreground: entry.value,
        background: surface,
        level: HiveContrastLevel.text,
      ),
  ];
}
