part of '../hive_transcript_view.dart';

/// A centered [label] between two subtle hairlines marking a session or
/// harness boundary.
///
/// With [markdown] the label is a button that opens it below the line.
final class HiveTranscriptDivider extends HiveTranscriptBlock {
  /// Creates a transcript divider block.
  const new({
    required super.id,
    required this.label,
    this.markdown,
    this.running = false,
  });

  /// Localized divider label.
  final String label;

  /// Markdown opened by the label. Omitted when null.
  final String? markdown;

  /// Whether what the divider marks is still happening, which shows a spinner
  /// and announces the label.
  final bool running;

  @override
  Widget _buildBlock(BuildContext context, _BlockScope scope) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final hairlineHeight = context.hiveElevation.hairline;

    Widget line() =>
        Container(height: hairlineHeight, color: colors.borderSubtle);

    final content = markdown;
    final expanded = content != null && scope.isExpanded(id);
    final text = HiveTooltip(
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
    );

    final divider = Padding(
      padding: EdgeInsets.symmetric(vertical: spacing.space1),
      child: Row(
        children: <Widget>[
          Expanded(child: line()),
          SizedBox(width: spacing.space2),
          Flexible(
            child: content != null
                ? _button(context, scope, text, expanded: expanded)
                : running
                ? Semantics(
                    liveRegion: true,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        HiveSpinner(
                          size: spacing.space2,
                          color: colors.onSurfaceMuted,
                        ),
                        SizedBox(width: spacing.space1),
                        Flexible(child: text),
                      ],
                    ),
                  )
                : text,
          ),
          SizedBox(width: spacing.space2),
          Expanded(child: line()),
        ],
      ),
    );
    if (!expanded) return divider;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        divider,
        Container(
          padding: EdgeInsets.all(spacing.space2),
          decoration: BoxDecoration(
            borderRadius: context.hiveRadii.control,
            border: Border.all(
              color: colors.borderSubtle,
              width: hairlineHeight,
            ),
          ),
          child: _CutText(
            text: content,
            showAll: scope.isShowAll(id),
            labels: scope.labels,
            onToggleShowAll: () => scope.toggleShowAll(id),
            builder: (context, visible) => HiveMarkdownView(
              data: visible,
              selectable: false,
              copyCodeLabel: scope.labels.copyCode,
              mermaidLabels: scope.labels.mermaid,
            ),
          ),
        ),
      ],
    );
  }

  Widget _button(
    BuildContext context,
    _BlockScope scope,
    Widget text, {
    required bool expanded,
  }) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final motion = context.hiveMotion;
    final radius = context.hiveRadii.control;
    return HiveInteraction(
      semanticLabel: label,
      expanded: expanded,
      onPressed: () => scope.toggleExpanded(id),
      builder: (context, states) => HiveFocusRing(
        focused: states.contains(WidgetState.focused),
        shape: RoundedRectangleBorder(borderRadius: radius),
        child: AnimatedContainer(
          duration: motion.resolve(context, motion.short),
          curve: motion.standardCurve,
          padding: EdgeInsets.all(spacing.space1),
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
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Flexible(child: text),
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
  }
}
