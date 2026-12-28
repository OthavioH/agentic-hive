part of '../hive_transcript_view.dart';

/// An agent Markdown message (always open).
final class HiveTranscriptMessage extends HiveTranscriptBlock {
  /// Creates a Markdown message block.
  const new({
    required super.id,
    required this.markdown,
    this.streaming = false,
  });

  /// The Markdown source.
  final String markdown;

  /// Whether the text is still arriving, so the words it gains fade in. Text
  /// that was on screen, or in the transcript when it opened, never fades.
  final bool streaming;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    return _CutText(
      text: markdown,
      showAll: scope.isShowAll(id),
      labels: scope.labels,
      onToggleShowAll: () => scope.toggleShowAll(id),
      builder: (context, visible) => _StreamedMarkdown(
        visible: visible,
        streaming: streaming,
        isNew: scope.isNew(id),
        showAll: scope.isShowAll(id),
        copyCodeLabel: scope.labels.copyCode,
        mermaidLabels: scope.labels.mermaid,
        onTapLink: scope.onTapLink,
      ),
    );
  }
}

class _StreamedMarkdown extends StatefulWidget {
  const new({
    required this.visible,
    required this.streaming,
    required this.isNew,
    required this.showAll,
    required this.copyCodeLabel,
    required this.mermaidLabels,
    this.onTapLink,
  });

  final String visible;
  final bool streaming;
  final bool isNew;
  final bool showAll;
  final String? copyCodeLabel;
  final HiveMermaidLabels? mermaidLabels;
  final ValueChanged<String>? onTapLink;

  @override
  State<_StreamedMarkdown> createState() => _StreamedMarkdownState();
}

class _StreamedMarkdownState extends State<_StreamedMarkdown> {
  late String? _shown = widget.streaming && widget.isNew ? '' : null;

  @override
  void didUpdateWidget(_StreamedMarkdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    _shown = widget.streaming && widget.showAll == oldWidget.showAll
        ? oldWidget.visible
        : null;
  }

  @override
  Widget build(BuildContext context) => HiveStreamedTextScope(
    shown: _shown,
    child: HiveMarkdownView(
      data: widget.visible,
      selectable: false,
      onTapLink: widget.onTapLink,
      copyCodeLabel: widget.copyCodeLabel,
      mermaidLabels: widget.mermaidLabels,
    ),
  );
}
