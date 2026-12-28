import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_block_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_transcript_scope.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';

/// Shows the files a turn edited with line counts, Created/Deleted labels, and
/// expandable inline diffs derived from the turn's tool call diffs.
final class EditedFilesMapper extends ChatBlockMapper<ChatBlockEditedFiles> {
  /// Creates the mapper.
  const new();

  @override
  HiveTranscriptBlock map(
    ChatBlockEditedFiles block,
    ChatTranscriptScope scope,
  ) {
    final l10n = scope.l10n;
    final files = <HiveTranscriptEditedFile>[
      for (final path in block.paths) _mapFile(block, path, scope),
    ];
    return HiveTranscriptEditedFiles(
      id: block.id,
      title: l10n.chatEditedFilesTitle,
      paths: block.paths,
      files: files,
      labels: HiveTranscriptEditedFilesLabels(
        created: l10n.chatEditedFileCreated,
        deleted: l10n.chatEditedFileDeleted,
        lineCounts: l10n.chatEditedFileLineCounts,
        diff: HiveDiffLabels(
          semanticLabel: l10n.diffSemanticLabel,
          addedLine: l10n.diffAddedLine,
          removedLine: l10n.diffRemovedLine,
          empty: l10n.diffEmpty,
          truncated: l10n.diffTruncated,
        ),
      ),
    );
  }

  static HiveTranscriptEditedFile _mapFile(
    ChatBlockEditedFiles block,
    String path,
    ChatTranscriptScope scope,
  ) {
    final diffs = scope.diffsFor(block.turnId, path);
    if (diffs.isEmpty) {
      return HiveTranscriptEditedFile(path: path);
    }
    final status = _statusOf(diffs);
    final document = scope.diffDocument('${block.id}#$path', diffs);
    return HiveTranscriptEditedFile(path: path, status: status, diff: document);
  }

  static HiveDiffFileStatus _statusOf(List<ChatFileDiff> diffs) {
    if (diffs.first.oldText == null) return HiveDiffFileStatus.created;
    if (diffs.length == 1 &&
        diffs.single.oldText!.isNotEmpty &&
        diffs.single.newText.isEmpty) {
      return HiveDiffFileStatus.deleted;
    }
    return HiveDiffFileStatus.modified;
  }
}
