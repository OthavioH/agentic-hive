import 'package:design_system/src/foundation/hive_interaction.dart';
import 'package:design_system/src/foundation/hive_tooltip.dart';
import 'package:design_system/src/icons/hive_icons.dart';
import 'package:design_system/src/tokens/hive_colors.dart';
import 'package:design_system/src/tokens/hive_tokens_context.dart';
import 'package:material_ui/material_ui.dart';

/// Progress status of a [HiveTaskItem].
enum HiveTaskStatus {
  /// Task has not started yet.
  pending(HiveIcons.clock, _taskPendingColor),

  /// Task is currently in progress.
  inProgress(HiveIcons.play, _taskInProgressColor),

  /// Task has finished.
  completed(HiveIcons.check, _taskCompletedColor);

  new(this.icon, this.iconColor);

  /// Leading status icon.
  final HiveIconData icon;

  /// Resolves the icon color from [HiveColors]; never used for text.
  final HiveColorRole iconColor;
}

Color _taskPendingColor(HiveColors c) => c.onSurfaceMuted;
Color _taskInProgressColor(HiveColors c) => c.statusRunning;
Color _taskCompletedColor(HiveColors c) => c.success;

/// A single task inside a [HiveTaskList].
@immutable
class HiveTaskItem {
  /// Creates a task item with its [text], [status], and localized
  /// [statusLabel].
  const new({
    required this.text,
    required this.status,
    required this.statusLabel,
  });

  /// Task description.
  final String text;

  /// Current progress status of the task.
  final HiveTaskStatus status;

  /// Localized status label used for tooltip and semantics, e.g. `Completed`.
  final String statusLabel;
}

/// A `surface1` card above the chat composer showing the current task and
/// progress on one line, expanding to the full list with completed items
/// struck through.
///
/// Give it a bounded height when space is limited: the whole card scrolls when
/// its expanded list does not fit. Uncontrolled by default
/// ([initiallyExpanded]); pass [expanded] to control it.
class HiveTaskList extends StatefulWidget {
  /// Creates a collapsible task list card.
  const new({
    required this.currentTask,
    required this.currentStatus,
    required this.progress,
    required this.items,
    this.semanticLabel,
    this.initiallyExpanded = false,
    this.expanded,
    this.onExpansionChanged,
    this.statesController,
    this.focusNode,
    super.key,
  });

  /// One-line description of the active or next task shown in the header.
  final String currentTask;

  /// Status of [currentTask], controlling the leading header icon.
  final HiveTaskStatus currentStatus;

  /// Progress indicator text shown before the chevron, e.g. `1/3`.
  final String progress;

  /// Ordered task items shown when expanded.
  final List<HiveTaskItem> items;

  /// Optional override for the header toggle's semantics label.
  final String? semanticLabel;

  /// Initial state when uncontrolled.
  final bool initiallyExpanded;

  /// Controlled state; null leaves the list uncontrolled.
  final bool? expanded;

  /// Called with the new state when the header is activated.
  final ValueChanged<bool>? onExpansionChanged;

  /// Optional external states of the header for static previews.
  final WidgetStatesController? statesController;

  /// Optional focus node of the header.
  final FocusNode? focusNode;

  @override
  State<HiveTaskList> createState() => _HiveTaskListState();
}

class _HiveTaskListState extends State<HiveTaskList> {
  late bool _expandedState = widget.expanded ?? widget.initiallyExpanded;
  late bool _bodyVisible = _expanded;

  bool get _expanded => widget.expanded ?? _expandedState;

  @override
  void didUpdateWidget(HiveTaskList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_expanded) _bodyVisible = true;
  }

  void _toggle() {
    final next = !_expanded;
    setState(() {
      _expandedState = next;
      if (next) _bodyVisible = true;
    });
    widget.onExpansionChanged?.call(next);
  }

  void _onAnimationEnd() {
    if (!_expanded && _bodyVisible) setState(() => _bodyVisible = false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final motion = context.hiveMotion;
    final duration = motion.resolve(context, motion.medium);
    final expanded = _expanded;
    final radius = context.hiveRadii.card;
    if (!expanded && _bodyVisible && duration == Duration.zero) {
      _bodyVisible = false;
    }

    final header = HiveInteraction(
      semanticLabel:
          widget.semanticLabel ?? '${widget.currentTask}, ${widget.progress}',
      expanded: expanded,
      onPressed: _toggle,
      statesController: widget.statesController,
      focusNode: widget.focusNode,
      builder: (context, states) => HiveFocusRing(
        focused: states.contains(WidgetState.focused),
        shape: RoundedRectangleBorder(borderRadius: radius),
        child: AnimatedContainer(
          duration: motion.resolve(context, motion.short),
          curve: motion.standardCurve,
          constraints: BoxConstraints(minHeight: spacing.space5),
          padding: EdgeInsets.symmetric(
            horizontal: spacing.space2,
            vertical: spacing.space1,
          ),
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
              HiveIcon(
                widget.currentStatus.icon,
                size: spacing.space2,
                color: widget.currentStatus.iconColor(colors),
              ),
              SizedBox(width: spacing.space1),
              Expanded(
                child: Text(
                  widget.currentTask,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: typography.body.copyWith(color: colors.onSurface),
                ),
              ),
              SizedBox(width: spacing.space2),
              Text(
                widget.progress,
                style: typography.bodySmall.copyWith(
                  color: colors.onSurfaceMuted,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
              SizedBox(width: spacing.space1),
              AnimatedRotation(
                turns: expanded ? 0.5 : 0,
                duration: duration,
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
        color: colors.surface1,
        borderRadius: radius,
        border: Border.all(
          color: colors.borderSubtle,
          width: context.hiveElevation.hairline,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              header,
              ClipRect(
                child: AnimatedAlign(
                  alignment: Alignment.topCenter,
                  heightFactor: expanded ? 1 : 0,
                  duration: duration,
                  curve: motion.standardCurve,
                  onEnd: _onAnimationEnd,
                  child: Visibility(
                    visible: _bodyVisible,
                    maintainState: true,
                    child: ExcludeFocus(
                      excluding: !expanded,
                      child: ExcludeSemantics(
                        excluding: !expanded,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border(
                              top: BorderSide(
                                color: colors.borderSubtle,
                                width: context.hiveElevation.hairline,
                              ),
                            ),
                          ),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: spacing.space2,
                              vertical: spacing.space1,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                for (final item in widget.items)
                                  _TaskRow(item: item),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TaskRow extends StatelessWidget {
  const new({required this.item});

  final HiveTaskItem item;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final completed = item.status == HiveTaskStatus.completed;

    return Padding(
      padding: EdgeInsets.symmetric(vertical: spacing.spaceHalf),
      child: Semantics(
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
                    color: completed ? colors.onSurfaceMuted : colors.onSurface,
                    decoration: completed ? TextDecoration.lineThrough : null,
                    decorationColor: completed ? colors.onSurfaceMuted : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
