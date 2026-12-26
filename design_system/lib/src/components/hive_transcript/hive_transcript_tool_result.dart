part of '../hive_transcript_view.dart';

/// Output returned by a tool call (collapsed by default, mono body).
final class HiveTranscriptToolResult extends HiveTranscriptBlock {
  /// Creates a tool result block.
  const new({required super.id, required this.text});

  /// The tool result text.
  final String text;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    return _Disclosure(
      title: scope.labels.toolResult,
      expanded: scope.isExpanded(id),
      onToggle: () => scope.toggleExpanded(id),
      body: _CutText(
        text: text,
        showAll: scope.isShowAll(id),
        labels: scope.labels,
        onToggleShowAll: () => scope.toggleShowAll(id),
        builder: (context, visible) => Text(
          visible,
          style: context.hiveTypography.mono.copyWith(
            color: context.hiveColors.onSurface,
          ),
        ),
      ),
    );
  }
}
