part of '../hive_transcript_view.dart';

/// Author header for an agent turn in a chat transcript.
final class HiveTranscriptTurnAuthor extends HiveTranscriptBlock {
  /// Creates an agent turn author block.
  const new({
    required super.id,
    required this.visual,
    required this.harnessName,
    this.settingsLabel,
  });

  /// Harness or node visual shown in the avatar.
  final NodeVisual visual;

  /// Localized harness name used as the avatar's semantics label.
  final String harnessName;

  /// Optional caller-formatted settings summary, such as
  /// `Claude Code · claude-opus-5-5 · High`. Omitted when null.
  final String? settingsLabel;

  @override
  double _gapBefore(HiveSpacing spacing) => spacing.space3;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    final spacing = context.hiveSpacing;
    final label = settingsLabel;

    return Padding(
      padding: EdgeInsets.only(bottom: spacing.space1),
      child: Row(
        children: <Widget>[
          Semantics(
            container: true,
            child: HiveAgentAvatar(
              visual: visual,
              semanticLabel: harnessName,
              size: HiveAvatarSize.xSmall,
            ),
          ),
          if (label != null) ...<Widget>[
            SizedBox(width: spacing.space1),
            Flexible(
              child: HiveTooltip(
                message: label,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.hiveTypography.label.copyWith(
                    color: context.hiveColors.onSurfaceMuted,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
