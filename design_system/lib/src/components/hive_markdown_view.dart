import 'dart:async';

import 'package:design_system/src/components/hive_button.dart';
import 'package:design_system/src/components/hive_icon_button.dart';
import 'package:design_system/src/components/hive_mermaid_theme.dart';
import 'package:design_system/src/foundation/hive_streamed_text.dart';
import 'package:design_system/src/icons/hive_icons.dart';
import 'package:design_system/src/tokens/hive_colors.dart';
import 'package:design_system/src/tokens/hive_spacing.dart';
import 'package:design_system/src/tokens/hive_syntax_colors.dart';
import 'package:design_system/src/tokens/hive_tokens_context.dart';
import 'package:design_system/src/tokens/hive_typography.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';
import 'package:mermaid_flutter/mermaid_flutter.dart';
import 'package:val_highlight/languages/all.dart';
import 'package:val_highlight/val_highlight.dart';

/// Localized labels of a Mermaid diagram drawn by [HiveMarkdownView].
@immutable
class HiveMermaidLabels {
  /// Creates the labels of a Mermaid diagram.
  const new({
    required this.diagram,
    required this.showSource,
    required this.showDiagram,
  });

  /// Accessible name of the drawn diagram, such as `Diagram`.
  final String diagram;

  /// Label of the button that switches to the source, such as `Show source`.
  final String showSource;

  /// Label of the button that switches back, such as `Show diagram`.
  final String showDiagram;

  @override
  bool operator ==(Object other) =>
      other is HiveMermaidLabels &&
      other.diagram == diagram &&
      other.showSource == showSource &&
      other.showDiagram == showDiagram;

  @override
  int get hashCode => Object.hash(diagram, showSource, showDiagram);
}

/// Renders GitHub-flavored Markdown with design-system tokens only.
///
/// Headings use `title`, `titleSmall` and `labelLarge`; paragraphs and list
/// items `body` in `onSurface`; inline code as `surface3` chips and
/// fenced code as Geist Mono on `surface2` (`radiusCard` blocks) with a
/// header naming its language and a copy button (when [copyCodeLabel] is
/// set), highlighted with [HiveSyntaxColors] and plain for an unknown or
/// missing language; quotes as
/// `onSurfaceMuted`
/// text with a `borderSubtle` bar; rules and tables `borderSubtle`
/// hairlines. Links are underlined, show a click cursor and call
/// [onTapLink]; nothing is opened by the design system. Raw HTML is shown as
/// text, never interpreted. Images render as muted alt or URL text and are
/// never fetched.
///
/// A closed `mermaid` fence is drawn natively as a diagram (no web engine, no
/// network) when [mermaidLabels] is set, with a header to switch to the source
/// and copy it. A fence that is still streaming, invalid or unsupported stays
/// a code block. The diagram keeps its natural size: a tall one takes its
/// height in the conversation (nothing scrolls vertically inside it) and a
/// wide one scrolls horizontally, like a table.
///
/// A table wider than the view scrolls horizontally under a visible
/// scrollbar, by pointer or by keyboard once focused.
///
/// The view lays out its blocks in a [Column]; put it in a scroll view for
/// long documents.
class HiveMarkdownView extends StatefulWidget {
  /// Creates a Markdown view of [data].
  const new({
    required this.data,
    this.onTapLink,
    this.selectable = true,
    this.copyCodeLabel,
    this.mermaidLabels,
    super.key,
  });

  /// The Markdown source.
  final String data;

  /// Called with the link target when a link is activated.
  final ValueChanged<String>? onTapLink;

  /// Whether the text can be selected and copied.
  final bool selectable;

  /// Localized label of the copy button of fenced code, such as `Copy code`;
  /// null hides the button.
  final String? copyCodeLabel;

  /// Labels that turn closed `mermaid` fences into diagrams; null keeps them
  /// as code blocks.
  final HiveMermaidLabels? mermaidLabels;

