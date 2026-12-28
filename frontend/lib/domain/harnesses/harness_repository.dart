import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Repository for querying and refreshing detected CLI harnesses.
abstract interface class HarnessRepository {
  /// Fetches the current list of detected harnesses from the backend.
  Future<Result<List<HarnessInfo>>> getHarnesses();

  /// Re-runs detection for all harnesses and returns the updated list.
  Future<Result<List<HarnessInfo>>> refreshAll();

  /// Re-runs detection for a single harness [id] and returns its updated info.
  Future<Result<HarnessInfo>> refreshHarness(HarnessId id);

  /// Installs or updates the Hive MCP server for [id] and returns its updated
  /// info.
  Future<Result<HarnessInfo>> installMcp(HarnessId id);

  /// Installs or updates the Agentic Hive skill for [id] and returns its
  /// updated info.
  Future<Result<HarnessInfo>> installSkill(
    HarnessId id, {
    required bool overwriteModified,
  });

  /// Removes the Agentic Hive skill for [id] and returns its updated info.
  Future<Result<HarnessInfo>> removeSkill(HarnessId id);

  /// Lists user-level MCP servers configured for [id] with secrets masked.
  Future<Result<HarnessMcpConfigListResponse>> listMcpServers(HarnessId id);

  /// Adds an MCP server to [id]'s user-level configuration.
  Future<Result<HarnessMcpConfigListResponse>> addMcpServer(
    HarnessId id,
    SaveMcpServerRequest request,
  );

  /// Updates [serverName] in [id]'s user-level configuration.
  Future<Result<HarnessMcpConfigListResponse>> updateMcpServer(
    HarnessId id,
    String serverName,
    SaveMcpServerRequest request,
  );

  /// Removes [serverName] from [id]'s user-level configuration.
  Future<Result<HarnessMcpConfigListResponse>> removeMcpServer(
    HarnessId id,
    String serverName,
  );

  /// Lists active and latest completed MCP sign-in states for [id].
  Future<Result<List<McpSignInState>>> listMcpSignInStates(HarnessId id);

  /// Starts browser-based sign-in for [serverName] in [id].
  Future<Result<McpSignInState>> startMcpSignIn(
    HarnessId id,
    String serverName, {
    String? chatId,
  });

  /// Cancels an active MCP sign-in for [serverName] in [id] and awaits
  /// confirmed process-tree exit.
  Future<Result<McpSignInState>> cancelMcpSignIn(
    HarnessId id,
    String serverName,
  );

  /// Broadcast stream of real-time harness status updates from the backend.
  Stream<HarnessInfo> watchHarnessUpdates();

  /// Broadcast stream of real-time MCP server sign-in state updates.
  Stream<McpSignInState> watchMcpSignInUpdates();
}
