import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_model_settings_menu.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';

/// Builds the author header of [turn].
HiveTranscriptTurnAuthor chatTurnAuthorBlock(
  AppLocalizations l10n,
  NodeVisualRegistry? registry,
  ChatTurn turn,
) {
  final harnessId = turn.harnessId;
  if (harnessId == null) {
    return HiveTranscriptTurnAuthor(
      id: 'author_${turn.id}',
      visual: NodeVisual.fallback,
      harnessName: l10n.chatAgentLabel,
    );
  }
  final harnessName = harnessId.displayName;
  final visual =
      registry?.resolve('harness.${harnessId.wireName}') ?? NodeVisual.fallback;
  return HiveTranscriptTurnAuthor(
    id: 'author_${turn.id}',
    visual: visual,
    harnessName: harnessName,
    settingsLabel: chatModelSummary(
      harness: harnessName,
      model: turn.model,
      effort: turn.effort,
    ),
  );
}