  @override
  State<HiveMarkdownView> createState() => _HiveMarkdownViewState();
}

class _HiveMarkdownViewState extends State<HiveMarkdownView> {
  final List<TapGestureRecognizer> _recognizers = <TapGestureRecognizer>[];
  List<md.Node> _nodes = const <md.Node>[];
  List<Widget> _blocks = const <Widget>[];
  final Map<md.Node, Widget> _rendered = Map<md.Node, Widget>.identity();

  @override
  void initState() {
    super.initState();
    _nodes = _parse(widget.data);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rendered.clear();
    _render();
  }

  @override
  void didUpdateWidget(HiveMarkdownView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data) {
      _nodes = _keepUnchanged(_nodes, _parse(widget.data));
      final current = Set<md.Node>.identity()..addAll(_nodes);
      _rendered.removeWhere((node, _) => !current.contains(node));
    }
    // Rendering again disposes the link recognizers of every block, and code
    // blocks hold the copy label.
    if (oldWidget.onTapLink != null ||
        widget.onTapLink != null ||
        oldWidget.copyCodeLabel != widget.copyCodeLabel ||
        oldWidget.mermaidLabels != widget.mermaidLabels) {
      _rendered.clear();
    }
    if (oldWidget.data != widget.data ||
        oldWidget.onTapLink != widget.onTapLink ||
        oldWidget.copyCodeLabel != widget.copyCodeLabel ||
        oldWidget.mermaidLabels != widget.mermaidLabels) {
      _render();
    }
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  static List<md.Node> _parse(String data) {
    final document = md.Document(
      extensionSet: md.ExtensionSet.gitHubFlavored,
      encodeHtml: false,
    );
    final lines = data.replaceAll('\r\n', '\n').split('\n');
    final nodes = document.parseLines(lines);
    // An unclosed fence swallows the rest of the text, so it is the last node
    // and the text does not end in a closing fence line.
    final last = nodes.lastOrNull;
    final tail = lines.lastWhere((l) => l.trim().isNotEmpty, orElse: () => '');
    if (last is md.Element &&
        last.tag == 'pre' &&
        !_closingFence.hasMatch(tail)) {
      last.attributes['open'] = 'true';
    }
    return nodes;
  }

  static final RegExp _closingFence = RegExp(r'^\s*(`{3,}|~{3,})\s*$');

  /// Swaps each block of [next] for the equal one of [previous], so a streamed
  /// document rebuilds only the blocks that changed.
  static List<md.Node> _keepUnchanged(
    List<md.Node> previous,
    List<md.Node> next,
  ) => <md.Node>[
    for (final (i, node) in next.indexed)
      if (i < previous.length && _sameNode(previous[i], node))
        previous[i]
      else
        node,
  ];

  static bool _sameNode(md.Node a, md.Node b) {
    if (a is! md.Element || b is! md.Element) {
      return a.runtimeType == b.runtimeType && a.textContent == b.textContent;
    }
    final before = a.children ?? const <md.Node>[];
    final after = b.children ?? const <md.Node>[];
    return a.tag == b.tag &&
        mapEquals(a.attributes, b.attributes) &&
        before.length == after.length &&
        before.indexed.every((child) => _sameNode(child.$2, after[child.$1]));
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  void _render() {
    _disposeRecognizers();
    _blocks = _MarkdownRenderer(
      colors: context.hiveColors,
      spacing: context.hiveSpacing,
      typography: context.hiveTypography,
      cardRadius: context.hiveRadii.card,
      controlRadius: context.hiveRadii.control,
      hairline: context.hiveElevation.hairline,
      onTapLink: widget.onTapLink,
      copyCodeLabel: widget.copyCodeLabel,
      mermaidLabels: widget.mermaidLabels,
      recognizers: _recognizers,
    ).blocks(_nodes, rendered: _rendered);
  }

  @override
  Widget build(BuildContext context) {
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: _blocks,
    );
    return widget.selectable ? SelectionArea(child: content) : content;
  }
}

