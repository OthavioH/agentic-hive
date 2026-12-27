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
    required this.activeTurnIds,
    required this.locale,
    required this.attachmentsByBlock,
    required this.getAttachment,
    required this.onCopy,
    this.openBlockId,
    this.diffsByTurn = const <String?, Map<String, List<ChatFileDiff>>>{},
    this.buildDiff,
  });

  /// Localized strings.
  final AppLocalizations l10n;

  /// Turns that have not ended.
  final Set<String> activeTurnIds;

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

  /// Non-failed file diffs reported by tool calls, grouped by turn id and path.
  final Map<String?, Map<String, List<ChatFileDiff>>> diffsByTurn;

  /// Optional memoizing builder for [HiveDiffDocument]s.
  final HiveDiffDocument Function(String key, List<ChatFileDiff> diffs)?
  buildDiff;

  /// File diffs recorded for [path] in [turnId].
  List<ChatFileDiff> diffsFor(String? turnId, String path) =>
      diffsByTurn[turnId]?[path] ?? const <ChatFileDiff>[];

  /// Returns a [HiveDiffDocument] for [diffs], reusing cached results when
  /// [buildDiff] is supplied.
  HiveDiffDocument diffDocument(String key, List<ChatFileDiff> diffs) =>
      buildDiff?.call(key, diffs) ??
      HiveDiffDocument.fromEdits(<HiveDiffEdit>[
        for (final diff in diffs)
          (oldText: diff.oldText, newText: diff.newText),
      ]);

  /// Whether [call] still runs. A turn can end without its calls reporting
  /// how they did.
  bool isRunning(ChatBlockToolCall call) =>
      call.status != 'completed' &&
      call.status != 'failed' &&
      activeTurnIds.contains(call.turnId);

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
