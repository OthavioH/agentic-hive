import 'dart:math' as math;

import 'package:design_system/src/tokens/hive_diff_colors.dart';
import 'package:design_system/src/tokens/hive_syntax_colors.dart';
import 'package:design_system/src/tokens/hive_tokens_context.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:val_highlight/languages/all.dart';
import 'package:val_highlight/val_highlight.dart';

final LanguageRegistry _fileViewerLanguages = allLanguagesRegistry();
const Highlighter _fileViewerHighlighter = Highlighter();
const int _maxFullFileHighlightLines = 1000;
const int _maxFileHighlightLineLength = 1000;

typedef _FileColorSpan = ({int start, int end, Color color});

/// A lazy, syntax-highlighted full-file viewer with tabular 1-based line
/// numbers and optional line highlighting.
///
/// Fills its bounded parent and lets the user select and copy code via
/// [SelectionArea]. Syntax colors come from [HiveDiffColors.syntax] so every
/// token passes WCAG AA contrast in both themes.
class HiveFileViewer extends StatefulWidget {
  /// Creates a [HiveFileViewer] showing [content].
  const new({
    required this.content,
    required this.semanticLabel,
    this.path,
    this.language,
    this.highlightedLine,
    this.emptyLabel,
    this.framed = false,
    this.onLineTap,
    this.lineFooterBuilder,
    super.key,
  });

  /// Full file text to display.
  final String content;

  /// Accessible region label, such as `File content`.
  final String semanticLabel;

  /// File path used to detect the syntax highlighting language when [language]
  /// is null.
  final String? path;

  /// Explicit syntax highlighting language name or alias.
  final String? language;

  /// Optional 1-based line number to highlight and scroll toward.
  final int? highlightedLine;

  /// Muted copy shown when [content] is empty.
  final String? emptyLabel;

  /// Whether to draw a `surface2` frame with `radiusCard` and a hairline.
  final bool framed;

  /// Called when a line is activated, to comment on it. `extend` is true when
  /// Shift is held to select a range from the previous activation.
  final void Function(int line, {required bool extend})? onLineTap;

  /// Content shown below a line, such as the comment editor.
  final Widget? Function(int line)? lineFooterBuilder;

  @override
  State<HiveFileViewer> createState() => _HiveFileViewerState();
}

class _HiveFileViewerState extends State<HiveFileViewer> {
  final ScrollController _scrollController = ScrollController();
  late List<String> _lines;
  late int _maxLineDigits;
  Grammar? _grammar;
  List<List<_FileColorSpan>>? _fullSyntaxCache;
  HiveDiffColors? _cachedDiffColors;

  @override
  void initState() {
    super.initState();
    _rebuildLines();
    _scheduleScrollToHighlightedLine();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final diffColors = context.hiveDiffColors;
    if (_cachedDiffColors == null ||
        _cachedDiffColors!.surface != diffColors.surface ||
        _cachedDiffColors!.syntax.keyword != diffColors.syntax.keyword) {
      _cachedDiffColors = diffColors;
      _fullSyntaxCache = null;
    }
  }

