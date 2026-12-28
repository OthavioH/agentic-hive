import 'package:agentic_hive_frontend/presentation/chats/widgets/transcript/chat_transcript_scope.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';

/// Converts one kind of [ChatBlock] into a transcript entry.
///
/// Adding a kind means adding a subclass and registering it in
/// `ChatTranscript`.
abstract base class ChatBlockMapper<T extends ChatBlock> {
  /// Creates a mapper.
  const new();

  /// Whether this mapper converts [block].
  bool accepts(ChatBlock block) => block is T;

  /// Converts an accepted [block], or returns null when it shows nothing.
  HiveTranscriptBlock? map(T block, ChatTranscriptScope scope);
}
