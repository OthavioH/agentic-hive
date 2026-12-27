import 'package:design_system/src/foundation/hive_interaction.dart';
import 'package:design_system/src/icons/hive_icons.dart';
import 'package:design_system/src/tokens/hive_tokens_context.dart';
import 'package:material_ui/material_ui.dart';

/// A borderless collapsible section for an expanded `HiveSideRail`.
///
/// The header matches a `HiveRailItem` row (`space5` height, leading icon in
/// a `space5` circle, `labelLarge` label in `onSurfaceMuted`, and a rotating
/// `chevronDown` trailing icon). The body keeps its state while collapsed and
/// is excluded from focus traversal and semantics.
class HiveRailCollapsibleSection extends StatefulWidget {
  /// Creates a controlled rail collapsible section.
  const new({
    required this.icon,
    required this.label,
    required this.expanded,
    required this.onExpansionChanged,
    required this.child,
    this.focusNode,
    this.statesController,
    super.key,
  });

  /// Leading icon shown in a `space5` circle.
  final HiveIconData icon;

  /// Header label; also the header's semantics label.
  final String label;

  /// Whether the section body is expanded.
  final bool expanded;

  /// Called with the toggled state when the header is activated; null disables.
  final ValueChanged<bool>? onExpansionChanged;

  /// Collapsible body rendered below the header.
  final Widget child;

  /// Optional focus node of the header.
  final FocusNode? focusNode;

  /// Optional external states of the header for static previews.
  final WidgetStatesController? statesController;

  @override
  State<HiveRailCollapsibleSection> createState() =>
      _HiveRailCollapsibleSectionState();
}

class _HiveRailCollapsibleSectionState
    extends State<HiveRailCollapsibleSection> {
  late bool _bodyVisible = widget.expanded;

  @override
  void didUpdateWidget(HiveRailCollapsibleSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.expanded) _bodyVisible = true;
  }

  void _toggle() {
    widget.onExpansionChanged?.call(!widget.expanded);
  }

  void _onAnimationEnd() {
    if (!widget.expanded && _bodyVisible) {
      setState(() => _bodyVisible = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final motion = context.hiveMotion;
    final expanded = widget.expanded;
    final duration = motion.resolve(context, motion.medium);
    if (!expanded && _bodyVisible && duration == Duration.zero) {
      _bodyVisible = false;
    }

    final header = HiveInteraction(
      semanticLabel: widget.label,
      expanded: expanded,
      onPressed: widget.onExpansionChanged == null ? null : _toggle,
      statesController: widget.statesController,
      focusNode: widget.focusNode,
      builder: (context, states) {
        final pillColor = hiveStateLayer(
          base: colors.background.withValues(alpha: 0),
          foreground: colors.onSurface,
          states: states,
          colors: colors,
        );
        return Opacity(
          opacity: states.contains(WidgetState.disabled)
              ? colors.disabledOpacity
              : 1,
          child: HiveFocusRing(
            focused: states.contains(WidgetState.focused),
            shape: RoundedRectangleBorder(
              borderRadius: context.hiveRadii.control,
            ),
            child: AnimatedContainer(
              duration: motion.resolve(context, motion.short),
              curve: motion.standardCurve,
              height: spacing.space5,
              decoration: ShapeDecoration(
                color: pillColor,
                shape: RoundedRectangleBorder(
                  borderRadius: context.hiveRadii.control,
                ),
              ),
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: spacing.space5,
                    height: spacing.space5,
                    child: Center(
                      child: HiveIcon(
                        widget.icon,
                        size: spacing.space3,
                        color: colors.onSurfaceMuted,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: spacing.space1),
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        softWrap: false,
                        style: context.hiveTypography.labelLarge.copyWith(
                          color: colors.onSurfaceMuted,
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.only(right: spacing.space1),
                    child: AnimatedRotation(
                      turns: expanded ? 0.5 : 0,
                      duration: duration,
                      curve: motion.standardCurve,
                      child: HiveIcon(
                        HiveIcons.chevronDown,
                        size: spacing.space2,
                        color: colors.onSurfaceMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    return Column(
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
                  child: Padding(
                    padding: EdgeInsets.only(top: spacing.spaceHalf),
                    child: widget.child,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