const Set<String> _blockTags = <String>{
  'p',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'ul',
  'ol',
  'li',
  'blockquote',
  'pre',
  'hr',
  'table',
};

class _MarkdownRenderer {
  new({
    required this.colors,
    required this.spacing,
    required this.typography,
    required this.cardRadius,
    required this.controlRadius,
    required this.hairline,
    required this.onTapLink,
    required this.copyCodeLabel,
    required this.mermaidLabels,
    required this.recognizers,
  });

  final HiveColors colors;
  final HiveSpacing spacing;
  final HiveTypography typography;
  final BorderRadius cardRadius;
  final BorderRadius controlRadius;
  final double hairline;
  final ValueChanged<String>? onTapLink;
  final String? copyCodeLabel;
  final HiveMermaidLabels? mermaidLabels;
  final List<TapGestureRecognizer> recognizers;

  TextStyle get _body => typography.body.copyWith(color: colors.onSurface);

  /// Widgets of [nodes], taken from [rendered] when already there.
  List<Widget> blocks(
    List<md.Node> nodes, {
    double? gap,
    Map<md.Node, Widget>? rendered,
  }) {
    final widgets = <Widget>[];
    final inlineRun = <md.Node>[];
    void flushInline() {
      if (inlineRun.isEmpty) return;
      final run = List<md.Node>.of(inlineRun);
      inlineRun.clear();
      if (run.every((n) => n is md.Text && n.text.trim().isEmpty)) return;
      widgets.add(_paragraph(run, _body));
    }

    for (final node in nodes) {
      if (node is md.Element && _blockTags.contains(node.tag)) {
        flushInline();
        final block = rendered?[node] ?? _block(node);
        rendered?[node] = block;
        widgets.add(block);
      } else {
        inlineRun.add(node);
      }
    }
    flushInline();
    final between = gap ?? spacing.space2;
    return <Widget>[
      for (var i = 0; i < widgets.length; i++) ...<Widget>[
        if (i > 0) SizedBox(height: between),
        widgets[i],
      ],
    ];
  }

