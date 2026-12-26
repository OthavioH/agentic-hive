part of '../hive_transcript_view.dart';

/// An inline error block rendered as a compact danger [HiveBanner].
final class HiveTranscriptError extends HiveTranscriptBlock {
  /// Creates an error block.
  const new({required super.id, required this.message});

  /// Error message.
  final String message;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    return _CutText(
      text: message,
      showAll: scope.isShowAll(id),
      labels: scope.labels,
      onToggleShowAll: () => scope.toggleShowAll(id),
      builder: (context, visible) => HiveBanner(
        tone: HiveFeedbackTone.danger,
        title: scope.labels.error,
        message: visible,
        density: HiveBannerDensity.compact,
      ),
    );
  }
}
