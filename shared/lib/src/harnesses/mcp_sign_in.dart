import 'package:agentic_hive_shared/src/harnesses/harness_id.dart';
import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'mcp_sign_in.freezed.dart';
part 'mcp_sign_in.g.dart';

/// Lifecycle state of a browser-based MCP server sign-in attempt.
enum McpSignInStatus {
  /// The harness CLI sign-in subprocess is running and waiting for completion.
  @JsonValue('in_progress')
  inProgress,

  /// Termination was requested and the backend is confirming process-tree exit.
  @JsonValue('cancelling')
  cancelling,

  /// The harness CLI sign-in command exited with code `0`.
  @JsonValue('succeeded')
  succeeded,

  /// The harness CLI sign-in command failed to launch, exited non-zero, or
  /// timed out after its process tree exited.
  @JsonValue('failed')
  failed,

  /// The sign-in was cancelled and the backend confirmed the process tree
  /// exited (ADR 0009, ADR 0012).
  @JsonValue('cancelled')
  cancelled,

  /// Cancellation or timeout could not confirm that the process tree exited
  /// (ADR 0009, ADR 0012).
  @JsonValue('cancel_uncertain')
  cancelUncertain;

  /// Whether this status represents a completed sign-in attempt.
  bool get isTerminal => switch (this) {
    McpSignInStatus.inProgress || McpSignInStatus.cancelling => false,
    McpSignInStatus.succeeded ||
    McpSignInStatus.failed ||
    McpSignInStatus.cancelled ||
    McpSignInStatus.cancelUncertain => true,
  };

  /// Whether the sign-in subprocess is still active or being terminated.
  bool get isActive => !isTerminal;
}

/// Public, credential-free state of one MCP server sign-in attempt.
///
/// By design this contract never carries OAuth URLs, authorization codes,
/// tokens, stdout, or stderr (ADR 0047).
@freezed
sealed class McpSignInState with _$McpSignInState {
  /// Creates an [McpSignInState].
  const factory({
    required String sessionId,
    required HarnessId harnessId,
    required String serverName,
    required McpSignInStatus status,
    required DateTime startedAt,
    DateTime? finishedAt,

    /// Safe, sanitized status message (never raw CLI output or auth URLs).
    String? message,
  }) = _McpSignInState;

  /// Decodes an [McpSignInState]; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$McpSignInStateFromJson);
}

/// Response body for `GET /api/v1/harnesses/:id/mcp/sign-in`.
@freezed
sealed class HarnessMcpSignInListResponse with _$HarnessMcpSignInListResponse {
  /// Creates a [HarnessMcpSignInListResponse].
  const factory({@Default(<McpSignInState>[]) List<McpSignInState> sessions}) =
      _HarnessMcpSignInListResponse;

  /// Decodes a [HarnessMcpSignInListResponse]; throws a [FormatException] on a
  /// bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$HarnessMcpSignInListResponseFromJson);
}

/// Request body for `POST /api/v1/harnesses/:id/mcp/servers/:name/sign-in`.
@freezed
sealed class StartMcpSignInRequest with _$StartMcpSignInRequest {
  /// Creates a [StartMcpSignInRequest].
  const factory({
    /// Optional chat id when sign-in starts from a chat's Tools dialog so the
    /// backend resolves its target folder as the CLI working directory.
    String? chatId,
  }) = _StartMcpSignInRequest;

  /// Decodes a [StartMcpSignInRequest]; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$StartMcpSignInRequestFromJson);
}
