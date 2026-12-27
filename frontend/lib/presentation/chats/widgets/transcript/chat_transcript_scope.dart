import 'package:agentic_hive_frontend/domain/chats/use_cases/get_chat_attachment.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:intl/intl.dart';

/// What the parts of a chat transcript need besides the entry they draw.
final class ChatTranscriptScope {
  /// Creates the scope of one transcript sync.
  const new({
    required this.l10n,
    required this.locale,
    required this.attachmentsByBlock,
    required this.getAttachment,
    required this.onCopy,
    this.openBlockId,
  });

  /// Localized strings.
  final AppLocalizations l10n;

  /// Language tag used to format dates and times.
  final String locale;

  /// Attachments by the id of the message that sent them.
  final Map<String, List<ChatAttachment>> attachmentsByBlock;

  /// Fetches the images among them.
  final GetChatAttachment getAttachment;

  /// Copies a message's text to the clipboard.
  final void Function(String text) onCopy;

  /// The block the agent is adding to now, or null while no turn runs or it
  /// waits for the user.
  final String? openBlockId;

  /// Builds the time and copy action of a message sent [at].
  HiveTranscriptMessageMeta meta(DateTime at, String copyText) {
    final local = at.toLocal();
    return HiveTranscriptMessageMeta(
      time: DateFormat.jm(locale).format(local),
      fullDateTime: DateFormat.yMMMMEEEEd(locale).add_jm().format(local),
      copyLabel: l10n.chatCopyMessage,
      onCopy: () => onCopy(copyText),
    );
  }
}