  Widget _block(md.Element element) {
    final children = element.children ?? const <md.Node>[];
    switch (element.tag) {
      case 'h1':
        return _heading(children, typography.title);
      case 'h2':
        return _heading(children, typography.titleSmall);
      case 'h3' || 'h4' || 'h5' || 'h6':
        return _heading(children, typography.labelLarge);
      case 'ul' || 'ol':
        return _list(element);
      case 'blockquote':
        return _quote(children);
      case 'pre':
        return _fence(element);
      case 'hr':
        return SizedBox(
          height: hairline,
          child: ColoredBox(color: colors.borderSubtle),
        );
      case 'table':
        return _table(element);
      case 'li':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: blocks(children, gap: spacing.space1),
        );
      default:
        return _paragraph(children, _body);
    }
  }

  Widget _paragraph(List<md.Node> nodes, TextStyle style) {
    return HiveStreamedText(
      TextSpan(style: style, children: _inlines(nodes, style)),
    );
  }

  Widget _heading(List<md.Node> nodes, TextStyle role) {
    return Semantics(
      header: true,
      child: _paragraph(nodes, role.copyWith(color: colors.onSurface)),
    );
  }

  Widget _list(md.Element list) {
    final ordered = list.tag == 'ol';
    final start = int.tryParse(list.attributes['start'] ?? '') ?? 1;
    final items = (list.children ?? const <md.Node>[])
        .whereType<md.Element>()
        .where((e) => e.tag == 'li')
        .toList();
    final markerStyle = _body.copyWith(color: colors.onSurfaceMuted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (var i = 0; i < items.length; i++) ...<Widget>[
          if (i > 0) SizedBox(height: spacing.space1),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                width: spacing.space3,
                child: Text(
                  ordered ? '${start + i}.' : '•',
                  style: markerStyle,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: blocks(
                    items[i].children ?? const <md.Node>[],
                    gap: spacing.space1,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _quote(List<md.Node> nodes) {
    return Container(
      padding: EdgeInsetsDirectional.only(start: spacing.space2),
      decoration: BoxDecoration(
        border: BorderDirectional(
          start: BorderSide(
            color: colors.borderSubtle,
            width: spacing.spaceHalf,
          ),
        ),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: colors.onSurfaceMuted),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _MarkdownRenderer(
            colors: colors.copyWith(onSurface: colors.onSurfaceMuted),
            spacing: spacing,
            typography: typography,
            cardRadius: cardRadius,
            controlRadius: controlRadius,
            hairline: hairline,
            onTapLink: onTapLink,
            copyCodeLabel: copyCodeLabel,
            mermaidLabels: mermaidLabels,
            recognizers: recognizers,
          ).blocks(nodes),
        ),
      ),
    );
  }

  Widget _fence(md.Element pre) {
    final code = pre.children?.firstOrNull;
    final language = code is md.Element
        ? (code.attributes['class'] ?? '').replaceFirst('language-', '')
        : '';
    final text = pre.textContent;
    return _fenceFor(
      language,
      mermaidLabels,
      open: pre.attributes.containsKey('open'),
    ).build(
      language: language,
      code: text.endsWith('\n') ? text.substring(0, text.length - 1) : text,
      copyLabel: copyCodeLabel,
    );
  }

  Widget _table(md.Element table) {
    final rows = <md.Element>[];
    void collect(md.Element element) {
      for (final child in element.children ?? const <md.Node>[]) {
        if (child is! md.Element) continue;
        if (child.tag == 'tr') {
          rows.add(child);
        } else {
          collect(child);
        }
      }
    }

    collect(table);
    if (rows.isEmpty) return const SizedBox.shrink();
    final cells = <List<md.Element>>[
      for (final row in rows)
        (row.children ?? const <md.Node>[]).whereType<md.Element>().toList(),
    ];
    final columns = cells.fold<int>(
      0,
      (count, row) => row.length > count ? row.length : count,
    );
    final header = typography.labelLarge.copyWith(color: colors.onSurface);
    return _HorizontalScroll(
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder.all(color: colors.borderSubtle, width: hairline),
        children: <TableRow>[
          for (final row in cells)
            TableRow(
              children: <Widget>[
                for (var c = 0; c < columns; c++)
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: spacing.space2,
                      vertical: spacing.space1,
                    ),
                    child: c < row.length
                        ? _paragraph(
                            row[c].children ?? const <md.Node>[],
                            row[c].tag == 'th' ? header : _body,
                          )
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  List<InlineSpan> _inlines(List<md.Node> nodes, TextStyle style) {
    return <InlineSpan>[for (final node in nodes) _inline(node, style)];
  }

  InlineSpan _inline(md.Node node, TextStyle style) {
    if (node is md.Text) return TextSpan(text: node.text);
    if (node is! md.Element) return TextSpan(text: node.textContent);
    final children = node.children ?? const <md.Node>[];
    switch (node.tag) {
      case 'strong':
        final strong = style.copyWith(
          fontWeight: FontWeight.w600,
          fontVariations: const <FontVariation>[FontVariation.weight(600)],
        );
        return TextSpan(style: strong, children: _inlines(children, strong));
      case 'em':
        final em = style.copyWith(fontStyle: FontStyle.italic);
        return TextSpan(style: em, children: _inlines(children, em));
      case 'del':
        final del = style.copyWith(decoration: TextDecoration.lineThrough);
        return TextSpan(style: del, children: _inlines(children, del));
      case 'code':
        return WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: spacing.spaceHalf),
            decoration: BoxDecoration(
              color: colors.surface3,
              borderRadius: controlRadius,
              border: Border.all(color: colors.borderSubtle, width: hairline),
            ),
            // RichText already scales WidgetSpan children by the text scale.
            child: Text(
              node.textContent,
              textScaler: TextScaler.noScaling,
              style: typography.mono.copyWith(
                color: colors.onSurface,
                fontSize: style.fontSize,
                height: style.height,
              ),
            ),
          ),
        );
      case 'br':
        return const TextSpan(text: '\n');
      case 'a':
        final href = node.attributes['href'] ?? '';
        final tap = onTapLink;
        TapGestureRecognizer? recognizer;
        if (tap != null && href.isNotEmpty) {
          recognizer = TapGestureRecognizer()..onTap = () => tap(href);
          recognizers.add(recognizer);
        }
        final link = style.copyWith(
          decoration: TextDecoration.underline,
          decorationColor: style.color,
        );
        return TextSpan(
          text: node.textContent,
          style: link,
          recognizer: recognizer,
          mouseCursor: recognizer == null ? null : SystemMouseCursors.click,
        );
      case 'img':
        final alt = node.attributes['alt'] ?? '';
        final label = alt.trim().isNotEmpty
            ? alt
            : (node.attributes['src'] ?? '');
        return TextSpan(
          text: label,
          style: style.copyWith(color: colors.onSurfaceMuted),
        );
      case 'input':
        final checked = node.attributes.containsKey('checked');
        return WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: EdgeInsetsDirectional.only(end: spacing.space1),
            child: _TaskBox(checked: checked, colors: colors, spacing: spacing),
          ),
        );
      default:
        return TextSpan(children: _inlines(children, style));
    }
  }
}

class _TaskBox extends StatelessWidget {
  const new({
    required this.checked,
    required this.colors,
    required this.spacing,
  });

  final bool checked;
  final HiveColors colors;
  final HiveSpacing spacing;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      checked: checked,
      child: Container(
        width: spacing.space2,
        height: spacing.space2,
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          color: checked ? colors.onSurface : colors.surface3,
          shape: CircleBorder(
            side: BorderSide(
              color: checked ? colors.onSurface : colors.onSurfaceMuted,
              width: context.hiveElevation.hairline,
            ),
          ),
        ),
        child: checked
            ? HiveIcon(
                HiveIcons.check,
                size: spacing.space2 - spacing.spaceHalf,
                color: colors.background,
              )
            : null,
      ),
    );
  }
}

