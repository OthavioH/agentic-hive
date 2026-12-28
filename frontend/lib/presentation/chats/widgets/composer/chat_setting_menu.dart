import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Composer button and menu of a single setting, such as effort or agent.
class ChatSettingMenu extends StatelessWidget {
  /// Creates a [ChatSettingMenu].
  const new({
    required this.chipKey,
    required this.setting,
    required this.icon,
    required this.value,
    required this.noneLabel,
    required this.locked,
    required this.enabled,
    required this.options,
    this.controller,
    super.key,
  });

  /// Key of the button.
  final Key chipKey;

  /// Name of the setting, shown on the button while nothing is chosen.
  final String setting;

  /// Icon of the setting.
  final HiveIconData icon;

  /// Label of the chosen value, or null when nothing is chosen.
  final String? value;

  /// Label of choosing nothing.
  final String noneLabel;

  /// Whether a turn is running or a send is in flight.
  final bool locked;

  /// Whether the menu can be opened.
  final bool enabled;

  /// The values to choose from.
  final HiveMenuOptions<String?> options;

  /// Optional external menu controller (used by slash commands).
  final MenuController? controller;

  @override
  Widget build(BuildContext context) {
    return HiveMenuPanel(
      controller: controller,
      builder: (context, open, toggle, focusNode) => HiveToolChip(
        key: chipKey,
        icon: icon,
        label: value ?? setting,
        semanticLabel: setting,
        tooltip: setting,
        open: open,
        focusNode: focusNode,
        onPressed: enabled ? toggle : null,
      ),
      children: <Widget>[
        if (locked)
          HiveMenuItem(
            label: value ?? noneLabel,
            selected: true,
            disabledReason: AppLocalizations.of(context)!
                .chatSelectorLockedReason,
          )
        else
          options,
      ],
    );
  }
}
