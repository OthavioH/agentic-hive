part of '../hive_transcript_view.dart';

/// A summary card listing file paths edited during a turn.
final class HiveTranscriptEditedFiles extends HiveTranscriptBlock {
  /// Creates an edited-files summary block.
  const new({required super.id, required this.title, required this.paths});

  /// Localized card title.
  final String title;

  /// Edited file paths; an empty list renders the header only.
  final List<String> paths;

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
                HiveIcons.edit,
                size: spacing.space2,
                color: colors.onSurfaceMuted,
              ),
              SizedBox(width: spacing.space1),
              Expanded(
                child: Text(
                  title,
                  style: typography.labelLarge.copyWith(
                    color: colors.onSurface,
                  ),
                ),
              ),
            ],
          ),
          if (paths.isNotEmpty) ...<Widget>[
            SizedBox(height: spacing.space1),
            for (final path in paths)
              _PathLine(path: path, color: colors.onSurface),
          ],
        ],
      ),
    );
  }
}
