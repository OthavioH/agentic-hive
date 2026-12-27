import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/announce_chat_setting.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_setting_menu.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Builds the agent button and menu of the composer.
Widget chatAgentMenu(
  BuildContext context, {
  required List<AgentSummary> agents,
  required String? agentId,
  required bool locked,
  required bool enabled,
  required ValueChanged<String?> onChanged,
  MenuController? controller,
}) {
  final l10n = AppLocalizations.of(context)!;
  String? nameOf(String? id) {
    for (final agent in agents) {
      if (agent.id == id) return agent.name;
    }
    return null;
  }

  return ChatSettingMenu(
    chipKey: const Key('chat_agent_chip'),
    setting: l10n.chatAgentLabel,
    icon: HiveIcons.agents,
    value: nameOf(agentId),
    noneLabel: l10n.chatNoAgent,
    locked: locked,
    enabled: enabled,
    controller: controller,
    options: HiveMenuOptions<String?>(
      selected: agentId,
      options: <HiveSelectOption<String?>>[
        HiveSelectOption<String?>(value: null, label: l10n.chatNoAgent),
        for (final a in agents)
          HiveSelectOption<String?>(value: a.id, label: a.name),
      ],
      onSelected: (selected) {
        announceChatSetting(
          context,
          l10n,
          l10n.chatAgentLabel,
          nameOf(selected) ?? l10n.chatNoAgent,
        );
        onChanged(selected);
      },
    ),
  );
}