/// How a fenced block of one language is drawn. A new language adds a
/// subclass and a case to [_fenceFor].
abstract class _Fence {
  const new();

  Widget build({
    required String language,
    required String code,
    required String? copyLabel,
  });
}

/// Source code, highlighted when its language is known.
class _CodeFence extends _Fence {
  const new();

  @override
  Widget build({
    required String language,
    required String code,
    required String? copyLabel,
  }) => _CodeFenceView(language: language, code: code, copyLabel: copyLabel);
}

/// A Mermaid diagram with its source one tap away.
class _MermaidFence extends _Fence {
  const new(this.labels);

  final HiveMermaidLabels labels;

  @override
  Widget build({
    required String language,
    required String code,
    required String? copyLabel,
  }) => _MermaidFenceView(code: code, copyLabel: copyLabel, labels: labels);
}

_Fence _fenceFor(
  String language,
  HiveMermaidLabels? mermaidLabels, {
  required bool open,
}) => language == 'mermaid' && mermaidLabels != null && !open
    ? _MermaidFence(mermaidLabels)
    : const _CodeFence();

final LanguageRegistry _languages = allLanguagesRegistry();

/// The frame of a fenced block: a header with the language, [actions] and the
/// copy button, above [child].
class _FenceFrame extends StatefulWidget {
  const new({
    required this.language,
    required this.code,
    required this.copyLabel,
    required this.child,
    this.actions = const <Widget>[],
  });

  final String language;
  final String code;
  final String? copyLabel;
  final List<Widget> actions;
  final Widget child;

  @override
  State<_FenceFrame> createState() => _FenceFrameState();
}

