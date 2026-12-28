import 'dart:async';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// A pending permission request from a running subagent.
typedef PendingSubagentPermission = ({
  ChatEventPermissionRequested event,
  Completer<Map<String, Object?>> reply,
});

/// A pending question sent by a subagent to its main agent via
/// `message_parent(expect_reply: true)`.
typedef PendingSubagentQuestion = ({String message, Completer<String> reply});

/// In-memory runtime state of one running hive subagent (ADR 0052).
final class SubagentLiveSession {
  /// Creates a [SubagentLiveSession].
  new({
    required this.subagent,
    required this.mode,
    required this.tools,
    required this.ownerFolder,
  });

  /// Current persisted snapshot of the subagent.
  Subagent subagent;

  /// `'wait'` or `'parallel'`.
  final String mode;

  /// Effective allowed/denied tool patterns from the subagent's agent.
  final ({List<String> allowed, List<String> denied}) tools;

  /// Main agent's working folder (used for unmerged-commit checks and
  /// delivery).
  final String ownerFolder;

  /// Active duplex process once spawned.
  DuplexProcess? process;

  /// Active ACP client once spawned.
  AcpClient? client;

  /// Active ACP session ID once opened.
  String? sessionId;

  /// Advertised ACP capabilities.
  AcpAgentCapabilities? capabilities;

  /// Update stream subscription attached to the live ACP client.
  StreamSubscription<AcpSessionUpdate>? updatesSub;

  /// Stderr stream subscription attached to the live process.
  StreamSubscription<String>? stderrSub;

  /// Last non-empty stderr line captured for error reporting.
  String? lastStderrLine;

  /// Whether a stop has been requested for this subagent.
  bool stopRequested = false;

  /// Reason recorded when stopped.
  String? stopReason;

  /// Final answer locked by `finish_subagent` (ADR 0003).
  String? finalAnswer;

  /// Number of non-reply `message_parent` messages already sent to the parent.
  int nonReplyMessagesSent = 0;

  /// Pending permission requests keyed by `requestId`.
  final Map<String, PendingSubagentPermission> permissions =
      <String, PendingSubagentPermission>{};

  /// Pending question waiting for `message_subagent` reply, if any.
  PendingSubagentQuestion? pendingQuestion;

  /// Messages received from the main agent while the subagent is running (and
  /// not waiting on a question and not using steering).
  final List<String> pendingParentMessages = <String>[];

  /// Monotonic block sequence counter for this subagent's transcript.
  int _blockSeq = 0;

  /// Returns the next 1-based block sequence number.
  int nextBlockSeq() => ++_blockSeq;

  /// Currently open streaming agent message block, if any.
  ChatBlockAgentMessage? openMessage;

  /// Accumulated text for [openMessage], flushed on close or turn end.
  final StringBuffer openMessageBuffer = StringBuffer();

  /// Whether [openMessageBuffer] has unflushed chunks beyond [openMessage].
  bool openMessageDirty = false;

  /// Currently open streaming thought block, if any.
  ChatBlockThought? openThought;

  /// Accumulated text for [openThought], flushed on close or turn end.
  final StringBuffer openThoughtBuffer = StringBuffer();

  /// Whether [openThoughtBuffer] has unflushed chunks beyond [openThought].
  bool openThoughtDirty = false;

  /// Tool call blocks indexed by ACP `toolCallId`.
  final Map<String, ChatBlockToolCall> toolBlocks =
      <String, ChatBlockToolCall>{};

  /// Plan block id, if any.
  String? planBlockId;

  /// Completes once the subagent's lifecycle (including confirmed process-tree
  /// exit) has settled.
  final Completer<Subagent> done = Completer<Subagent>();

  /// Future of an in-flight kill, to coalesce concurrent stops.
  Future<void>? killing;

  /// Number of active `wait_subagents` / `start_subagent(mode: "wait")` calls
  /// currently watching this subagent.
  int activeWaiters = 0;

  /// Serializes persistence writes for this subagent's transcript blocks.
  Future<void> _writeChain = Future<void>.value();

  /// Enqueues an async transcript persistence task in order.
  ///
  /// Errors are absorbed so a failed write never skips subsequent writes or
  /// surfaces as an unhandled async error.
  Future<void> enqueueWrite(Future<void> Function() task) {
    final next = _writeChain
        .then((_) => task())
        .catchError((Object _, StackTrace _) {});
    _writeChain = next;
    return next;
  }

  /// Releases stream subscriptions.
  Future<void> closeStreams() async {
    await updatesSub?.cancel();
    updatesSub = null;
    await stderrSub?.cancel();
    stderrSub = null;
  }
}
