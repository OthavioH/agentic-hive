import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// How the hive MCP server reaches one harness process: extra launch
/// arguments and environment of the process, and the servers to send in
/// `session/new`.
typedef HiveMcpLaunch = ({
  List<String> arguments,
  Map<String, String> environment,
  List<AcpStdioMcpServer> sessionServers,
});

/// Launch and session-configuration profile for an ACP harness.
abstract interface class AcpHarnessProfile {
  /// Harness identifier for this profile.
  HarnessId get harnessId;

  /// Launcher used to spawn the ACP agent process.
  DuplexProcessLauncher get processLauncher;

  /// Executable that speaks ACP over stdin and stdout.
  String get executable;

  /// Pattern matching usage-limit / rate-limit errors for this harness.
  RegExp get rateLimitPattern;

  /// Arguments that start [executable] in ACP mode.
  List<String> buildLaunchArguments({
    String? resultsDir,
    String? attachmentsDir,
  });

  /// Gives [server] to one harness process so that an unanswered `ask_human`
  /// never times out (ADR 0049).
  ///
  /// [configDir] is a hive-owned folder of that process for harnesses that
  /// need a file. Never writes to the workspace or to the user's own
  /// configuration.
  Future<HiveMcpLaunch> prepareHiveMcp(
    AcpStdioMcpServer server, {
    required String configDir,
  });

  /// Tells the agent how to ask the human, naming the server given by
  /// [prepareHiveMcp].
  String get askHumanNote;

  /// Tells a subagent which MCP server exposes `message_parent` and
  /// `finish_subagent` when the session does not use the default `hive` server.
  ///
  /// Empty when the default `hive` server is used, so other harnesses' prompts
  /// stay unchanged.
  String get subagentMcpServerNote;

  /// Folders sent as `session/new` `additionalDirectories`.
  List<String> buildAdditionalDirectories({
    String? resultsDir,
    String? attachmentsDir,
  });

  /// Applies [model], [effort], and [fullPermissions] bypass mode to [session],
  /// returning the latest config options.
  Future<List<AcpConfigOption>> configureSession(
    AcpClient client,
    AcpNewSessionResult session, {
    required bool fullPermissions,
    required void Function(String message) warn,
    String? model,
    String? effort,
  });

  /// Reports the model catalog derived from a `session/new` response's
  /// [options], when a model option is present.
  void reportSessionCatalog(List<AcpConfigOption> options);

  /// Model identifier reported inside an ACP `usage_update` payload, or `null`
  /// when this harness does not include one.
  String? modelFromUsageUpdate(AcpUsageUpdate update);

  /// Opens a short-lived ACP session without sending a prompt and collects the
  /// commands announced through `available_commands_update`.
  ///
  /// Returns an empty list when the harness fails to start, times out, or does
  /// not announce commands before the first message.
  Future<List<AcpAvailableCommand>> readAvailableCommands({
    required String workingDirectory,
    Duration timeout = const Duration(seconds: 15),
    Duration waitForCommands = const Duration(seconds: 3),
    Duration settle = const Duration(milliseconds: 100),
  });
}