class _FenceFrameState extends State<_FenceFrame> {
  Timer? _confirmation;
  bool _copied = false;

  @override
  void dispose() {
    _confirmation?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    setState(() => _copied = true);
    _confirmation?.cancel();
    _confirmation = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final hairline = context.hiveElevation.hairline;
    final copyLabel = widget.copyLabel;
    final showHeader =
        widget.language.isNotEmpty ||
        copyLabel != null ||
        widget.actions.isNotEmpty;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface2,
        borderRadius: context.hiveRadii.card,
        border: Border.all(color: colors.borderSubtle, width: hairline),
      ),
      child: ClipRRect(
        borderRadius: context.hiveRadii.card,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (showHeader) ...<Widget>[
              Padding(
                padding: EdgeInsetsDirectional.only(
                  start: spacing.space2,
                  end: spacing.space1,
                  top: spacing.space1,
                  bottom: spacing.space1,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: spacing.space4),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          widget.language,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: typography.label.copyWith(
                            color: colors.onSurfaceMuted,
                          ),
                        ),
                      ),
                      ...widget.actions,
                      if (copyLabel != null)
                        HiveIconButton(
                          icon: _copied ? HiveIcons.check : HiveIcons.copy,
                          semanticLabel: copyLabel,
                          size: HiveButtonSize.small,
                          onPressed: _copy,
                        ),
                    ],
                  ),
                ),
              ),
              SizedBox(
                height: hairline,
                child: ColoredBox(color: colors.borderSubtle),
              ),
            ],
            widget.child,
          ],
        ),
      ),
    );
  }
}

class _CodeFenceView extends StatelessWidget {
  const new({
    required this.language,
    required this.code,
    required this.copyLabel,
    this.actions = const <Widget>[],
  });

  final String language;
  final String code;
  final String? copyLabel;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => _FenceFrame(
    language: language,
    code: code,
    copyLabel: copyLabel,
    actions: actions,
    child: _CodeBody(language: language, code: code),
  );
}

class _CodeBody extends StatefulWidget {
  const new({required this.language, required this.code});

  final String language;
  final String code;

  @override
  State<_CodeBody> createState() => _CodeBodyState();
}

class _CodeBodyState extends State<_CodeBody> {
  // Kept across streamed chunks so only the changed lines are re-scanned.
  IncrementalHighlighter? _highlighter;

  @override
  void initState() {
    super.initState();
    _highlighter = _highlighterFor(widget.language, widget.code);
  }

  @override
  void didUpdateWidget(_CodeBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.language != widget.language) {
      _highlighter = _highlighterFor(widget.language, widget.code);
    } else {
      _highlighter?.update(widget.code);
    }
  }

  static IncrementalHighlighter? _highlighterFor(String language, String code) {
    final grammar = _languages.lookup(language);
    return grammar == null
        ? null
        : IncrementalHighlighter(language: grammar, text: code);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final syntax = HiveSyntaxColors.from(colors);
    final mono = context.hiveTypography.mono.copyWith(color: syntax.plain);
    final result = _highlighter?.result;
    return _HorizontalScroll(
      padding: EdgeInsets.all(spacing.space2),
      child: HiveStreamedText(
        TextSpan(
          style: mono,
          children: result == null
              ? <InlineSpan>[TextSpan(text: widget.code)]
              : <InlineSpan>[
                  for (final token in result.tokens)
                    TextSpan(
                      text: token.text,
                      style: TextStyle(color: syntax.colorFor(token.scopes)),
                    ),
                ],
        ),
      ),
    );
  }
}

class _MermaidFenceView extends StatefulWidget {
  const new({
    required this.code,
    required this.copyLabel,
    required this.labels,
  });

  final String code;
  final String? copyLabel;
  final HiveMermaidLabels labels;

  @override
  State<_MermaidFenceView> createState() => _MermaidFenceViewState();
}

