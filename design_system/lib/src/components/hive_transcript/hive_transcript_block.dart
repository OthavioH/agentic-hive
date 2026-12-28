part of '../hive_transcript_view.dart';

/// One entry in a [HiveTranscriptView].
///
/// Each subclass draws itself via [_buildBlock]; the view never switches on
/// the block type.
@immutable
sealed class HiveTranscriptBlock {
  /// Creates a transcript block with a stable [id].
  const new({required this.id});

  /// Stable identifier used to update streamed blocks in place and preserve
  /// per-block UI state (expanded and show-all).
  final String id;

  double _gapBefore(HiveSpacing spacing) => spacing.space1;

  Widget _buildBlock(BuildContext context, _BlockScope scope);
}

class _BlockScope {
  const new({
    required this.labels,
    required this.isNew,
    required this.isExpanded,
    required this.toggleExpanded,
    required this.isShowAll,
    required this.toggleShowAll,
    this.onTapLink,
  });

  final HiveTranscriptLabels labels;

  /// Whether the block arrived with the update being shown, while the view was
  /// already open.
  final bool Function(String id) isNew;
  final bool Function(String id) isExpanded;
  final ValueChanged<String> toggleExpanded;
  final bool Function(String id) isShowAll;
  final ValueChanged<String> toggleShowAll;

  /// Called when a Markdown link inside a transcript message is activated.
  final ValueChanged<String>? onTapLink;
}
