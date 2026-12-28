import 'package:design_system/src/foundation/hive_interaction.dart';
import 'package:design_system/src/icons/hive_icons.dart';
import 'package:design_system/src/tokens/hive_tokens_context.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Small round `×` that removes the item it sits on.
///
/// Also activates with Backspace and Delete while focused.
class HiveRemoveButton extends StatelessWidget {
  /// Creates a remove button.
  const new({
    required this.semanticLabel,
    required this.onPressed,
    this.statesController,
    super.key,
  });

  /// Semantics label, for example "Remove tag review".
  final String semanticLabel;

  /// Called on activation.
  final VoidCallback onPressed;

  /// Optional external states for static previews.
  final WidgetStatesController? statesController;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final diameter = spacing.space3;
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.backspace): onPressed,
        const SingleActivator(LogicalKeyboardKey.delete): onPressed,
      },
      child: HiveInteraction(
        semanticLabel: semanticLabel,
        onPressed: onPressed,
        statesController: statesController,
        builder: (context, states) => HiveFocusRing(
          focused: states.contains(WidgetState.focused),
          shape: const CircleBorder(),
          child: Container(
            width: diameter,
            height: diameter,
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              shape: const CircleBorder(),
              color: hiveStateLayer(
                base: colors.surface3,
                foreground: colors.onSurface,
                states: states,
                colors: colors,
              ),
            ),
            child: HiveIcon(
              HiveIcons.close,
              size: spacing.space2,
              color: colors.onSurfaceMuted,
            ),
          ),
        ),
      ),
    );
  }
}
