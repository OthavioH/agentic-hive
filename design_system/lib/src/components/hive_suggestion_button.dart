import 'package:design_system/src/foundation/hive_interaction.dart';
import 'package:design_system/src/tokens/hive_tokens_context.dart';
import 'package:material_ui/material_ui.dart';

/// A button showing a suggested answer in full: its label wraps over as many
/// lines as needed and is never ellipsized or clipped.
///
/// Uses `surface2` with a `borderSubtle` hairline and `radiusCard` corners so
/// tall multi-line labels are never clipped by stadium ends. Has no selected or
/// toggle state; a null [onPressed] disables the button.
class HiveSuggestionButton extends StatelessWidget {
  /// Creates a suggestion button.
  const new({
    required this.label,
    required this.onPressed,
    this.semanticHint,
    this.statesController,
    this.focusNode,
    this.autofocus = false,
    super.key,
  });

  /// Visible text and accessible name.
  final String label;

  /// Called when activated; null disables the button.
  final VoidCallback? onPressed;

  /// Optional accessibility hint announced after [label].
  final String? semanticHint;

  /// Optional external states controller (hover, focus, pressed).
  final WidgetStatesController? statesController;

  /// Optional focus node.
  final FocusNode? focusNode;

  /// Whether to request focus when first built.
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final radii = context.hiveRadii;
    final typography = context.hiveTypography;
    final elevation = context.hiveElevation;
    final motion = context.hiveMotion;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radii.radiusCard),
      side: BorderSide(color: colors.borderSubtle, width: elevation.hairline),
    );

    return HiveInteraction(
      semanticLabel: label,
      semanticHint: semanticHint,
      onPressed: onPressed,
      statesController: statesController,
      focusNode: focusNode,
      autofocus: autofocus,
      builder: (context, states) {
        return Opacity(
          opacity: states.contains(WidgetState.disabled)
              ? colors.disabledOpacity
              : 1,
          child: HiveFocusRing(
            focused: states.contains(WidgetState.focused),
            shape: shape,
            child: AnimatedContainer(
              duration: motion.resolve(context, motion.short),
              curve: motion.standardCurve,
              constraints: BoxConstraints(minHeight: spacing.space4),
              padding: EdgeInsets.symmetric(
                horizontal: spacing.space2,
                vertical: spacing.space1,
              ),
              decoration: ShapeDecoration(
                color: hiveStateLayer(
                  base: colors.surface2,
                  foreground: colors.onSurface,
                  states: states,
                  colors: colors,
                ),
                shape: shape,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  label,
                  softWrap: true,
                  style: typography.label.copyWith(color: colors.onSurface),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
