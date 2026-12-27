part of '../hive_transcript_view.dart';

class _Disclosure extends StatelessWidget {
  const new({
    required this.title,
    required this.expanded,
    required this.onToggle,
    this.body,
    this.belowHeader,
    this.icon,
    this.subtitle,
    this.subtitleStyle,
    this.semanticNote,
    this.status,
    this.dense = false,
    this.busy = false,
  });

  final HiveIconData? icon;
  final String title;
  final String? subtitle;
  final TextStyle? subtitleStyle;
  final _ToolStatus? status;

  /// Said by a screen reader before [subtitle], for what only the layout shows.
  final String? semanticNote;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget? body;

  /// Content shown directly under the header even while collapsed.
  final Widget? belowHeader;
  final bool dense;

  /// Whether a spinner takes the place of [icon].
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final motion = context.hiveMotion;
    final radius = context.hiveRadii.control;
    final leading = icon;
    final preview = subtitle;
    final status = this.status;

    final titleWidget = HiveTooltip(
      message: title,
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: (dense ? typography.label : typography.labelLarge).copyWith(
          color: colors.onSurface,
        ),
      ),
    );
    final previewWidget = preview == null
        ? null
        : HiveTooltip(
            message: preview,
            child: Text(
              preview,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: (subtitleStyle ?? typography.bodySmall).copyWith(
                color: colors.onSurfaceMuted,
              ),
            ),
          );

    final header = HiveInteraction(
      semanticLabel: title,
      semanticValue: status == null && semanticNote == null
          ? preview
          : <String>[?semanticNote, ?preview, ?status?.label].join(', '),
      expanded: expanded,
      onPressed: onToggle,
      builder: (context, states) => HiveFocusRing(
        focused: states.contains(WidgetState.focused),
        shape: RoundedRectangleBorder(borderRadius: radius),
        child: AnimatedContainer(
          duration: motion.resolve(context, motion.short),
          curve: motion.standardCurve,
          padding: dense
              ? EdgeInsets.symmetric(
                  horizontal: spacing.space2,
                  vertical: spacing.space1,
                )
              : EdgeInsets.all(spacing.space2),
          decoration: BoxDecoration(
            borderRadius: radius,
            color: hiveStateLayer(
              base: colors.surface1.withValues(alpha: 0),
              foreground: colors.onSurface,
              states: states,
              colors: colors,
            ),
          ),
          child: Row(
            children: <Widget>[
              if (busy || leading != null) ...<Widget>[
                if (busy)
                  HiveSpinner(
                    size: spacing.space2,
                    color: colors.onSurfaceMuted,
                  )
                else
                  HiveIcon(
                    leading!,
                    size: spacing.space2,
                    color: colors.onSurfaceMuted,
                  ),
                SizedBox(width: spacing.space1),
              ],
              if (dense) ...<Widget>[
                if (previewWidget != null) ...<Widget>[
                  Expanded(
                    child: Row(
                      children: <Widget>[
                        Flexible(child: titleWidget),
                        SizedBox(width: spacing.space1),
                        // A target is longer than the short name before it.
                        Flexible(
                          flex: subtitleStyle == null ? 1 : 4,
                          child: previewWidget,
                        ),
                      ],
                    ),
                  ),
                ] else
                  Expanded(child: titleWidget),
              ] else
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[titleWidget, ?previewWidget],
                  ),
                ),
              if (status != null) ...<Widget>[
                SizedBox(width: spacing.space1),
                status,
              ],
              SizedBox(width: spacing.space1),
              AnimatedRotation(
                turns: expanded ? 0.5 : 0,
                duration: motion.resolve(context, motion.medium),
                curve: motion.standardCurve,
                child: HiveIcon(
                  HiveIcons.chevronDown,
                  size: spacing.space2,
                  color: colors.onSurfaceMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(
          color: colors.borderSubtle,
          width: context.hiveElevation.hairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          header,
          if (belowHeader != null)
            Padding(
              padding: EdgeInsets.fromLTRB(
                spacing.space2,
                0,
                spacing.space2,
                expanded && body != null ? spacing.space1 : spacing.space2,
              ),
              child: belowHeader,
            ),
          if (expanded && body != null)
            Padding(
              padding: EdgeInsets.fromLTRB(
                spacing.space2,
                0,
                spacing.space2,
                spacing.space2,
              ),
              child: body,
            ),
        ],
      ),
    );
  }
}
