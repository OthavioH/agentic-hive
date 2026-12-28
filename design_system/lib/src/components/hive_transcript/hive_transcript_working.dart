part of '../hive_transcript_view.dart';

/// Status line shown while an agent turn runs, announced as a live region.
final class HiveTranscriptWorking extends HiveTranscriptBlock {
  /// Creates a status line.
  const new({required super.id, required this.label});

  /// Localized status, such as `Working`.
  final String label;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: spacing.space2,
          vertical: spacing.space1,
        ),
        child: Row(
          children: <Widget>[
            HiveSpinner(size: spacing.space2, color: colors.onSurfaceMuted),
            SizedBox(width: spacing.space1),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.hiveTypography.label.copyWith(
                  color: colors.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
