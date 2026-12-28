import 'package:agentic_hive_shared/src/harnesses/harness_id.dart';
import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'mcp_server_info.freezed.dart';
part 'mcp_server_info.g.dart';

/// Live state of an MCP server configured in a harness.
enum McpServerStatus {
  /// The harness confirmed a live connection to the server.
  @JsonValue('connected')
  connected,

  /// The server failed to start or connect.
  @JsonValue('failed')
  failed,

  /// The server requires user sign-in or authentication.
  @JsonValue('waiting_for_sign_in')
  waitingForSignIn,

  /// The server is disabled in the harness's configuration.
  @JsonValue('off')
  off,

  /// Live state could not be checked or the harness does not report it.
  @JsonValue('unknown')
  unknown,
}

/// Transport kind of an MCP server (without exposing secrets or command args).
enum McpServerTransport {
  /// Local stdio subprocess.
  @JsonValue('stdio')
  stdio,

  /// Remote HTTP (streamable HTTP) endpoint.
  @JsonValue('http')
  http,

  /// Remote Server-Sent Events endpoint.
  @JsonValue('sse')
  sse,

  /// Transport could not be determined.
  @JsonValue('unknown')
  unknown,
}

/// Where toggling an MCP server applies in the harness's own configuration
/// (ADR 0047).
enum McpServerReach {
  /// Stored for the current chat folder only (e.g. Claude Code).
  @JsonValue('this_folder')
  thisFolder,

  /// Stored in the harness's global configuration for every folder
  /// (e.g. Codex, Antigravity).
  @JsonValue('all_folders')
  allFolders,
}

/// Secret-free summary of one MCP server owned by a harness.
///
/// By design this contract never carries environment variables, headers, raw
/// URLs, query parameters, commands, or command arguments (ADR 0047).
@freezed
sealed class McpServerInfo with _$McpServerInfo {
  /// Creates an [McpServerInfo].
  const factory({
    required String name,
    required McpServerStatus status,
    required bool enabled,
    required McpServerReach reach,
    @Default(McpServerTransport.unknown) McpServerTransport transport,

    /// Safe remote origin (`scheme://host[:port]`) with userinfo, path, query,
    /// and fragment stripped; `null` for stdio or unparsable URLs.
    String? host,

    /// Non-secret explanation shown in a tooltip.
    String? reason,

    /// True for the `hive` server, whose switch controls `ask_human`.
    @Default(false) bool isHive,

    /// Whether the harness supports toggling this server from the app.
    @Default(true) bool canToggle,
  }) = _McpServerInfo;

  /// Decodes an [McpServerInfo]; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$McpServerInfoFromJson);
}

/// Response body for `GET /api/v1/chats/:id/mcp/servers` and
/// `PUT /api/v1/chats/:id/mcp/servers/:name`.
@freezed
sealed class HarnessMcpServersResponse with _$HarnessMcpServersResponse {
  /// Creates a [HarnessMcpServersResponse].
  const factory({
    required HarnessId harnessId,
    required McpServerReach defaultReach,
    required bool supported,
    required List<McpServerInfo> servers,
    @Default(false) bool supportsSignIn,
    String? signInInstructions,
    String? message,
  }) = _HarnessMcpServersResponse;

  /// Decodes a [HarnessMcpServersResponse]; throws a [FormatException] on a
  /// bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$HarnessMcpServersResponseFromJson);
}

/// Request body for `PUT /api/v1/chats/:id/mcp/servers/:name`.
@freezed
sealed class SetMcpServerEnabledRequest with _$SetMcpServerEnabledRequest {
  /// Creates a [SetMcpServerEnabledRequest].
  const factory({required bool enabled}) = _SetMcpServerEnabledRequest;

  /// Decodes a [SetMcpServerEnabledRequest]; throws a [FormatException] on a
  /// bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$SetMcpServerEnabledRequestFromJson);
}
