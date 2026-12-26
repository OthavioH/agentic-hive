part of '../hive_transcript_view.dart';

/// Progress status of a [HiveTranscriptPlanItem].
enum HiveTranscriptPlanStatus {
  /// Step has not started yet.
  pending(HiveIcons.clock, _planPendingColor),

  /// Step is currently running.
  inProgress(HiveIcons.play, _planInProgressColor),

  /// Step has finished.
  completed(HiveIcons.check, _planCompletedColor);

  new(this.icon, this.iconColor);

  /// Leading status icon.
  final HiveIconData icon;

  /// Resolves the icon color from [HiveColors]; never used for text.
  final HiveColorRole iconColor;
}

Color _planPendingColor(HiveColors c) => c.onSurfaceMuted;
Color _planInProgressColor(HiveColors c) => c.statusRunning;
Color _planCompletedColor(HiveColors c) => c.success;

/// A single step inside a [HiveTranscriptPlan].
@immutable
class HiveTranscriptPlanItem {
  /// Creates a plan step with its [text], [status], and localized
  /// [statusLabel].
  const new({
    required this.text,
    required this.status,
    required this.statusLabel,
  });

  /// Step description.
  final String text;

  /// Current status of the step.
  final HiveTranscriptPlanStatus status;

  /// Localized status label used for tooltip and semantics, e.g. `Completed`.
  final String statusLabel;
}

/// A checklist of plan steps rendered inside a `surface2` card.
final class HiveTranscriptPlan extends HiveTranscriptBlock {
  /// Creates a plan checklist block.
  const new({required super.id, required this.title, required this.items});

  /// Localized card title.
  final String title;

  /// Ordered plan items; an empty list renders [title] only.
  final List<HiveTranscriptPlanItem> items;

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
          Text(
            title,
            style: typography.labelLarge.copyWith(color: colors.onSurface),
          ),
          for (final item in items) ...<Widget>[
            SizedBox(height: spacing.space1),
            Semantics(
              container: true,
              label: '${item.statusLabel}: ${item.text}',
              child: ExcludeSemantics(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    HiveTooltip(
                      message: item.statusLabel,
                      child: HiveIcon(
                        item.status.icon,
                        size: spacing.space2,
                        color: item.status.iconColor(colors),
                      ),
                    ),
                    SizedBox(width: spacing.space1),
                    Expanded(
                      child: Text(
                        item.text,
                        style: typography.body.copyWith(
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