  @override
  void didUpdateWidget(HiveFileViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.content != widget.content ||
        oldWidget.path != widget.path ||
        oldWidget.language != widget.language) {
      _rebuildLines();
    }
    if (oldWidget.highlightedLine != widget.highlightedLine ||
        oldWidget.content != widget.content) {
      _scheduleScrollToHighlightedLine();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _rebuildLines() {
    _fullSyntaxCache = null;
    final explicit = widget.language;
    final path = widget.path;
    _grammar = explicit != null
        ? _fileViewerLanguages.lookup(explicit)
        : path != null
        ? _fileViewerLanguages.forFileName(path)
        : null;
    _lines = _splitLines(widget.content);
    _maxLineDigits = math.max(2, _lines.length.toString().length);
  }

  void _scheduleScrollToHighlightedLine() {
    final target = widget.highlightedLine;
    if (target == null || target < 1 || target > _lines.length) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final mono = context.hiveTypography.mono;
      final approxLineHeight = (mono.fontSize ?? 12) * (mono.height ?? 1.5);
      final rawOffset = math.max(0, (target - 4) * approxLineHeight);
      final clamped = rawOffset.clamp(
        0,
        _scrollController.position.maxScrollExtent,
      );
      _scrollController.jumpTo(clamped.toDouble());
    });
  }

  List<_FileColorSpan> _spansFor(int lineIndex, HiveSyntaxColors syntax) {
    final grammar = _grammar;
    final text = _lines[lineIndex];
    if (grammar == null || text.isEmpty) return const <_FileColorSpan>[];

    if (_lines.length <= _maxFullFileHighlightLines) {
      final cached = _fullSyntaxCache ??= _highlightAll(
        _lines,
        grammar,
        syntax,
      );
      if (lineIndex < cached.length) return cached[lineIndex];
      return const <_FileColorSpan>[];
    }

    if (text.length > _maxFileHighlightLineLength) {
      return const <_FileColorSpan>[];
    }
    final result = _fileViewerHighlighter.highlight(text, language: grammar);
    return _segmentsOfLine(result, 0, syntax);
  }

  static List<List<_FileColorSpan>> _highlightAll(
    List<String> lines,
    Grammar grammar,
    HiveSyntaxColors syntax,
  ) {
    if (lines.isEmpty) return const <List<_FileColorSpan>>[];
    if (lines.any((l) => l.length > _maxFileHighlightLineLength)) {
      return <List<_FileColorSpan>>[
        for (final line in lines)
          if (line.isEmpty || line.length > _maxFileHighlightLineLength)
            const <_FileColorSpan>[]
          else
            _segmentsOfLine(
              _fileViewerHighlighter.highlight(line, language: grammar),
              0,
              syntax,
            ),
      ];
    }
    final result = _fileViewerHighlighter.highlight(
      lines.join('\n'),
      language: grammar,
    );
    return <List<_FileColorSpan>>[
      for (var i = 0; i < lines.length; i++) _segmentsOfLine(result, i, syntax),
    ];
  }

  static List<_FileColorSpan> _segmentsOfLine(
    HighlightResult result,
    int lineIndex,
    HiveSyntaxColors syntax,
  ) {
    if (lineIndex >= result.lineCount) return const <_FileColorSpan>[];
    final lineStart = result.lineStart(lineIndex);
    final spans = <_FileColorSpan>[];
    result.forEachSegment(lineIndex, (start, end, stack) {
      final scopes = result.scopes.scopesOf(stack);
      spans.add((
        start: start - lineStart,
        end: end - lineStart,
        color: syntax.colorFor(scopes),
      ));
    });
    return spans;
  }

  static List<String> _splitLines(String text) {
    if (text.isEmpty) return const <String>[];
    var normalized = text;
    if (normalized.contains('\r')) {
      normalized = normalized.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    }
    if (normalized.endsWith('\n')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return normalized.split('\n');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final diffColors = context.hiveDiffColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final mono = typography.mono;
    final numWidth =
        MediaQuery.textScalerOf(context).scale(mono.fontSize ?? 12) *
            _maxLineDigits *
            0.65 +
        spacing.spaceHalf;

    final Widget content;
    if (_lines.isEmpty) {
      content = Padding(
        padding: EdgeInsets.all(spacing.space2),
        child: Text(
          widget.emptyLabel ?? '',
          style: typography.bodySmall.copyWith(color: colors.onSurfaceMuted),
        ),
      );
    } else {
      content = SelectionArea(
        child: Scrollbar(
          controller: _scrollController,
          child: ListView.builder(
            controller: _scrollController,
            padding: EdgeInsets.symmetric(vertical: spacing.space1),
            itemCount: _lines.length,
            itemBuilder: (context, index) {
              final lineNumber = index + 1;
              final isHighlighted = widget.highlightedLine == lineNumber;
              Widget row = _FileLineRow(
                lineNumber: lineNumber,
                text: _lines[index],
                colorSpans: _spansFor(index, diffColors.syntax),
                numWidth: numWidth,
                highlighted: isHighlighted,
                plainColor: diffColors.syntax.plain,
              );
              if (widget.onLineTap case final onTap?) {
                row = InkWell(
                  onTap: () => onTap(
                    lineNumber,
                    extend: HardwareKeyboard.instance.isShiftPressed,
                  ),
                  child: row,
                );
              }
              final footer = widget.lineFooterBuilder?.call(lineNumber);
              if (footer == null) return row;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[row, footer],
              );
            },
          ),
        ),
      );
    }

    final semantic = Semantics(
      container: true,
      explicitChildNodes: true,
      label: widget.semanticLabel,
      child: widget.onLineTap == null
          ? content
          : Material(type: MaterialType.transparency, child: content),
    );

    if (!widget.framed) return semantic;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: diffColors.surface,
        borderRadius: context.hiveRadii.card,
        border: Border.all(
          color: colors.borderSubtle,
          width: context.hiveElevation.hairline,
        ),
      ),
      child: ClipRRect(borderRadius: context.hiveRadii.card, child: semantic),
    );
  }
}

class _FileLineRow extends StatelessWidget {
  const new({
    required this.lineNumber,
    required this.text,
    required this.colorSpans,
    required this.numWidth,
    required this.highlighted,
    required this.plainColor,
  });

  final int lineNumber;
  final String text;
  final List<_FileColorSpan> colorSpans;
  final double numWidth;
  final bool highlighted;
  final Color plainColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final mono = context.hiveTypography.mono;

    return Container(
      decoration: BoxDecoration(
        color: highlighted ? colors.surface3 : null,
        border: BorderDirectional(
          start: BorderSide(
            color: highlighted
                ? colors.accent
                : colors.surface1.withValues(alpha: 0),
            width: spacing.spaceHalf,
          ),
        ),
      ),
      padding: EdgeInsetsDirectional.only(
        start: spacing.spaceHalf,
        end: spacing.space2,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SelectionContainer.disabled(
            child: SizedBox(
              width: numWidth,
              child: Text(
                '$lineNumber',
                textAlign: TextAlign.end,
                maxLines: 1,
                style: mono.copyWith(
                  color: highlighted ? colors.onSurface : colors.onSurfaceMuted,
                ),
              ),
            ),
          ),
          SizedBox(width: spacing.space2),
          Expanded(
            child: Text.rich(
              _buildSpan(
                text: text,
                baseStyle: mono.copyWith(color: plainColor),
                colorSpans: colorSpans,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static TextSpan _buildSpan({
    required String text,
    required TextStyle baseStyle,
    required List<_FileColorSpan> colorSpans,
  }) {
    if (text.isEmpty || colorSpans.isEmpty) {
      return TextSpan(text: text, style: baseStyle);
    }
    final children = <InlineSpan>[];
    var cursor = 0;
    for (final span in colorSpans) {
      if (span.start > cursor) {
        children.add(TextSpan(text: text.substring(cursor, span.start)));
      }
      if (span.end > span.start && span.end <= text.length) {
        children.add(
          TextSpan(
            text: text.substring(span.start, span.end),
            style: TextStyle(color: span.color),
          ),
        );
        cursor = span.end;
      }
    }
    if (cursor < text.length) {
      children.add(TextSpan(text: text.substring(cursor)));
    }
    return TextSpan(style: baseStyle, children: children);
  }
}
