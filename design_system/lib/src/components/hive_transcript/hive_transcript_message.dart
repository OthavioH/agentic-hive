part of '../hive_transcript_view.dart';

/// An agent Markdown message (always open).
final class HiveTranscriptMessage extends HiveTranscriptBlock {
  /// Creates a Markdown message block.
  const new({required super.id, required this.markdown});

  /// The Markdown source.
  final String markdown;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    return _CutText(
      text: markdown,
      showAll: scope.isShowAll(id),
      labels: scope.labels,
      onToggleShowAll: () => scope.toggleShowAll(id),
      builder: (context, visible) => HiveMarkdownView(
        data: visible,
        selectable: false,
        copyCodeLabel: scope.labels.copyCode,
      ),
    );
  }
}
