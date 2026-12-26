import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/announce_chat_setting.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Builds the agent row of the composer settings.
Widget chatAgentRow(
  BuildContext context, {
  required List<AgentSummary> agents,
  required String? agentId,
  required bool locked,
  required ValueChanged<String?> onChanged,
}) {
  final l10n = AppLocalizations.of(context)!;
  final lockedReason = locked ? l10n.chatSelectorLockedReason : null;
  String? agentDisplayName;
  if (agentId != null) {
    for (final a in agents) {
      if (a.id == agentId) {
        agentDisplayName = a.name;
        break;
      }
    }
  }

  return HiveMenuSubmenu<String?>(
    label: l10n.chatAgentLabel,
    value: agentDisplayName ?? l10n.chatNoAgent,
    selected: agentId,
    disabledReason: lockedReason,
    options: <HiveSelectOption<String?>>[
      HiveSelectOption<String?>(value: null, label: l10n.chatNoAgent),
      for (final a in agents)
        HiveSelectOption<String?>(value: a.id, label: a.name),
    ],
    onSelected: locked
        ? null
        : (selected) {
            final name = selected == null
                ? l10n.chatNoAgent
                : agents
                      .firstWhere(
                        (a) => a.id == selected,
                        orElse: () => AgentSummary(
                          id: selected,
                          name: selected,
                          contentHash: '',
                          updatedAt: DateTime.fromMillisecondsSinceEpoch(
                            0,
                            isUtc: true,
                          ),
                        ),
                      )
                      .name;
            announceChatSetting(context, l10n, l10n.chatAgentLabel, name);
            onChanged(selected);
          },
  );
}
