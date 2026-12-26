import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_block_mapper.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_transcript_scope.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';

/// Shows the files a turn edited.
final class EditedFilesMapper extends ChatBlockMapper<ChatBlockEditedFiles> {
  /// Creates the mapper.
  const new();

  @override
  HiveTranscriptBlock map(
    ChatBlockEditedFiles block,
    ChatTranscriptScope scope,
  ) {
    return HiveTranscriptEditedFiles(
      id: block.id,
      title: scope.l10n.chatEditedFilesTitle,
      paths: block.paths,
    );
  }
}
