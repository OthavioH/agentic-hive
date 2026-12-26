import 'dart:math' as math;

import 'package:design_system/src/foundation/hive_interaction.dart';
import 'package:design_system/src/foundation/hive_tooltip.dart';
import 'package:design_system/src/icons/hive_icons.dart';
import 'package:design_system/src/tokens/hive_tokens_context.dart';
import 'package:material_ui/material_ui.dart';

/// A compact 32px `radiusControl` chip for composer toolbar actions and
/// read-only context.
///
/// Interactive when [onPressed] is non-null (hover layer, focus ring, optional
/// chevron, expanded semantics). When [onPressed] is null, it renders as a
/// non-focusable read-only chip with no chevron.
///
/// Labels are capped at 200px (`spacing.space8 * 3 + spacing.space1`) with
/// single-line ellipsis; when [tooltip] is omitted, a [HiveTooltip] with the
/// full [label] appears only if the text is truncated.
class HiveToolChip extends StatelessWidget {
  /// Creates a tool chip.
  const new({
    required this.label,
    required this.semanticLabel,
    this.icon,
    this.onPressed,
    this.showChevron = true,
    this.open = false,
    this.tooltip,
    this.focusNode,
    this.statesController,
    this.autofocus = false,
    super.key,
  });

  /// Visible text, truncated to one line with ellipsis at the 200px cap.
  final String label;

  /// Accessibility label announced before [label] (the semantics value).
  final String semanticLabel;

  /// Optional leading icon or harness logo.
  final HiveIconData? icon;

  /// Called on tap, Enter or Space; null makes the chip read-only.
  final VoidCallback? onPressed;

  /// Whether to show the trailing chevron when [onPressed] is non-null.
  final bool showChevron;

  /// Whether the attached menu is currently open (`surface3` + `borderStrong`).
  final bool open;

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
    final maxChipWidth = spacing.space8 * 3 + spacing.space1;

    Widget buildVisual(Set<WidgetState> states) {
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
        shape: RoundedRectangleBorder(borderRadius: context.hiveRadii.control),
        child: SizedBox(
          height: spacing.space4,
          child: AnimatedContainer(
            duration: motion.resolve(context, motion.short),
            curve: motion.standardCurve,
            padding: EdgeInsets.symmetric(horizontal: spacing.space1),
            decoration: ShapeDecoration(
              color: background,
              shape: RoundedRectangleBorder(
                borderRadius: context.hiveRadii.control,
                side: BorderSide(color: borderColor, width: elevation.hairline),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (icon case final leadingIcon?) ...<Widget>[
                  HiveIcon(
                    leadingIcon,
                    size: spacing.space2,
                    color: colors.onSurface,
                  ),
                  SizedBox(width: spacing.space1),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    softWrap: false,
                    style: labelStyle,
                  ),
                ),
                if (hasChevron) ...<Widget>[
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

    Widget wrapWithTooltip(Widget child) {
      if (tooltip != null) return HiveTooltip(message: tooltip!, child: child);
      return LayoutBuilder(
        builder: (context, constraints) {
          final fixedWidth =
              spacing.space1 * 2 +
              (icon != null ? spacing.space2 + spacing.space1 : 0) +
              (hasChevron ? spacing.space1 + spacing.space2 : 0);
          final availableTextWidth = math.max<double>(
            0,
            constraints.maxWidth - fixedWidth,
          );
          final painter = TextPainter(
            text: TextSpan(text: label, style: labelStyle),
            maxLines: 1,
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          )..layout(maxWidth: availableTextWidth);
          final truncated = painter.didExceedMaxLines;
          painter.dispose();

          if (!truncated) return child;
          return HiveTooltip(message: label, child: child);
        },
      );
    }

    if (interactive) {
      return HiveInteraction(
        semanticLabel: semanticLabel,
        semanticValue: label,
        semanticHint: tooltip,
        expanded: open,
        onPressed: onPressed,
        focusNode: focusNode,
        statesController: statesController,
        autofocus: autofocus,
        builder: (context, states) => ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxChipWidth),
          child: wrapWithTooltip(buildVisual(states)),
        ),
      );
    }

    return Semantics(
      container: true,
      label: semanticLabel,
      value: label,
      hint: tooltip,
      child: ExcludeSemantics(
        child: MouseRegion(
          cursor: SystemMouseCursors.basic,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxChipWidth),
            child: wrapWithTooltip(buildVisual(const <WidgetState>{})),
          ),
        ),
      ),
    );
  }
}
