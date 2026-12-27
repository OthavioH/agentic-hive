import 'package:agentic_hive_shared/src/harnesses/harness_id.dart';
import 'package:agentic_hive_shared/src/harnesses/mcp_server_info.dart';
import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'mcp_server_config.freezed.dart';
part 'mcp_server_config.g.dart';

/// One command-line argument read from a harness's MCP server entry.
///
/// Arguments that appear to carry secrets (for example after `--token`,
/// `--api-key`, `-H`, or URLs with userinfo/query parameters) are returned as
/// [McpServerArg.secret] so their values never leave the backend (ADR 0047).
@Freezed(unionKey: 'type')
sealed class McpServerArg with _$McpServerArg {
  /// A non-secret literal argument value.
  const factory literal({required String value}) = McpServerArgLiteral;

  /// A masked argument whose stored value stays in the harness config.
  ///
  /// When the original argument had a `flag=value` form, [prefix] holds
  /// `flag=` so the UI can show which flag is masked and prepend it when
  /// replacing the value.
  const factory secret({required int originalIndex, String? prefix}) =
      McpServerArgSecret;

  /// Decodes an [McpServerArg]; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$McpServerArgFromJson);
}

/// Editable, secret-masked description of one MCP server stored in a harness's
/// user configuration (ADR 0047).
///
/// By design this contract never carries environment values, header values,
/// raw remote URLs, query parameters, URL userinfo/paths, or secret command
/// arguments.
@freezed
sealed class McpServerConfig with _$McpServerConfig {
  /// Creates an [McpServerConfig].
  const factory({
    required String name,
    required McpServerTransport transport,
    required bool enabled,
    @Default(false) bool isHive,
    @Default(true) bool canEdit,
    @Default(true) bool canRemove,

    /// Non-secret explanation when [canEdit] or [canRemove] is `false`.
    String? readOnlyReason,

    /// Executable name or path for `stdio` servers; `null` otherwise.
    String? command,

    /// Masked argument list for `stdio` servers.
    @Default(<McpServerArg>[]) List<McpServerArg> args,

    /// Safe remote origin (`scheme://host[:port]`) with userinfo, path, query,
    /// and fragment stripped; `null` for `stdio` or unparsable URLs.
    String? host,

    /// True when a remote URL is stored and intentionally hidden from reads.
    @Default(false) bool urlMasked,

    /// Sorted environment variable key names (never values).
    @Default(<String>[]) List<String> envKeys,

    /// Sorted HTTP header key names (never values).
    @Default(<String>[]) List<String> headerKeys,

    /// True when the entry has harness-specific fields preserved on edit
    /// (for example `env_vars`, `env_http_headers`, `timeoutSeconds`).
    @Default(false) bool hasPreservedExtras,
  }) = _McpServerConfig;

  /// Decodes an [McpServerConfig]; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$McpServerConfigFromJson);
}

/// Response body for `/api/v1/harnesses/:id/mcp/servers` CRUD endpoints.
@freezed
sealed class HarnessMcpConfigListResponse with _$HarnessMcpConfigListResponse {
  /// Creates a [HarnessMcpConfigListResponse].
  const factory({
    required HarnessId harnessId,
    required bool supported,
    required McpServerReach reach,
    @Default(<McpServerTransport>[])
    List<McpServerTransport> supportedTransports,
    @Default(<McpServerConfig>[]) List<McpServerConfig> servers,
    @Default(false) bool supportsSignIn,
    String? signInInstructions,
    String? message,
  }) = _HarnessMcpConfigListResponse;

  /// Decodes a [HarnessMcpConfigListResponse]; throws a [FormatException] on a
  /// bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$HarnessMcpConfigListResponseFromJson);
}

/// One environment variable or HTTP header patch in a [SaveMcpServerRequest].
///
/// Setting [keepExisting] to `true` instructs the backend to keep the stored
/// value for [key] verbatim without ever exposing it to the app.
@freezed
sealed class McpSecretEntryPatch with _$McpSecretEntryPatch {
  /// Creates an [McpSecretEntryPatch].
  const factory({
    required String key,
    String? value,
    @Default(false) bool keepExisting,
  }) = _McpSecretEntryPatch;

  /// Decodes an [McpSecretEntryPatch]; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$McpSecretEntryPatchFromJson);
}

/// One command-line argument submitted in a [SaveMcpServerRequest].
@Freezed(unionKey: 'type')
sealed class McpServerArgInput with _$McpServerArgInput {
  /// Sets this argument to a new literal [value].
  const factory literal({required String value}) = McpServerArgInputLiteral;

  /// Preserves the existing argument at [originalIndex] on edit.
  const factory keepExisting({required int originalIndex}) =
      McpServerArgInputKeepExisting;

  /// Decodes an [McpServerArgInput]; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$McpServerArgInputFromJson);
}

/// Request body for adding or editing an MCP server in a harness's user
/// configuration.
@freezed
sealed class SaveMcpServerRequest with _$SaveMcpServerRequest {
  /// Creates a [SaveMcpServerRequest].
  const factory({
    required McpServerTransport transport,

    /// Required when adding a server; on edit the URL path parameter is
    /// authoritative and must match when provided.
    String? name,

    /// Executable name or path for `stdio` servers.
    String? command,

    /// Arguments for `stdio` servers.
    @Default(<McpServerArgInput>[]) List<McpServerArgInput> args,

    /// Remote URL for `http`/`sse` servers. On edit, `null` or blank keeps the
    /// existing stored URL when the transport remains remote.
    String? url,

    /// Desired environment entries for `stdio` servers; omitted keys are
    /// removed.
    @Default(<McpSecretEntryPatch>[]) List<McpSecretEntryPatch> env,

    /// Desired HTTP headers for `http`/`sse` servers; omitted keys are
    /// removed.
    @Default(<McpSecretEntryPatch>[]) List<McpSecretEntryPatch> headers,
  }) = _SaveMcpServerRequest;

  /// Decodes a [SaveMcpServerRequest]; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$SaveMcpServerRequestFromJson);
}
