part of '../hive_transcript_view.dart';

/// An agent thinking/reasoning block (collapsed by default).
final class HiveTranscriptThinking extends HiveTranscriptBlock {
  /// Creates a thinking block.
  const new({required super.id, required this.text});

  /// The thinking text.
  final String text;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    return _Disclosure(
      icon: HiveIcons.thinking,
      title: scope.labels.thinking,
      expanded: scope.isExpanded(id),
      onToggle: () => scope.toggleExpanded(id),
      body: _CutText(
        text: text,
        showAll: scope.isShowAll(id),
        labels: scope.labels,
        onToggleShowAll: () => scope.toggleShowAll(id),
        builder: (context, visible) => Text(
          visible,
          style: context.hiveTypography.body.copyWith(
            color: context.hiveColors.onSurfaceMuted,
          ),
        ),
      ),
    );
  }
}
