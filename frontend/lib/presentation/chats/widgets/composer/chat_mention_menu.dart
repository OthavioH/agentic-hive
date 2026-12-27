import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Builds the [HiveCommandMenu] overlay for the chat composer's `@` mention
/// picker.
Widget buildChatMentionMenu({
  required AppLocalizations l10n,
  required List<ChatMentionCandidate> items,
  required bool hasWorkspace,
  required int selectedIndex,
  required bool loading,
  required ValueChanged<ChatMentionCandidate> onSelected,
  required ValueChanged<int> onHighlightChanged,
}) {
  final byId = <String, ChatMentionCandidate>{
    for (final item in items) item.path: item,
  };

  final groupLabel = hasWorkspace
      ? l10n.chatMentionGroupFiles
      : l10n.chatMentionGroupAttachments;
  final emptyLabel = hasWorkspace
      ? l10n.chatMentionEmpty
      : l10n.chatMentionEmptyAttachments;

  return HiveCommandMenu(
    key: const Key('chat_mention_menu'),
    semanticLabel: l10n.chatMentionMenuLabel,
    selectedIndex: items.isEmpty ? 0 : selectedIndex.clamp(0, items.length - 1),
    loading: loading,
    loadingLabel: l10n.chatMentionLoading,
    emptyLabel: emptyLabel,
    onHighlightChanged: onHighlightChanged,
    onSelected: (item) {
      final candidate = byId[item.id];
      if (candidate != null) onSelected(candidate);
    },
    groups: <HiveCommandGroup>[
      if (items.isNotEmpty)
        HiveCommandGroup(
          label: groupLabel,
          items: <HiveCommandItem>[
            for (final candidate in items)
              HiveCommandItem(
                id: candidate.path,
                label: candidate.label,
                description: _parentDirectoryDescription(candidate),
                icon: _mentionIcon(candidate.kind),
              ),
          ],
        ),
    ],
  );
}

HiveIconData _mentionIcon(ChatMentionKind kind) => switch (kind) {
  ChatMentionKind.folder => HiveIcons.folder,
  ChatMentionKind.file || ChatMentionKind.attachment => HiveIcons.file,
};

String? _parentDirectoryDescription(ChatMentionCandidate candidate) {
  if (candidate.kind == ChatMentionKind.attachment) return null;
  final trimmed = candidate.path.endsWith('/')
      ? candidate.path.substring(0, candidate.path.length - 1)
      : candidate.path;
  final slash = trimmed.lastIndexOf('/');
  if (slash <= 0) return null;
  return trimmed.substring(0, slash);
}
