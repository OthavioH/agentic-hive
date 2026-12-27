import 'dart:async';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// A running ACP agent process and the state of its session.
final class ChatLiveSession {
  /// Creates a live session around a started [process].
  new({
    required this.harnessId,
    required this.workingDirectory,
    required this.process,
    required this.client,
    required this.stderrDone,
    required this.fullPermissions,
    required this.tools,
    required this.hiveMcpServers,
    required this.hasHiveMcp,
  });

  /// Harness running this session.
  final HarnessId harnessId;

  /// Working directory the session runs in.
  final String workingDirectory;

  /// How long to wait for the streams of an exited process to drain.
  static const Duration drainTimeout = Duration(seconds: 2);

  /// The harness process.
  final DuplexProcess process;

  /// The ACP connection to [process].
  final AcpClient client;

  /// Completes once stderr is fully read.
  final Completer<void> stderrDone;

  /// The chat's current full-permissions setting.
  bool fullPermissions;

  /// Whether the harness was configured to skip permission requests.
  bool bypass = false;

  /// Whether the process was given the Hive MCP server.
  final bool hasHiveMcp;

  /// The servers to send when the session opens. Empty when the harness reads
  /// the Hive MCP server from its launch instead.
  final List<AcpStdioMcpServer> hiveMcpServers;

  /// Tool rules of the current agent.
  ({List<String> allowed, List<String> denied}) tools;

  /// Subscription to session updates.
  StreamSubscription<AcpSessionUpdate>? updatesSub;

  /// Subscription to stderr lines.
  StreamSubscription<String>? stderrSub;

  /// The ACP session id, once the session is open.
  String? sessionId;

  /// What the agent announced on initialize.
  AcpAgentCapabilities? capabilities;

  /// Latest configuration options of the session.
  List<AcpConfigOption> configOptions = const [];

  /// Selected model override from the chat, updated when settings change.
  String? selectedModel;

  /// Latest context window and turn token usage snapshot for this session.
  ChatContextUsage? contextUsage;

  /// Latest raw slash commands announced by the ACP harness before merging
  /// `.agents/skills`, or `null` before the first `available_commands_update`.
  List<ChatAvailableCommand>? harnessCommands;

  /// Latest merged slash commands for the session, or `null` before the first
  /// `available_commands_update`.
  List<ChatAvailableCommand>? availableCommands;

  /// Whether updates are dropped, while an old session is being reloaded.
  bool discardUpdates = false;

  /// Last non-blank stderr line, used as the error of a crashed harness.
  String? lastStderrLine;

  /// Ends the session after it stays idle.
  Timer? idleTimer;

  /// The kill in progress, if any.
  Future<Result<void>>? killing;

  /// Cancels the stream subscriptions.
  Future<void> close() async {
    await updatesSub?.cancel();
    await stderrSub?.cancel();
  }
}
