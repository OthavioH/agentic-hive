part of '../hive_transcript_view.dart';

/// A single metric chip displayed on a [HiveTranscriptFinalResult].
@immutable
class HiveTranscriptMetric {
  /// Creates a metric with a [label] and formatted [value].
  const new({required this.label, required this.value});

  /// Metric name, such as `Duration` or `Cost`.
  final String label;

  /// Formatted metric value, such as `12s` or `$0.04`.
  final String value;
}

/// The terminal outcome of a run or turn, with optional metric chips.
final class HiveTranscriptFinalResult extends HiveTranscriptBlock {
  /// Creates a final result block.
  const new({
    required super.id,
    required this.statusLabel,
    required this.tone,
    this.metrics = const <HiveTranscriptMetric>[],
  });

  /// Human-readable status, such as `Succeeded` or `Failed`.
  final String statusLabel;

  /// Visual tone for the leading status icon.
  final HiveFeedbackTone tone;

  /// Optional metrics; no chips are rendered when empty.
  final List<HiveTranscriptMetric> metrics;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    return Container(
      padding: EdgeInsets.all(spacing.space2),
      decoration: BoxDecoration(
        color: colors.surface2,
        borderRadius: context.hiveRadii.card,
        border: Border.all(
          color: colors.borderSubtle,
          width: context.hiveElevation.hairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              HiveIcon(
                tone.icon,
                size: spacing.space2,
                color: tone.color(colors),
              ),
              SizedBox(width: spacing.space1),
              Expanded(
                child: Text(
                  statusLabel,
                  style: typography.labelLarge.copyWith(
                    color: colors.onSurface,
                  ),
                ),
              ),
            ],
          ),
          if (metrics.isNotEmpty) ...<Widget>[
            SizedBox(height: spacing.space1),
            Wrap(
              spacing: spacing.space1,
              runSpacing: spacing.space1,
              children: <Widget>[
                for (final metric in metrics)
                  HiveChip.readOnly(label: '${metric.label}: ${metric.value}'),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
