part of '../hive_transcript_view.dart';

/// A permission request card prompting the user to approve or reject an action.
final class HiveTranscriptPermissionRequest extends HiveTranscriptBlock {
  /// Creates a permission request block.
  const new({
    required super.id,
    required this.title,
    required this.statusLabel,
    this.command,
    this.actions = const <Widget>[],
  });

  /// Request title, such as `Claude Code wants to run a command`.
  final String title;

  /// Live-region status line, such as `Waiting for your approval`.
  final String statusLabel;

  /// Optional command or payload shown in a [HiveCodeBlock].
  final String? command;

  /// Caller-built action buttons, laid out in a wrapping row.
  final List<Widget> actions;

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
          color: colors.warning,
          width: context.hiveElevation.hairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            title,
            style: typography.labelLarge.copyWith(color: colors.onSurface),
          ),
          if (command != null) ...<Widget>[
            SizedBox(height: spacing.space1),
            HiveCodeBlock(code: command!, maxHeight: spacing.space8 * 3),
          ],
          if (actions.isNotEmpty) ...<Widget>[
            SizedBox(height: spacing.space2),
            Wrap(
              spacing: spacing.space1,
              runSpacing: spacing.space1,
              children: actions,
            ),
          ],
          SizedBox(height: spacing.space1),
          Semantics(
            liveRegion: true,
            child: Row(
              children: <Widget>[
                HiveIcon(
                  HiveIcons.clock,
                  size: spacing.space2,
                  color: colors.warning,
                ),
                SizedBox(width: spacing.space1),
                Expanded(
                  child: Text(
                    statusLabel,
                    style: typography.bodySmall.copyWith(
                      color: colors.onSurfaceMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
