import 'dart:math' as math;

import 'package:design_system/src/components/hive_diff/hive_diff_document.dart';
import 'package:design_system/src/tokens/hive_diff_colors.dart';
import 'package:design_system/src/tokens/hive_syntax_colors.dart';
import 'package:design_system/src/tokens/hive_tokens_context.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:val_highlight/languages/all.dart';
import 'package:val_highlight/val_highlight.dart';

export 'hive_diff/hive_diff_document.dart';

/// Localized labels used by [HiveDiffView].
@immutable
class HiveDiffLabels {
  /// Creates localized labels for a diff view.
  const new({
    required this.semanticLabel,
    required this.addedLine,
    required this.removedLine,
    required this.empty,
    required this.truncated,
  });

  /// Accessible region label, such as `Diff`.
  final String semanticLabel;

  /// Screen-reader prefix for added lines, such as `Added`.
  final String addedLine;

  /// Screen-reader prefix for removed lines, such as `Removed`.
  final String removedLine;

  /// Muted text shown when there are no diff hunks.
  final String empty;

  /// Builds the footer note shown when a huge diff was capped.
  final String Function(int shown, int total) truncated;
}

final LanguageRegistry _diffLanguages = allLanguagesRegistry();
const Highlighter _highlighter = Highlighter();
const int _maxShrinkWrapRows = 24;
const int _maxFullHunkHighlightLines = 500;
const int _maxHighlightLineLength = 1000;

/// Layout mode for [HiveDiffView].
enum HiveDiffLayout {
  /// Single-column unified diff with dual line numbers.
  unified,

  /// Two-column side-by-side diff (old on the left, new on the right) with
  /// aligned rows and word-level highlights.
  sideBySide,
}

/// A reusable, lazy unified or side-by-side diff viewer with line numbers,
/// language syntax colors, unchanged context, and word-level highlights.
///
/// Designed for both inline disclosures (pass [maxHeight] so small diffs stay
/// compact while large diffs scroll lazily inside the cap) and bounded review
/// panels (leave [maxHeight] null to fill the parent).
class HiveDiffView extends StatefulWidget {
  /// Creates a diff viewer for [document].
  const new({
    required this.document,
    required this.labels,
    this.layout = HiveDiffLayout.unified,
    this.path,
    this.language,
    this.maxHeight,
    this.framed = false,
    this.onLineTap,
    this.lineFooterBuilder,
    super.key,
  }) : assert(maxHeight == null || maxHeight > 0, 'maxHeight must be > 0.');

  /// Structured diff to render.
  final HiveDiffDocument document;

  /// Localized copy and semantics labels.
  final HiveDiffLabels labels;

  /// Unified or side-by-side layout.
  final HiveDiffLayout layout;

  /// File path used to detect the syntax highlighting language when [language]
  /// is null.
  final String? path;

  /// Explicit syntax highlighting language name or alias.
  final String? language;

  /// Optional height cap for inline diffs; null fills the bounded parent.
  final double? maxHeight;

  /// Whether to draw a `surface2` frame with `radiusCard` and a hairline.
  final bool framed;

  /// Makes code lines activatable. `line` is 1-based on the old side when
  /// `oldSide` is true; `extend` is true when Shift is held to select a range.
  final void Function(int line, {required bool oldSide, required bool extend})?
  onLineTap;

  /// Builds content shown below a code line, such as a comment editor.
  final Widget? Function(int line, {required bool oldSide})? lineFooterBuilder;

  @override
  State<HiveDiffView> createState() => _HiveDiffViewState();
}

sealed class _DiffRow {
  const new();
}

final class _HunkHeaderRow extends _DiffRow {
  const new(this.text);
  final String text;
}

final class _CodeLineRow extends _DiffRow {
  const new(this.line, {required this.hunkIndex, required this.sideIndex});
  final HiveDiffLine line;
  final int hunkIndex;
  final int sideIndex;
}