class _MermaidFenceViewState extends State<_MermaidFenceView> {
  // Built once per brightness: the package re-renders when the theme object
  // changes.
  MermaidTheme? _theme;
  Brightness? _brightness;
  bool _showSource = false;
  bool _failed = false;

  @override
  void didUpdateWidget(_MermaidFenceView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.code != widget.code) _failed = false;
  }

  MermaidTheme _themeFor(HiveColors colors, HiveTypography typography) {
    if (_brightness != colors.brightness || _theme == null) {
      _brightness = colors.brightness;
      _theme = hiveMermaidTheme(colors, typography);
    }
    return _theme!;
  }

  Widget _failedSource() {
    if (!_failed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _failed = true);
      });
    }
    return _CodeBody(language: 'mermaid', code: widget.code);
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return _CodeFenceView(
        language: 'mermaid',
        code: widget.code,
        copyLabel: widget.copyLabel,
      );
    }
    final labels = widget.labels;
    final toggle = HiveIconButton(
      icon: _showSource ? HiveIcons.watch : HiveIcons.terminal,
      semanticLabel: _showSource ? labels.showDiagram : labels.showSource,
      size: HiveButtonSize.small,
      onPressed: () => setState(() => _showSource = !_showSource),
    );
    if (_showSource) {
      return _CodeFenceView(
        language: 'mermaid',
        code: widget.code,
        copyLabel: widget.copyLabel,
        actions: <Widget>[toggle],
      );
    }
    final spacing = context.hiveSpacing;
    return _FenceFrame(
      language: 'mermaid',
      code: widget.code,
      copyLabel: widget.copyLabel,
      actions: <Widget>[toggle],
      child: LayoutBuilder(
        builder: (context, constraints) => _HorizontalScroll(
          padding: EdgeInsets.all(spacing.space2),
          // A diagram that fits is centered; a wide one scrolls.
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: constraints.maxWidth - spacing.space4,
            ),
            // The source stays reachable: it is the semantics value.
            child: Semantics(
              label: labels.diagram,
              value: widget.code,
              excludeSemantics: true,
              child: Center(
                child: MermaidDiagram(
                  source: widget.code,
                  theme: _themeFor(context.hiveColors, context.hiveTypography),
                  keepLastGoodSceneOnError: false,
                  errorBuilder: (context, error) => _failedSource(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A horizontal scroll view with a visible scrollbar.
///
/// Only when the content overflows does it take keyboard focus (so the arrow
/// keys scroll it, with a focus ring) and reserve room under the content for
/// the scrollbar; content that fits keeps its size and is not a tab stop.
class _HorizontalScroll extends StatefulWidget {
  const new({required this.child, this.padding = EdgeInsets.zero});

  final Widget child;
  final EdgeInsets padding;

  @override
  State<_HorizontalScroll> createState() => _HorizontalScrollState();
}

class _HorizontalScrollState extends State<_HorizontalScroll> {
  final ScrollController _controller = ScrollController();
  bool _overflows = false;
  bool _focused = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _onMetrics(ScrollMetricsNotification notification) {
    final overflows = notification.metrics.maxScrollExtent > 0;
    if (overflows != _overflows) {
      // Metrics arrive during layout; rebuild after it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _overflows = overflows);
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final room = _overflows ? context.hiveSpacing.space1 : 0.0;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: _onMetrics,
      child: Container(
        foregroundDecoration: BoxDecoration(
          borderRadius: context.hiveRadii.control,
          border: _focused && _overflows
              ? Border.all(
                  color: colors.focusRing,
                  width: context.hiveElevation.focusRingWidth,
                )
              : null,
        ),
        child: Scrollbar(
          controller: _controller,
          thumbVisibility: true,
          child: SingleChildScrollView(
            controller: _controller,
            scrollDirection: Axis.horizontal,
            padding: widget.padding + EdgeInsets.only(bottom: room),
            child: Focus(
              canRequestFocus: _overflows,
              onFocusChange: (focused) => setState(() => _focused = focused),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}
