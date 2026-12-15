import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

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
}