final class _SplitCodeRow extends _DiffRow {
  const new({
    required this.hunkIndex,
    this.oldLine,
    this.oldSideIndex,
    this.newLine,
    this.newSideIndex,
  });

  final int hunkIndex;
  final HiveDiffLine? oldLine;
  final int? oldSideIndex;
  final HiveDiffLine? newLine;
  final int? newSideIndex;
}

final class _TruncatedRow extends _DiffRow {
  const new(this.shown, this.total);
  final int shown;
  final int total;
}

typedef _ColorSpan = ({int start, int end, Color color});

class _HiveDiffViewState extends State<HiveDiffView> {
  final ScrollController _scrollController = ScrollController();
  late List<_DiffRow> _rows;
  late int _maxLineDigits;
  Grammar? _grammar;
  final Map<
    int,
    ({List<List<_ColorSpan>> oldSide, List<List<_ColorSpan>> newSide})
  >
  _hunkSyntaxCache =
      <
        int,
        ({List<List<_ColorSpan>> oldSide, List<List<_ColorSpan>> newSide})
      >{};
  HiveDiffColors? _cachedDiffColors;

  @override
  void initState() {
    super.initState();
    _rebuildRows();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final diffColors = context.hiveDiffColors;
    if (_cachedDiffColors == null ||
        _cachedDiffColors!.surface != diffColors.surface ||
        _cachedDiffColors!.syntax.keyword != diffColors.syntax.keyword) {
      _cachedDiffColors = diffColors;
      _hunkSyntaxCache.clear();
    }
  }

