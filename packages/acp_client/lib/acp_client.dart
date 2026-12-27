/// Pure Dart client for the Agent Client Protocol (ACP).
///
/// Speaks JSON-RPC 2.0 over newline-delimited JSON on any pair of byte
/// streams. The caller owns the process: spawn the agent and pass its stdout
/// as `input` and its stdin as `output`. See `AGENTS.md` in this package.
library;

export 'src/acp_client.dart';
export 'src/acp_tool_call_fields.dart';
export 'src/acp_types.dart';
export 'src/json_rpc.dart';
