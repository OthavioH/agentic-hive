part of '../hive_transcript_view.dart';

/// A centered [label] between two subtle hairlines marking a session or
/// harness boundary.
final class HiveTranscriptDivider extends HiveTranscriptBlock {
  /// Creates a transcript divider block.
  const new({required super.id, required this.label});

  /// Localized divider label.
  final String label;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final hairlineHeight = context.hiveElevation.hairline;

    Widget line() =>
        Container(height: hairlineHeight, color: colors.borderSubtle);

    return Padding(
      padding: EdgeInsets.symmetric(vertical: spacing.space1),
      child: Row(
        children: <Widget>[
          Expanded(child: line()),
          SizedBox(width: spacing.space2),
          Flexible(
            child: HiveTooltip(
              message: label,
              child: Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.hiveTypography.label.copyWith(
                  color: colors.onSurfaceMuted,
                ),
              ),
            ),
          ),
          SizedBox(width: spacing.space2),
          Expanded(child: line()),
        ],
      ),
    );
  }
}