  @override
  void didUpdateWidget(HiveDiffView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.document != widget.document ||
        oldWidget.layout != widget.layout ||
        oldWidget.path != widget.path ||
        oldWidget.language != widget.language) {
      _rebuildRows();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _rebuildRows() {
    _hunkSyntaxCache.clear();
    final explicit = widget.language;
    final path = widget.path;
    _grammar = explicit != null
        ? _diffLanguages.lookup(explicit)
        : path != null
        ? _diffLanguages.forFileName(path)
        : null;

    final rows = <_DiffRow>[];
    var maxLine = 0;
    final hunks = widget.document.hunks;
    final sideBySide = widget.layout == HiveDiffLayout.sideBySide;
    for (var hi = 0; hi < hunks.length; hi++) {
      final hunk = hunks[hi];
      final header = hunk.formattedHeader;
      if (header.isNotEmpty) rows.add(_HunkHeaderRow(header));
      if (!sideBySide) {
        var oldIdx = 0;
        var newIdx = 0;
        for (final line in hunk.lines) {
          final oldNum = line.oldLineNumber;
          final newNum = line.newLineNumber;
          if (oldNum != null && oldNum > maxLine) maxLine = oldNum;
          if (newNum != null && newNum > maxLine) maxLine = newNum;
          if (line.kind == HiveDiffLineKind.removed) {
            rows.add(_CodeLineRow(line, hunkIndex: hi, sideIndex: oldIdx++));
          } else {
            rows.add(_CodeLineRow(line, hunkIndex: hi, sideIndex: newIdx++));
            if (line.kind == HiveDiffLineKind.context) oldIdx++;
          }
        }
      } else {
        maxLine = math.max(maxLine, _appendSplitRows(rows, hi, hunk.lines));
      }
    }
    if (widget.document.truncated) {
      rows.add(
        _TruncatedRow(
          widget.document.shownLineCount,
          widget.document.totalLineCount,
        ),
      );
    }
    _rows = rows;
    _maxLineDigits = math.max(2, maxLine.toString().length);
  }

  static int _appendSplitRows(
    List<_DiffRow> rows,
    int hunkIndex,
    List<HiveDiffLine> lines,
  ) {
    var maxLine = 0;
    var oldIdx = 0;
    var newIdx = 0;
    var i = 0;

    void trackNum(HiveDiffLine line) {
      final oldNum = line.oldLineNumber;
      final newNum = line.newLineNumber;
      if (oldNum != null && oldNum > maxLine) maxLine = oldNum;
      if (newNum != null && newNum > maxLine) maxLine = newNum;
    }

    while (i < lines.length) {
      final line = lines[i];
      if (line.kind == HiveDiffLineKind.context) {
        trackNum(line);
        rows.add(
          _SplitCodeRow(
            hunkIndex: hunkIndex,
            oldLine: line,
            oldSideIndex: oldIdx++,
            newLine: line,
            newSideIndex: newIdx++,
          ),
        );
        i++;
        continue;
      }

      if (line.kind == HiveDiffLineKind.removed) {
        final removed = <({HiveDiffLine line, int idx})>[];
        while (i < lines.length && lines[i].kind == HiveDiffLineKind.removed) {
          trackNum(lines[i]);
          removed.add((line: lines[i], idx: oldIdx++));
          i++;
        }
        final added = <({HiveDiffLine line, int idx})>[];
        while (i < lines.length && lines[i].kind == HiveDiffLineKind.added) {
          trackNum(lines[i]);
          added.add((line: lines[i], idx: newIdx++));
          i++;
        }
        final count = math.max(removed.length, added.length);
        for (var k = 0; k < count; k++) {
          final rem = k < removed.length ? removed[k] : null;
          final add = k < added.length ? added[k] : null;
          rows.add(
            _SplitCodeRow(
              hunkIndex: hunkIndex,
              oldLine: rem?.line,
              oldSideIndex: rem?.idx,
              newLine: add?.line,
              newSideIndex: add?.idx,
            ),
          );
        }
        continue;
      }

      // Added line not preceded by a removed block.
      trackNum(line);
      rows.add(
        _SplitCodeRow(
          hunkIndex: hunkIndex,
          newLine: line,
          newSideIndex: newIdx++,
        ),
      );
      i++;
    }
    return maxLine;
  }

  List<_ColorSpan> _spansForLine(
    HiveDiffLine? line, {
    required int hunkIndex,
    required int? sideIndex,
    required bool useOldSide,
    required HiveSyntaxColors syntax,
  }) {
    final grammar = _grammar;
    if (grammar == null ||
        line == null ||
        sideIndex == null ||
        line.text.isEmpty) {
      return const <_ColorSpan>[];
    }
    final hunk = widget.document.hunks[hunkIndex];
    if (hunk.lines.length <= _maxFullHunkHighlightLines) {
      final cached = _hunkSyntaxCache.putIfAbsent(hunkIndex, () {
        final oldCode = <String>[
          for (final l in hunk.lines)
            if (l.kind != HiveDiffLineKind.added) l.text,
        ];
        final newCode = <String>[
          for (final l in hunk.lines)
            if (l.kind != HiveDiffLineKind.removed) l.text,
        ];
        return (
          oldSide: _highlightLines(oldCode, grammar, syntax),
          newSide: _highlightLines(newCode, grammar, syntax),
        );
      });
      final list = useOldSide ? cached.oldSide : cached.newSide;
      if (sideIndex < list.length) return list[sideIndex];
      return const <_ColorSpan>[];
    }

    if (line.text.length > _maxHighlightLineLength) {
      return const <_ColorSpan>[];
    }
    final result = _highlighter.highlight(line.text, language: grammar);
    return _segmentsOfLine(result, 0, syntax);
  }

  List<_ColorSpan> _spansFor(_CodeLineRow row, HiveSyntaxColors syntax) =>
      _spansForLine(
        row.line,
        hunkIndex: row.hunkIndex,
        sideIndex: row.sideIndex,
        useOldSide: row.line.kind == HiveDiffLineKind.removed,
        syntax: syntax,
      );

  static List<List<_ColorSpan>> _highlightLines(
    List<String> lines,
    Grammar grammar,
    HiveSyntaxColors syntax,
  ) {
    if (lines.isEmpty) return const <List<_ColorSpan>>[];
    if (lines.any((l) => l.length > _maxHighlightLineLength)) {
      return <List<_ColorSpan>>[
        for (final line in lines)
          if (line.isEmpty || line.length > _maxHighlightLineLength)
            const <_ColorSpan>[]
          else
            _segmentsOfLine(
              _highlighter.highlight(line, language: grammar),
              0,
              syntax,
            ),
      ];
    }
    final joined = lines.join('\n');
    final result = _highlighter.highlight(joined, language: grammar);
    return <List<_ColorSpan>>[
      for (var i = 0; i < lines.length; i++) _segmentsOfLine(result, i, syntax),
    ];
  }

  static List<_ColorSpan> _segmentsOfLine(
    HighlightResult result,
    int lineIndex,
    HiveSyntaxColors syntax,
  ) {
    if (lineIndex >= result.lineCount) return const <_ColorSpan>[];
    final lineStart = result.lineStart(lineIndex);
    final spans = <_ColorSpan>[];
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

  /// Adds the tap target and footer of the line or lines [row] shows.
  Widget _withLine(_DiffRow row, Widget child) {
    final lines = switch (row) {
      _CodeLineRow(:final line) => <(int?, bool)>[
        if (line.kind == HiveDiffLineKind.removed)
          (line.oldLineNumber, true)
        else
          (line.newLineNumber, false),
      ],
      _SplitCodeRow(:final oldLine, :final newLine) => <(int?, bool)>[
        if (oldLine?.kind == HiveDiffLineKind.removed)
          (oldLine!.oldLineNumber, true),
        (newLine?.newLineNumber, false),
      ],
      _HunkHeaderRow() || _TruncatedRow() => const <(int?, bool)>[],
    };
    final present = <(int, bool)>[
      for (final (line, oldSide) in lines)
        if (line != null) (line, oldSide),
    ];
    if (present.isEmpty) return child;

    var result = child;
    if (widget.onLineTap case final onTap?) {
      // A split row holds both sides; the new side wins the row tap.
      final (line, oldSide) = present.last;
      result = InkWell(
        onTap: () => onTap(
          line,
          oldSide: oldSide,
          extend: HardwareKeyboard.instance.isShiftPressed,
        ),
        child: result,
      );
    }
    final footers = <Widget>[
      for (final (line, oldSide) in present)
        ?widget.lineFooterBuilder?.call(line, oldSide: oldSide),
    ];
    if (footers.isEmpty) return result;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[result, ...footers],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final diffColors = context.hiveDiffColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final labels = widget.labels;

    final Widget content;
    if (_rows.isEmpty) {
      content = Padding(
        padding: EdgeInsets.all(spacing.space2),
        child: Text(
          labels.empty,
          style: typography.bodySmall.copyWith(color: colors.onSurfaceMuted),
        ),
      );
    } else {
      final useShrinkWrap =
          widget.maxHeight != null && _rows.length <= _maxShrinkWrapRows;
      final list = Scrollbar(
        controller: _scrollController,
        child: ListView.builder(
          controller: _scrollController,
          shrinkWrap: useShrinkWrap,
          itemCount: _rows.length,
          itemBuilder: (context, index) =>
              _withLine(_rows[index], switch (_rows[index]) {
                _HunkHeaderRow(:final text) => _HunkHeader(
                  text: text,
                  diffColors: diffColors,
                ),
                final _CodeLineRow row => _DiffCodeRow(
                  line: row.line,
                  colorSpans: _spansFor(row, diffColors.syntax),
                  lineDigits: _maxLineDigits,
                  diffColors: diffColors,
                  labels: labels,
                ),
                final _SplitCodeRow row => _DiffSplitRow(
                  oldLine: row.oldLine,
                  oldColorSpans: _spansForLine(
                    row.oldLine,
                    hunkIndex: row.hunkIndex,
                    sideIndex: row.oldSideIndex,
                    useOldSide: true,
                    syntax: diffColors.syntax,
                  ),
                  newLine: row.newLine,
                  newColorSpans: _spansForLine(
                    row.newLine,
                    hunkIndex: row.hunkIndex,
                    sideIndex: row.newSideIndex,
                    useOldSide: false,
                    syntax: diffColors.syntax,
                  ),
                  lineDigits: _maxLineDigits,
                  diffColors: diffColors,
                  labels: labels,
                ),
                _TruncatedRow(:final shown, :final total) => _NoticeRow(
                  text: labels.truncated(shown, total),
                  diffColors: diffColors,
                ),
              }),
        ),
      );
      if (widget.maxHeight case final maxHeight?) {
        content = useShrinkWrap
            ? ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxHeight),
                child: list,
              )
            : SizedBox(height: maxHeight, child: list);
      } else {
        content = list;
      }
    }

    final semantic = Semantics(
      container: true,
      explicitChildNodes: true,
      label: labels.semanticLabel,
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

class _HunkHeader extends StatelessWidget {
  const new({required this.text, required this.diffColors});

  final String text;
  final HiveDiffColors diffColors;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final hairline = context.hiveElevation.hairline;
    final monoSmall = context.hiveTypography.mono.copyWith(
      fontSize: context.hiveTypography.bodySmall.fontSize,
      height: context.hiveTypography.bodySmall.height,
      color: diffColors.hunkText,
    );
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: spacing.space2,
        vertical: spacing.spaceHalf,
      ),
      decoration: BoxDecoration(
        color: diffColors.hunkSurface,
        border: Border.symmetric(
          horizontal: BorderSide(color: colors.borderSubtle, width: hairline),
        ),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: monoSmall,
      ),
    );
  }
}

