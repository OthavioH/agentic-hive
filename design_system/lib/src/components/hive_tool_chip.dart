import 'dart:math' as math;

import 'package:design_system/src/foundation/hive_interaction.dart';
import 'package:design_system/src/foundation/hive_tooltip.dart';
import 'package:design_system/src/icons/hive_icons.dart';
import 'package:design_system/src/tokens/hive_tokens_context.dart';
import 'package:material_ui/material_ui.dart';

/// Makes the [HiveToolChip]s below it shrink to a round icon-only button as
/// soon as their label does not fit, instead of truncating it.
///
/// `HiveChatComposer` gives the controls wrapped in it only the width the rest
/// of its toolbar leaves.
class HiveToolbarCollapsible extends InheritedWidget {
  /// Creates a collapsible toolbar slot.
  const new({required super.child, super.key});

  /// Whether [context] is inside a collapsible slot.
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HiveToolbarCollapsible>() !=
      null;

  @override
  bool updateShouldNotify(HiveToolbarCollapsible oldWidget) => false;
}

/// A compact 32px `radiusControl` chip for composer toolbar actions and
/// read-only context.
///
/// Interactive when [onPressed] is non-null (hover layer, focus ring, optional
/// chevron, expanded semantics). When [onPressed] is null, it renders as a
/// non-focusable read-only chip with no chevron.
///
/// Unless [capped] is false, the chip is at most 200px wide
/// (`spacing.space8 * 3 + spacing.space1`), with single-line ellipsis; when
/// [tooltip] is omitted, a [HiveTooltip] with the full [label] appears only if
/// the text is truncated.
///
/// A chip with an [icon] becomes a round icon when there is no room for a
/// readable part of its label, or for all of it inside a
/// [HiveToolbarCollapsible]. Its tooltip then adds the hidden [label].
class HiveToolChip extends StatelessWidget {
  /// Creates a tool chip.
  const new({
    required this.label,
    required this.semanticLabel,
    this.icon,
    this.onPressed,
    this.showChevron = true,
    this.open = false,
    this.capped = true,
    this.tooltip,
    this.focusNode,
    this.statesController,
    this.autofocus = false,
    super.key,
  });

  /// Visible text, truncated to one line with ellipsis at the 200px cap.
  final String label;

  /// Accessibility label announced before [label] (the semantics value, left
  /// out when both are the same).
  final String semanticLabel;

  /// Optional leading icon or harness logo.
  final HiveIconData? icon;

  /// Called on tap, Enter or Space; null makes the chip read-only.
  final VoidCallback? onPressed;

  /// Whether to show the trailing chevron when [onPressed] is non-null.
  final bool showChevron;

  /// Whether the attached menu is currently open (`surface3` + `borderStrong`).
  final bool open;

  /// Whether the chip stops growing at 200px.
  final bool capped;

  /// Optional explicit tooltip; otherwise shown only when [label] truncates.
  final String? tooltip;

  /// Optional focus node for the interactive trigger.
  final FocusNode? focusNode;

  /// Optional external states controller for static previews.
  final WidgetStatesController? statesController;

  /// Whether to request focus when first built.
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final motion = context.hiveMotion;
    final elevation = context.hiveElevation;
    final interactive = onPressed != null;
    final hasChevron = interactive && showChevron;
    final labelStyle = typography.label.copyWith(color: colors.onSurface);

    /// 200px cap
    final maxChipWidth = capped
        ? spacing.space8 * 3 + spacing.space1
        : double.infinity;
    final collapsible = HiveToolbarCollapsible.of(context);
    final semanticValue = label == semanticLabel ? null : label;
    final semanticHint = tooltip == semanticLabel ? null : tooltip;

    Widget buildVisual(Set<WidgetState> states, {required bool collapsed}) {
      final shape = collapsed
          ? const CircleBorder()
          : RoundedRectangleBorder(borderRadius: context.hiveRadii.control);
      final baseColor = open ? colors.surface3 : colors.surface2;
      final borderColor = open ? colors.borderStrong : colors.borderSubtle;
      final background = interactive
          ? hiveStateLayer(
              base: baseColor,
              foreground: colors.onSurface,
              states: states,
              colors: colors,
            )
          : baseColor;

      return HiveFocusRing(
        focused: interactive && states.contains(WidgetState.focused),
        shape: shape,
        child: SizedBox(
          height: spacing.space4,
          child: AnimatedContainer(
            // The label disappears at once, so the shape must not animate.
            key: ValueKey<bool>(collapsed),
            duration: motion.resolve(context, motion.short),
            curve: motion.standardCurve,
            padding: EdgeInsets.symmetric(
              horizontal: collapsed
                  ? spacing.space1 - elevation.hairline
                  : spacing.space1,
            ),
            decoration: ShapeDecoration(
              color: background,
              shape: shape.copyWith(
                side: BorderSide(color: borderColor, width: elevation.hairline),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (icon case final leadingIcon?)
                  HiveIcon(
                    leadingIcon,
                    size: spacing.space2,
                    color: colors.onSurface,
                  ),
                if (icon != null && !collapsed) SizedBox(width: spacing.space1),
                if (!collapsed)
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      softWrap: false,
                      style: labelStyle,
                    ),
                  ),
                if (hasChevron && !collapsed) ...<Widget>[
                  SizedBox(width: spacing.space1),
                  AnimatedRotation(
                    turns: open ? 0.5 : 0,
                    duration: motion.resolve(context, motion.short),
                    curve: motion.standardCurve,
                    child: HiveIcon(
                      HiveIcons.chevronDown,
                      size: spacing.space2,
                      color: colors.onSurfaceMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    Widget buildFitted(Set<WidgetState> states) {
      return ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxChipWidth),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final fixedWidth =
                (spacing.space1 + elevation.hairline) * 2 +
                (icon != null ? spacing.space2 + spacing.space1 : 0) +
                (hasChevron ? spacing.space1 + spacing.space2 : 0);
            final labelWidth = math.max<double>(
              0,
              constraints.maxWidth - fixedWidth,
            );
            final painter = TextPainter(
              text: TextSpan(text: label, style: labelStyle),
              maxLines: 1,
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            )..layout(maxWidth: labelWidth);
            final truncated = painter.didExceedMaxLines;
            painter.dispose();

            final collapsed =
                icon != null &&
                truncated &&
                (labelWidth < spacing.space3 ||
                    (collapsible && constraints.maxWidth < maxChipWidth));
            final visual = buildVisual(states, collapsed: collapsed);
            final message = <String>[
              ?tooltip,
              if ((collapsed || (tooltip == null && truncated)) &&
                  label != tooltip)
                label,
            ].join('\n');
            if (message.isEmpty) return visual;
            return HiveTooltip(message: message, child: visual);
          },
        ),
      );
    }

    if (interactive) {
      return HiveInteraction(
        semanticLabel: semanticLabel,
        semanticValue: semanticValue,
        semanticHint: semanticHint,
        expanded: open,
        onPressed: onPressed,
        focusNode: focusNode,
        statesController: statesController,
        autofocus: autofocus,
        builder: (context, states) => buildFitted(states),
      );
    }

    return Semantics(
      container: true,
      label: semanticLabel,
      value: semanticValue,
      hint: semanticHint,
      child: ExcludeSemantics(
        child: MouseRegion(
          cursor: SystemMouseCursors.basic,
          child: buildFitted(const <WidgetState>{}),
        ),
      ),
    );
  }
}
