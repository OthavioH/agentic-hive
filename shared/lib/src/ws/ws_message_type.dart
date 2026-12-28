/// Version of the WebSocket message protocol.
///
/// Increase it on any breaking change to [WsMessageType] payloads.
const wsProtocolVersion = 1;

/// Every message `type` the WebSocket protocol knows.
abstract final class WsMessageType {
  /// Server → client, sent once right after the connection opens.
  static const serverHello = 'server.hello';

  /// Server → client, answers a message the server could not handle.
  static const error = 'error';

  /// Server → client, broadcast when an agent `.md` file changes on disk.
  static const agentsChanged = 'agents.changed';

  /// Server → client, broadcast when a workspace workflow file changes on
  /// disk.
  static const workflowsChanged = 'workflows.changed';

  /// Server → client, broadcast when a workspace is registered, updated or
  /// unregistered.
  static const workspacesChanged = 'workspaces.changed';

  /// Server → client, broadcast when a worktree is created or removed.
  static const worktreesChanged = 'worktrees.changed';

  /// Server → client, broadcast when a harness's detected status changes.
  static const harnessStatusUpdated = 'harness.status_updated';

  /// Server → client, broadcast when an MCP server sign-in attempt starts,
  /// transitions, succeeds, fails, or is cancelled; payload is
  /// `McpSignInState.toJson()`.
  static const mcpSignInUpdated = 'harness.mcp_sign_in_updated';

  /// Server → client, broadcast when a harness's saved Model catalog changes
  /// or a listing with no saved catalog fails.
  static const modelCatalogChanged = 'modelCatalog.changed';

  /// Server → client, broadcast when runtime settings are updated.
  static const settingsUpdated = 'settings.updated';

  /// Server → client, broadcast when the automatic skill install records
  /// results.
  static const skillsAutoInstalled = 'skills.auto_installed';

  /// Client → server, subscribes the connection to `run.output` frames for a
  /// specific `runId`.
  static const runSubscribe = 'run.subscribe';

  /// Client → server, unsubscribes the connection from `run.output` frames for
  /// a specific `runId`.
  static const runUnsubscribe = 'run.unsubscribe';

  /// Server → client, broadcast globally when a run lifecycle/execution event
  /// is recorded.
  static const runEvent = 'run.event';

  /// Server → client, streamed to connections subscribed to `runId` when a
  /// node emits `stdout` or `stderr` output.
  static const runOutput = 'run.output';

  /// Client → server, subscribes the connection to `pty.output` frames for a
  /// `(runId, nodeId, attempt)` PTY session and requests scrollback replay.
  static const ptySubscribe = 'pty.subscribe';

  /// Client → server, unsubscribes the connection from `pty.output` frames for
  /// a `(runId, nodeId, attempt)` PTY session.
  static const ptyUnsubscribe = 'pty.unsubscribe';

  /// Server → client, streamed to connections subscribed to a PTY session with
  /// base64-encoded raw PTY output bytes.
  static const ptyOutput = 'pty.output';

  /// Client → server, sends base64-encoded keystroke/paste bytes to an active
  /// PTY session.
  static const ptyInput = 'pty.input';

  /// Client → server, resizes an active PTY session (`cols` and `rows`).
  static const ptyResize = 'pty.resize';

  /// Server → client, broadcast globally when a run creates a pending pause.
  static const pauseCreated = 'pause.created';

  /// Server → client, broadcast globally when a pending pause is answered or
  /// cancelled.
  static const pauseResolved = 'pause.resolved';

  /// Server → client, broadcast while a workflow deletion runs (ADR 0027).
  static const workflowDeleteProgress = 'workflow.delete.progress';

  /// Server → client, broadcast when a workflow deletion finished.
  static const workflowDeleted = 'workflow.deleted';

  /// Server → client, broadcast when a limit window crosses 70/90/100%.
  static const usageLimitThresholdCrossed = 'usage.threshold_crossed';

  /// Server → client, broadcast when a harness usage lane changes; payload is
  /// `HarnessUsageReport.toJson()`.
  static const usageUpdated = 'usage.updated';

  /// Server → client, broadcast when a workflow deletion failed.
  static const workflowDeleteFailed = 'workflow.delete.failed';

  /// Server → client, broadcast when a chat emits a turn or block event.
  static const chatEvent = 'chat.event';

  /// Client → server, notifies the backend that the user is viewing a chat.
  static const chatViewed = 'chat.viewed';

  /// Client → server, notifies the backend that the user closed a chat view.
  static const chatClosed = 'chat.closed';

  /// Server → client, broadcast when a hive subagent changes state or emits
  /// transcript/permission events (ADR 0052).
  static const subagentEvent = 'subagent.event';
}