class _NoticeRow extends StatelessWidget {
  const new({required this.text, required this.diffColors});

  final String text;
  final HiveDiffColors diffColors;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: spacing.space2,
        vertical: spacing.space1,
      ),
      decoration: BoxDecoration(
        color: diffColors.hunkSurface,
        border: Border(
          top: BorderSide(
            color: colors.borderSubtle,
            width: context.hiveElevation.hairline,
          ),
        ),
      ),
      child: Text(
        text,
        style: context.hiveTypography.bodySmall.copyWith(
          color: diffColors.hunkText,
        ),
      ),
    );
  }
}

class _DiffCodeRow extends StatelessWidget {
  const new({
    required this.line,
    required this.colorSpans,
    required this.lineDigits,
    required this.diffColors,
    required this.labels,
  });

  final HiveDiffLine line;
  final List<_ColorSpan> colorSpans;
  final int lineDigits;
  final HiveDiffColors diffColors;
  final HiveDiffLabels labels;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final mono = context.hiveTypography.mono;
    final (
      Color? bg,
      Color marker,
      Color signColor,
      String sign,
      Color? word,
    ) = switch (line.kind) {
      HiveDiffLineKind.added => (
        diffColors.addedLineBackground,
        diffColors.addedMarker,
        diffColors.addedText,
        '+',
        diffColors.addedWordBackground,
      ),
      HiveDiffLineKind.removed => (
        diffColors.removedLineBackground,
        diffColors.removedMarker,
        diffColors.removedText,
        '-',
        diffColors.removedWordBackground,
      ),
      HiveDiffLineKind.context => (
        null,
        diffColors.surface.withValues(alpha: 0),
        colors.onSurfaceMuted,
        ' ',
        null,
      ),
    };

