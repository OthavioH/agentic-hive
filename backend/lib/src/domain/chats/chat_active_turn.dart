import 'dart:async';

import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/tool_output.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// State of the turn running in a chat.
final class ChatActiveTurn {
  /// Creates the state of a starting [turn].
  new({required this.turn, required this.nextBlockSeq, this.targetPath = ''});

  /// The persisted turn.
  final ChatTurn turn;

  /// Target folder path of the chat, used to constrain referenced tool images.
  final String targetPath;

  /// Reserves the next block sequence number.
  final int Function() nextBlockSeq;

  /// Completes with the finished turn.
  final Completer<ChatTurn> done = Completer<ChatTurn>();

  /// Tool calls of this turn by ACP tool call id.
  final Map<
    String,
    ({
      ChatBlockToolCall block,
      List<String> locationPaths,
      Map<String, Object?>? arguments,
      ToolOutput terminal,
      ToolOutput result,
      List<ChatToolImage> inlineImages,
      Set<String> inlineImageHashes,
      List<ChatToolImage> fileImages,
    })
  >
  toolCalls = {};

  /// Context compactions of this turn by ACP compaction id, with the summary
  /// text streamed so far.
  final Map<String, ({ChatBlockCompaction block, StringBuffer streamed})>
  compactions = {};

  /// Paths of the files edited in this turn.
  final Set<String> editedFilePaths = <String>{};

  /// The message or thought block that is still receiving text.
  ChatBlock? openTextBlock;

  /// The turn's plan block, once the agent sent a plan.
  ChatBlockPlan? planBlock;

  /// ACP ids of the `update_steps` calls that fed the plan. They are not shown
  /// as tool calls.
  final Set<String> planCallIds = <String>{};

  /// Pending permission requests by id.
  final Map<
    String,
    ({
      ChatEventPermissionRequested event,
      Completer<Map<String, Object?>> reply,
    })
  >
  permissions = {};

  /// Pending questions by id.
  final Map<
    String,
    ({
      ChatEventQuestionRequested event,
      List<Question> questions,
      Completer<Result<String>> answer,
    })
  >
  questions = {};

  /// Whether the user asked to stop this turn.
  bool stopRequested = false;

  Future<void> _queue = Future<void>.value();

  /// Runs [action] after every action queued before it.
  Future<void> enqueue(Future<void> Function() action) => _queue = _queue.then(
    (_) => action(),
    onError: (Object _, StackTrace _) {},
  );
}
