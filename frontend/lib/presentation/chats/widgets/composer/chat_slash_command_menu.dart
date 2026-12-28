import 'package:agentic_hive_frontend/domain/chats/chat_slash_command.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Returns the localized description for a built-in Hive slash command.
String hiveSlashCommandDescription(
  AppLocalizations l10n,
  HiveSlashCommandId id,
) => switch (id) {
  HiveSlashCommandId.mcp => l10n.chatCommandMcpDescription,
  HiveSlashCommandId.skills => l10n.chatCommandSkillsDescription,
  HiveSlashCommandId.model => l10n.chatCommandModelDescription,
  HiveSlashCommandId.effort => l10n.chatCommandEffortDescription,
  HiveSlashCommandId.agent => l10n.chatCommandAgentDescription,
  HiveSlashCommandId.newChat => l10n.chatCommandNewDescription,
  HiveSlashCommandId.changes => l10n.chatCommandChangesDescription,
};

HiveIconData _hiveCommandIcon(HiveSlashCommandId id) => switch (id) {
  HiveSlashCommandId.mcp => HiveIcons.mcpServer,
  HiveSlashCommandId.skills => HiveIcons.tool,
  HiveSlashCommandId.model => HiveIcons.model,
  HiveSlashCommandId.effort => HiveIcons.effort,
  HiveSlashCommandId.agent => HiveIcons.agents,
  HiveSlashCommandId.newChat => HiveIcons.add,
  HiveSlashCommandId.changes => HiveIcons.branch,
};

/// Builds the [HiveCommandMenu] overlay for the chat composer's slash menu.
Widget buildChatSlashCommandMenu({
  required AppLocalizations l10n,
  required SlashMenuGroups groups,
  required HarnessId? harnessId,
  required int selectedIndex,
  required bool loading,
  required ValueChanged<SlashMenuEntry> onSelected,
  required ValueChanged<int> onHighlightChanged,
}) {
  final all = groups.all;
  final byId = <String, SlashMenuEntry>{
    for (final entry in all) entry.id: entry,
  };
  final harnessLabel = (harnessId?.displayName ?? l10n.chatHarnessLabel)
      .toUpperCase();

  return HiveCommandMenu(
    key: const Key('chat_slash_command_menu'),
    semanticLabel: l10n.chatCommandMenuLabel,
    selectedIndex: all.isEmpty ? 0 : selectedIndex.clamp(0, all.length - 1),
    loading: loading,
    loadingLabel: l10n.chatCommandLoading,
    emptyLabel: l10n.chatCommandEmpty,
    onHighlightChanged: onHighlightChanged,
    onSelected: (item) {
      final entry = byId[item.id];
      if (entry != null) onSelected(entry);
    },
    groups: <HiveCommandGroup>[
      if (groups.hive.isNotEmpty)
        HiveCommandGroup(
          label: l10n.chatCommandGroupHive,
          items: <HiveCommandItem>[
            for (final entry in groups.hive)
              HiveCommandItem(
                id: entry.id,
                label: entry.displayLabel,
                description: hiveSlashCommandDescription(l10n, entry.spec.id),
                icon: _hiveCommandIcon(entry.spec.id),
              ),
          ],
        ),
      if (groups.skills.isNotEmpty)
        HiveCommandGroup(
          label: l10n.chatCommandGroupSkills,
          items: <HiveCommandItem>[
            for (final entry in groups.skills)
              HiveCommandItem(
                id: entry.id,
                label: entry.displayLabel,
                inputHint: entry.command.inputHint,
                description: entry.command.description,
                icon: HiveIcons.tool,
              ),
          ],
        ),
      if (groups.harness.isNotEmpty)
        HiveCommandGroup(
          label: harnessLabel,
          items: <HiveCommandItem>[
            for (final entry in groups.harness)
              HiveCommandItem(
                id: entry.id,
                label: entry.displayLabel,
                inputHint: entry.command.inputHint,
                description: entry.command.description,
                icon: HiveIcons.terminal,
              ),
          ],
        ),
    ],
  );
}