    final numWidth =
        MediaQuery.textScalerOf(context).scale(mono.fontSize ?? 12) *
            lineDigits *
            0.65 +
        spacing.spaceHalf;
    final numStyle = mono.copyWith(color: colors.onSurfaceMuted);
    final oldText = line.oldLineNumber?.toString() ?? '';
    final newText = line.newLineNumber?.toString() ?? '';
    final semanticPrefix = switch (line.kind) {
      HiveDiffLineKind.added =>
        '${labels.addedLine} ${line.newLineNumber ?? ''}: ',
      HiveDiffLineKind.removed =>
        '${labels.removedLine} ${line.oldLineNumber ?? ''}: ',
      HiveDiffLineKind.context => '',
    };

    return Semantics(
      label: semanticPrefix.isEmpty ? null : '$semanticPrefix${line.text}',
      child: ExcludeSemantics(
        excluding: semanticPrefix.isNotEmpty,
        child: Container(
          decoration: BoxDecoration(
            color: bg,
            border: BorderDirectional(
              start: BorderSide(color: marker, width: spacing.spaceHalf),
            ),
          ),
          padding: EdgeInsetsDirectional.only(
            start: spacing.spaceHalf,
            end: spacing.space2,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                width: numWidth,
                child: Text(
                  oldText,
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  style: numStyle,
                ),
              ),
              SizedBox(width: spacing.space1),
              SizedBox(
                width: numWidth,
                child: Text(
                  newText,
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  style: numStyle,
                ),
              ),
              SizedBox(width: spacing.space1),
              SizedBox(
                width: spacing.space1 + spacing.spaceHalf,
                child: Text(sign, style: mono.copyWith(color: signColor)),
              ),
              Expanded(
                child: Text.rich(
                  _buildMergedSpan(
                    text: line.text,
                    baseStyle: mono.copyWith(color: diffColors.syntax.plain),
                    colorSpans: colorSpans,
                    highlights: line.highlights,
                    highlightBackground: word,
                    highlightFallbackColor: diffColors.syntax.plain,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Combines syntax-color spans and word-level highlight ranges in one pass.
  static TextSpan _buildMergedSpan({
    required String text,
    required TextStyle baseStyle,
    required List<_ColorSpan> colorSpans,
    required List<HiveDiffRange> highlights,
    required Color? highlightBackground,
    required Color highlightFallbackColor,
  }) {
    if (text.isEmpty) return TextSpan(text: '', style: baseStyle);
    if (colorSpans.isEmpty &&
        (highlights.isEmpty || highlightBackground == null)) {
      return TextSpan(text: text, style: baseStyle);
    }

    final breaks = <int>{0, text.length};
    for (final span in colorSpans) {
      if (span.start > 0 && span.start < text.length) breaks.add(span.start);
      if (span.end > 0 && span.end < text.length) breaks.add(span.end);
    }
    if (highlightBackground != null) {
      for (final h in highlights) {
        if (h.start > 0 && h.start < text.length) breaks.add(h.start);
        if (h.end > 0 && h.end < text.length) breaks.add(h.end);
      }
    }
    final sorted = breaks.toList()..sort();
    var ci = 0;
    var hi = 0;
    final children = <InlineSpan>[];
    for (var i = 0; i < sorted.length - 1; i++) {
      final start = sorted[i];
      final end = sorted[i + 1];
      while (ci < colorSpans.length && colorSpans[ci].end <= start) {
        ci++;
      }
      final color = ci < colorSpans.length && colorSpans[ci].start <= start
          ? colorSpans[ci].color
          : null;
      var highlighted = false;
      if (highlightBackground != null) {
        while (hi < highlights.length && highlights[hi].end <= start) {
          hi++;
        }
        highlighted = hi < highlights.length && highlights[hi].start <= start;
      }
      children.add(
        TextSpan(
          text: text.substring(start, end),
          style: highlighted
              ? TextStyle(
                  color: highlightFallbackColor,
                  backgroundColor: highlightBackground,
                )
              : color == null
              ? null
              : TextStyle(color: color),
        ),
      );
    }
    return TextSpan(style: baseStyle, children: children);
  }
}

class _DiffSplitRow extends StatelessWidget {
  const new({
    required this.oldLine,
    required this.oldColorSpans,
    required this.newLine,
    required this.newColorSpans,
    required this.lineDigits,
    required this.diffColors,
    required this.labels,
  });

  final HiveDiffLine? oldLine;
  final List<_ColorSpan> oldColorSpans;
  final HiveDiffLine? newLine;
  final List<_ColorSpan> newColorSpans;
  final int lineDigits;
  final HiveDiffColors diffColors;
  final HiveDiffLabels labels;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final hairline = context.hiveElevation.hairline;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: _SplitHalfCell(
              line: oldLine,
              colorSpans: oldColorSpans,
              isOldSide: true,
              lineDigits: lineDigits,
              diffColors: diffColors,
              labels: labels,
            ),
          ),
          SizedBox(
            width: hairline,
            child: ColoredBox(color: colors.borderSubtle),
          ),
          Expanded(
            child: _SplitHalfCell(
              line: newLine,
              colorSpans: newColorSpans,
              isOldSide: false,
              lineDigits: lineDigits,
              diffColors: diffColors,
              labels: labels,
            ),
          ),
        ],
      ),
    );
  }
}

class _SplitHalfCell extends StatelessWidget {
  const new({
    required this.line,
    required this.colorSpans,
    required this.isOldSide,
    required this.lineDigits,
    required this.diffColors,
    required this.labels,
  });

