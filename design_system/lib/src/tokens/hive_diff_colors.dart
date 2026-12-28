import 'package:design_system/src/tokens/hive_colors.dart';
import 'package:design_system/src/tokens/hive_syntax_colors.dart';
import 'package:design_system/src/tokens/hive_terminal_colors.dart';
import 'package:design_system/src/tokens/hive_tokens_context.dart';
import 'package:material_ui/material_ui.dart';

/// Colors used by `HiveDiffView` and edited-file rows, derived from
/// [HiveColors], [HiveTerminalColors], and [HiveSyntaxColors].
///
/// Every text role and syntax token placed over the diff surfaces and word
/// highlights reaches WCAG AA text contrast (4.5:1) in both themes. See
/// [contrastPairs].
@immutable
class HiveDiffColors {
  /// Creates a palette. Prefer [HiveDiffColors.from].
  const new({
    required this.surface,
    required this.hunkSurface,
    required this.addedMarker,
    required this.removedMarker,
    required this.addedText,
    required this.removedText,
    required this.addedLineBackground,
    required this.addedWordBackground,
    required this.removedLineBackground,
    required this.removedWordBackground,
    required this.syntax,
    required this.hunkText,
  });

  /// Derives the diff palette from [colors].
  factory from(HiveColors colors) {
    final light = colors.brightness == Brightness.light;
    final terminal = HiveTerminalColors.from(colors);
    final baseSyntax = HiveSyntaxColors.from(colors);
    final surface = colors.surface2;
    // In light mode, `info` and `cyan` dip below 4.5:1 on tinted diff lines;
    // reuse the darker terminal hues so every token keeps AA text contrast.
    final syntax = light
        ? HiveSyntaxColors(
            surface: surface,
            plain: baseSyntax.plain,
            comment: baseSyntax.comment,
            keyword: baseSyntax.keyword,
            string: baseSyntax.string,
            number: baseSyntax.number,
            type: terminal.brightBlue,
            function: terminal.brightCyan,
          )
        : baseSyntax;
    return HiveDiffColors(
      surface: surface,
      hunkSurface: colors.surface3,
      addedMarker: colors.success,
      removedMarker: colors.danger,
      // Light `success` misses 4.5:1 as text on `surface2`; the darker
      // terminal hues pass in light mode while preserving palette harmony.
      addedText: light ? terminal.brightGreen : colors.success,
      removedText: light ? terminal.brightRed : colors.danger,
      addedLineBackground: Color.alphaBlend(
        colors.success.withValues(alpha: light ? 0.08 : 0.10),
        surface,
      ),
      addedWordBackground: Color.alphaBlend(
        colors.success.withValues(alpha: light ? 0.16 : 0.20),
        surface,
      ),
      removedLineBackground: Color.alphaBlend(
        colors.danger.withValues(alpha: light ? 0.08 : 0.10),
        surface,
      ),
      removedWordBackground: Color.alphaBlend(
        colors.danger.withValues(alpha: light ? 0.16 : 0.20),
        surface,
      ),
      syntax: syntax,
      hunkText: colors.onSurfaceMuted,
    );
  }

  /// Base code surface (`surface2`).
  final Color surface;

  /// Background of hunk headers and truncation notices (`surface3`).
  final Color hunkSurface;

  /// Gutter marker bar for added lines (`success`).
  final Color addedMarker;

  /// Gutter marker bar for removed lines (`danger`).
  final Color removedMarker;

  /// Foreground text for `+` signs and added line counts.
  final Color addedText;

  /// Foreground text for `-` signs and removed line counts.
  final Color removedText;

  /// Tinted background of added lines.
  final Color addedLineBackground;

  /// Stronger tinted background for changed words inside added lines.
  final Color addedWordBackground;

  /// Tinted background of removed lines.
  final Color removedLineBackground;

  /// Stronger tinted background for changed words inside removed lines.
  final Color removedWordBackground;

  /// Syntax highlighting palette matching [surface].
  final HiveSyntaxColors syntax;

  /// Text color on [hunkSurface].
  final Color hunkText;

  /// Every foreground/background pair held to WCAG AA text contrast (4.5:1).
  List<HiveContrastPair> get contrastPairs {
    final syntaxRoles = <String, Color>{
      'plain': syntax.plain,
      'comment': syntax.comment,
      'keyword': syntax.keyword,
      'string': syntax.string,
      'number': syntax.number,
      'type': syntax.type,
      'function': syntax.function,
    };
    final diffBackgrounds = <String, Color>{
      'addedLine': addedLineBackground,
      'removedLine': removedLineBackground,
    };
    return <HiveContrastPair>[
      HiveContrastPair(
        foregroundRole: 'addedText',
        backgroundRole: 'surface',
        foreground: addedText,
        background: surface,
        level: HiveContrastLevel.text,
      ),
      HiveContrastPair(
        foregroundRole: 'removedText',
        backgroundRole: 'surface',
        foreground: removedText,
        background: surface,
        level: HiveContrastLevel.text,
      ),
      HiveContrastPair(
        foregroundRole: 'addedText',
        backgroundRole: 'addedLine',
        foreground: addedText,
        background: addedLineBackground,
        level: HiveContrastLevel.text,
      ),
      HiveContrastPair(
        foregroundRole: 'removedText',
        backgroundRole: 'removedLine',
        foreground: removedText,
        background: removedLineBackground,
        level: HiveContrastLevel.text,
      ),
      HiveContrastPair(
        foregroundRole: 'hunkText',
        backgroundRole: 'hunkSurface',
        foreground: hunkText,
        background: hunkSurface,
        level: HiveContrastLevel.text,
      ),
      HiveContrastPair(
        foregroundRole: 'hunkText',
        backgroundRole: 'surface',
        foreground: hunkText,
        background: surface,
        level: HiveContrastLevel.text,
      ),
      for (final bg in diffBackgrounds.entries)
        for (final fg in syntaxRoles.entries)
          HiveContrastPair(
            foregroundRole: fg.key,
            backgroundRole: bg.key,
            foreground: fg.value,
            background: bg.value,
            level: HiveContrastLevel.text,
          ),
      HiveContrastPair(
        foregroundRole: 'plain',
        backgroundRole: 'addedWord',
        foreground: syntax.plain,
        background: addedWordBackground,
        level: HiveContrastLevel.text,
      ),
      HiveContrastPair(
        foregroundRole: 'plain',
        backgroundRole: 'removedWord',
        foreground: syntax.plain,
        background: removedWordBackground,
        level: HiveContrastLevel.text,
      ),
    ];
  }
}

/// Context accessor for [HiveDiffColors].
extension HiveDiffColorsContext on BuildContext {
  /// The diff palette derived from the ambient `context.hiveColors`.
  HiveDiffColors get hiveDiffColors => HiveDiffColors.from(hiveColors);
}
