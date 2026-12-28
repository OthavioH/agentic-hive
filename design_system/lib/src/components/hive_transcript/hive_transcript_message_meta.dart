part of '../hive_transcript_view.dart';

/// Optional metadata (timestamp and copy action) for a transcript message or
/// agent turn.
@immutable
class HiveTranscriptMessageMeta {
  /// Creates message metadata with pre-formatted [time] and [fullDateTime].
  const new({
    required this.time,
    required this.fullDateTime,
    required this.copyLabel,
    required this.onCopy,
  });

  /// Local wall-clock time, such as `2:34 PM`.
  final String time;

  /// Full date and time for the tooltip and semantics, such as
  /// `Tuesday, December 8, 2026 at 2:34 PM`.
  final String fullDateTime;

  /// Tooltip and semantics label for the copy button, such as `Copy message`.
  final String copyLabel;

  /// Called when the copy button is activated.
  final VoidCallback onCopy;
}

class _MetaRow extends StatelessWidget {
  const new({required this.meta, required this.alignEnd});

  final HiveTranscriptMessageMeta meta;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;

    return Align(
      alignment: alignEnd
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Semantics(
            container: true,
            child: HiveTooltip(
              message: meta.copyLabel,
              child: HiveIconButton(
                icon: HiveIcons.copy,
                semanticLabel: meta.copyLabel,
                size: HiveButtonSize.small,
                onPressed: meta.onCopy,
              ),
            ),
          ),
          SizedBox(width: spacing.spaceHalf),
          HiveTooltip(
            message: meta.fullDateTime,
            child: Semantics(
              label: meta.fullDateTime,
              excludeSemantics: true,
              child: Text(
                meta.time,
                style: typography.bodySmall.copyWith(
                  color: colors.onSurfaceMuted,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