  final HiveDiffLine? line;
  final List<_ColorSpan> colorSpans;
  final bool isOldSide;
  final int lineDigits;
  final HiveDiffColors diffColors;
  final HiveDiffLabels labels;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final mono = context.hiveTypography.mono;
    final current = line;

    if (current == null) {
      return ColoredBox(color: diffColors.hunkSurface.withValues(alpha: 0.45));
    }

    final (
      Color? bg,
      Color marker,
      Color signColor,
      String sign,
      Color? word,
    ) = switch (current.kind) {
      HiveDiffLineKind.added => (
        diffColors.addedLineBackground,
        diffColors.addedMarker,
        diffColors.addedText,
        '+',
        diffColors.addedWordBackground,
      ),
      HiveDiffLineKind.removed => (
        diffColors.removedLineBackground,
        diffColors.removedMarker,
        diffColors.removedText,
        '-',
        diffColors.removedWordBackground,
      ),
      HiveDiffLineKind.context => (
        null,
        diffColors.surface.withValues(alpha: 0),
        colors.onSurfaceMuted,
        ' ',
        null,
      ),
    };

    final numWidth =
        MediaQuery.textScalerOf(context).scale(mono.fontSize ?? 12) *
            lineDigits *
            0.65 +
        spacing.spaceHalf;
    final numStyle = mono.copyWith(color: colors.onSurfaceMuted);
    final lineNumber = isOldSide
        ? current.oldLineNumber
        : current.newLineNumber;
    final numText = lineNumber?.toString() ?? '';
    final semanticPrefix = switch (current.kind) {
      HiveDiffLineKind.added => '${labels.addedLine} ${lineNumber ?? ''}: ',
      HiveDiffLineKind.removed => '${labels.removedLine} ${lineNumber ?? ''}: ',
      HiveDiffLineKind.context => '',
    };

    return Semantics(
      container: semanticPrefix.isNotEmpty,
      label: semanticPrefix.isEmpty ? null : '$semanticPrefix${current.text}',
      child: ExcludeSemantics(
        excluding: semanticPrefix.isNotEmpty,
        child: Container(
          decoration: BoxDecoration(
            color: bg,
            border: BorderDirectional(
              start: BorderSide(color: marker, width: spacing.spaceHalf),
            ),
          ),
          padding: EdgeInsetsDirectional.only(
            start: spacing.spaceHalf,
            end: spacing.space1,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                width: numWidth,
                child: Text(
                  numText,
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  style: numStyle,
                ),
              ),
              SizedBox(width: spacing.space1),
              SizedBox(
                width: spacing.space1 + spacing.spaceHalf,
                child: Text(sign, style: mono.copyWith(color: signColor)),
              ),
              Expanded(
                child: Text.rich(
                  _DiffCodeRow._buildMergedSpan(
                    text: current.text,
                    baseStyle: mono.copyWith(color: diffColors.syntax.plain),
                    colorSpans: colorSpans,
                    highlights: current.highlights,
                    highlightBackground: word,
                    highlightFallbackColor: diffColors.syntax.plain,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
