import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Builds the removable [HiveChip.removable] chips for staged `@` mentions in
/// the chat composer.
List<Widget> chatMentionChips(
  AppLocalizations l10n,
  List<ChatMentionCandidate> mentions, {
  required ValueChanged<int> onRemoveAt,
}) => <Widget>[
  for (final (i, mention) in mentions.indexed)
    HiveChip.removable(
      key: ValueKey<String>('chat_mention_chip_${mention.path}'),
      label: mention.kind == ChatMentionKind.attachment
          ? '@${mention.label}'
          : '@${mention.path}',
      icon: mention.kind == ChatMentionKind.folder
          ? HiveIcons.folder
          : HiveIcons.file,
      removeSemanticLabel: l10n.chatMentionRemoveLabel(
        mention.kind == ChatMentionKind.attachment
            ? mention.label
            : mention.path,
      ),
      onRemoved: () => onRemoveAt(i),
    ),
];
