import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/util/ids.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;

part 'app_database.g.dart';

/// Key/value facts about this installation, such as when it was created.
@DataClassName('AppMetadataEntry')
class AppMetadata extends Table {
  /// The fact's name, such as `installed_at`.
  TextColumn get key => text()();

  /// The fact's value, as text.
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Registered workspaces: a named entity with one unique root folder
/// (ADR 0025).
@DataClassName('WorkspaceRow')
@TableIndex(
  name: 'idx_workspaces_root_path',
  columns: {#rootPath},
  unique: true,
)
class Workspaces extends Table {
  /// Unique workspace identifier.
  TextColumn get id => text()();

  /// Human-readable workspace name (defaults to the folder name).
  TextColumn get name => text()();

  /// Normalized absolute path of the workspace root folder; unique.
  TextColumn get rootPath => text()();

  /// Whether the root folder was a git repository when registered.
  BoolColumn get isGit => boolean()();

  /// UTC ISO-8601 creation timestamp.
  TextColumn get createdAt => text()();

  /// UTC ISO-8601 last-updated timestamp.
  TextColumn get updatedAt => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Saved workflow definitions (graph recipes).
@DataClassName('WorkflowRow')
class Workflows extends Table {
  /// Unique workflow identifier.
  TextColumn get id => text()();

  /// Human-readable workflow name.
  TextColumn get name => text()();

  /// Optional workflow description.
  TextColumn get description => text().nullable()();

  /// Serialized JSON containing `nodes`, `edges`, `entryNodeId`, and
  /// `schemaVersion`.
  TextColumn get definitionJson => text()();

  /// UTC ISO-8601 creation timestamp.
  TextColumn get createdAt => text()();

  /// UTC ISO-8601 last-updated timestamp.
  TextColumn get updatedAt => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Execution runs of saved workflows.
@DataClassName('RunRow')
@TableIndex(name: 'idx_runs_workspace_id', columns: {#workspaceId})
@TableIndex(name: 'idx_runs_parent_run_id', columns: {#parentRunId})
class Runs extends Table {
  /// Unique run identifier.
  TextColumn get id => text()();

  /// Optional identifier of the source workflow (null if deleted or ad-hoc).
  TextColumn get workflowId => text().nullable()();

  /// Snapshot of the workflow name at run start.
  TextColumn get workflowName => text()();

  /// Frozen JSON snapshot of the `Workflow` definition at run start.
  TextColumn get workflowDefinitionJson => text()();

  /// Root folder of the run's workspace.
  TextColumn get workspaceRoot => text().named('workspace_path')();

  /// Owning [Workspaces] row. Nullable only because migration 7 to 8 adds the
  /// column and back-fills it; every new run sets it.
  TextColumn get workspaceId => text().nullable().references(
    Workspaces,
    #id,
    onDelete: KeyAction.cascade,
  )();

  /// Current run status name.
  TextColumn get status => text()();

  /// UTC ISO-8601 start timestamp.
  TextColumn get startedAt => text()();

  /// Optional UTC ISO-8601 completion timestamp.
  TextColumn get finishedAt => text().nullable()();

  /// Optional error message when the run failed or was interrupted.
  TextColumn get errorMessage => text().nullable()();

  /// Workspace isolation mode (`direct` or `worktree`).
  TextColumn get isolationMode =>
      text().withDefault(const Constant('direct'))();

  /// Optional path to the isolated git worktree created for this run.
  TextColumn get worktreePath => text().nullable()();

  /// Optional branch name (`hive/<runId>`) for an isolated git worktree.
  TextColumn get worktreeBranch => text().nullable()();

  /// Optional free-text run input passed to the entry node.
  TextColumn get input => text().nullable()();

  /// Optional identifier of the parent run when this run is a child run.
  TextColumn get parentRunId => text().nullable()();

  /// Optional identifier of the fan-out node in the parent run.
  TextColumn get parentNodeId => text().nullable()();

  /// Optional 0-based index of this child within the fan-out execution.
  IntColumn get childIndex => integer().nullable()();

  /// Optional display name of this child within the fan-out execution.
  TextColumn get childName => text().nullable()();

  /// Optional JSON list of Run attachment metadata (no bytes, ADR 0030).
  TextColumn get attachmentsJson => text().nullable()();

  /// Whether this run created its worktree branch during preparation
  /// (ADR 0032).
  BoolColumn get worktreeBranchCreated => boolean().nullable()();

  /// Base commit SHA resolved before creating the worktree branch (ADR 0032).
  TextColumn get worktreeBaseCommit => text().nullable()();

  /// Full permissions copied from the settings at start (ADR 0034).
  BoolColumn get fullPermissions =>
      boolean().withDefault(const Constant(false))();

  /// Whether to remove this run's temporary worktree on finish (ADR 0037).
  BoolColumn get removeWorktreeOnFinish =>
      boolean().withDefault(const Constant(false))();

  /// Whether this run created a temporary worktree for itself (ADR 0037).
  BoolColumn get worktreeTemporary =>
      boolean().withDefault(const Constant(false))();

  /// Outcome of automatic temporary worktree cleanup (ADR 0037).
  TextColumn get worktreeCleanup =>
      text().withDefault(const Constant('none'))();

  /// Total accumulated paused and interrupted time in milliseconds.
  IntColumn get pausedDurationMs => integer().withDefault(const Constant(0))();

  /// UTC ISO-8601 timestamp when the current pause or interruption began, or
  /// `null` when the run is not paused or interrupted.
  TextColumn get pausedSince => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Per-node execution checkpoints for a [Runs] row.
@DataClassName('CheckpointRow')
@TableIndex(name: 'idx_checkpoints_run_sequence', columns: {#runId, #sequence})
class Checkpoints extends Table {
  /// Unique checkpoint identifier.
  TextColumn get id => text()();

  /// Owning run identifier.
  TextColumn get runId =>
      text().references(Runs, #id, onDelete: KeyAction.cascade)();

  /// Monotonic 1-based sequence number within [runId].
  IntColumn get sequence => integer()();

  /// Node that just completed (null for an initial checkpoint).
  TextColumn get completedNodeId => text().nullable()();

  /// JSON-encoded list of node IDs pending execution.
  TextColumn get pendingNodeIdsJson => text()();

  /// JSON-encoded map of edge ID to retry attempt count.
  TextColumn get attemptsByEdgeJson => text()();

  /// Global consecutive infrastructure failure count.
  IntColumn get circuitBreakerCount => integer()();

  /// JSON-encoded map of node ID to structured output map.
  TextColumn get nodeOutputsJson => text()();

  /// JSON-encoded map of node ID to 0-based fallback index.
  TextColumn get fallbackIndexByNodeIdJson =>
      text().withDefault(const Constant('{}'))();

  /// UTC ISO-8601 creation timestamp.
  TextColumn get createdAt => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {runId, sequence},
  ];
}

/// Append-only lifecycle and execution events for a [Runs] row.
@DataClassName('RunEventRow')
@TableIndex(name: 'idx_run_events_run_sequence', columns: {#runId, #sequence})
class RunEvents extends Table {
  /// Unique event identifier.
  TextColumn get id => text()();

  /// Owning run identifier.
  TextColumn get runId =>
      text().references(Runs, #id, onDelete: KeyAction.cascade)();

  /// Monotonic 1-based sequence number within [runId].
  IntColumn get sequence => integer()();

  /// Dot-notation `RunEventType` wire name.
  TextColumn get type => text()();

  /// Optional node identifier associated with this event.
  TextColumn get nodeId => text().nullable()();

  /// Optional edge identifier associated with this event.
  TextColumn get edgeId => text().nullable()();

  /// JSON-encoded structured event payload.
  TextColumn get payloadJson => text()();

  /// UTC ISO-8601 creation timestamp.
  TextColumn get createdAt => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {runId, sequence},
  ];
}

/// Workspace snapshots captured before nodes or restores for a [Runs] row.
@DataClassName('SnapshotRow')
@TableIndex(name: 'idx_snapshots_run_created_at', columns: {#runId, #createdAt})
class Snapshots extends Table {
  /// Unique snapshot identifier.
  TextColumn get id => text()();

  /// Owning run identifier.
  TextColumn get runId =>
      text().references(Runs, #id, onDelete: KeyAction.cascade)();

  /// Optional node identifier associated with this snapshot.
  TextColumn get nodeId => text().nullable()();

  /// Git commit hash in the run's shadow repository.
  TextColumn get commitHash => text()();

  /// Wire name of snapshot kind (`pre_node` or `safety_pre_restore`).
  TextColumn get kind => text()();

  /// Number of files added in this snapshot.
  IntColumn get addedCount => integer()();

  /// Number of files modified in this snapshot.
  IntColumn get modifiedCount => integer()();

  /// Number of files deleted in this snapshot.
  IntColumn get deletedCount => integer()();

  /// UTC ISO-8601 creation timestamp.
  TextColumn get createdAt => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Persisted runtime settings (key/value pairs).
@DataClassName('SettingRow')
class Settings extends Table {
  /// Setting key (for example `agents_dir`,
  /// `harness_override.claude_code`).
  TextColumn get key => text()();

  /// Setting value as text.
  TextColumn get value => text()();

  /// UTC ISO-8601 last-updated timestamp.
  TextColumn get updatedAt => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Durable human-in-the-loop pauses for a [Runs] row.
@DataClassName('PauseRow')
@TableIndex(
  name: 'idx_pauses_status_created_at',
  columns: {#status, #createdAt},
)
@TableIndex(name: 'idx_pauses_run_status', columns: {#runId, #status})
class Pauses extends Table {
  /// Unique pause identifier.
  TextColumn get id => text()();

  /// Owning run identifier.
  TextColumn get runId =>
      text().references(Runs, #id, onDelete: KeyAction.cascade)();

  /// Id of the parent run when the pause belongs to a fan-out child run.
  TextColumn get parentRunId => text().nullable()();

  /// Node identifier that requested the pause.
  TextColumn get nodeId => text()();

  /// Pause kind wire name (`humanApproval`, `askHuman` or
  /// `permissionRequest`).
  TextColumn get kind => text()();

  /// Pause status wire name (`pending`, `answered`, or `cancelled`).
  TextColumn get status => text()();

  /// Snapshot of the workflow name at pause time.
  TextColumn get workflowName => text()();

  /// Snapshot of the node label at pause time.
  TextColumn get nodeLabel => text()();

  /// Optional title for `humanApproval` pauses.
  TextColumn get title => text().nullable()();

  /// Optional instructions for `humanApproval` pauses.
  TextColumn get instructions => text().nullable()();

  /// Whether free-form feedback is allowed for `humanApproval` pauses.
  BoolColumn get allowFeedback => boolean().withDefault(const Constant(true))();

  /// Legacy question text for `askHuman` pauses (superseded in v17 by
  /// [questionsJson]).
  TextColumn get question => text().nullable()();

  /// Legacy JSON-encoded list of suggested answer options for `askHuman` pauses
  /// (superseded in v17 by [questionsJson]).
  TextColumn get optionsJson => text()();

  /// Approval decision (`approved` or `rejected`) when answered.
  TextColumn get decision => text().nullable()();

  /// Optional reviewer feedback when answered.
  TextColumn get feedback => text().nullable()();

  /// Chosen option id of an answered `permissionRequest` pause (also legacy
  /// `askHuman` answer, superseded in v17 by [answersJson]).
  TextColumn get answer => text().nullable()();

  /// JSON-encoded original proposal value read from the source node.
  TextColumn get proposalJson => text().nullable()();

  /// Optional JSON Schema text snapshotted at pause creation.
  TextColumn get proposalSchema => text().nullable()();

  /// Label of the source node that produced the proposal.
  TextColumn get proposalSource => text().nullable()();

  /// JSON-encoded edited proposal value approved by the human.
  TextColumn get editedProposalJson => text().nullable()();

  /// UTC ISO-8601 creation timestamp.
  TextColumn get createdAt => text()();

  /// Optional UTC ISO-8601 resolution timestamp.
  TextColumn get answeredAt => text().nullable()();

  /// JSON-encoded `PermissionRequest` of a `permissionRequest` pause.
  TextColumn get permissionRequestJson => text().nullable()();

  /// JSON-encoded ordered `Question` list of an `askHuman` pause.
  TextColumn get questionsJson => text().nullable()();

  /// JSON-encoded ordered answers of an answered `askHuman` pause.
  TextColumn get answersJson => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Persisted usage limit threshold announcements per harness, window and cycle.
@DataClassName('UsageLimitAnnouncementRow')
class UsageLimitAnnouncements extends Table {
  /// Harness wire name (`antigravity`, `codex`, `claude_code`, etc.).
  TextColumn get harnessId => text()();

  /// Limit window identifier within the harness.
  TextColumn get windowId => text()();

  /// Cycle key (`resetsAt` UTC ISO-8601, `resetText`, or empty string).
  TextColumn get cycleKey => text()();

  /// Highest announced threshold (`70`, `90`, or `100`).
  IntColumn get threshold => integer()();

  /// Optional UTC ISO-8601 reset timestamp for pruning expired cycles.
  TextColumn get resetsAt => text().nullable()();

  /// UTC ISO-8601 timestamp when this threshold was announced.
  TextColumn get announcedAt => text()();

  @override
  Set<Column<Object>> get primaryKey => {harnessId, windowId, cycleKey};
}

/// Direct conversations with a harness outside runs.
@DataClassName('ChatRow')
@TableIndex(name: 'idx_chats_workspace_id', columns: {#workspaceId})
@TableIndex(name: 'idx_chats_last_used_at', columns: {#lastUsedAt})
class Chats extends Table {
  /// Unique chat identifier.
  TextColumn get id => text()();

  /// Display title (empty until the first message is sent).
  TextColumn get title => text()();

  /// Optional owning [Workspaces] row; null for scratch chats.
  TextColumn get workspaceId => text().nullable().references(
    Workspaces,
    #id,
    onDelete: KeyAction.cascade,
  )();

  /// Target kind wire name (`scratch`, `primary_checkout`, or `worktree`).
  TextColumn get targetKind => text()();

  /// Target folder path on disk.
  TextColumn get targetPath => text()();

  /// Optional worktree identifier when [targetKind] is `worktree`.
  TextColumn get worktreeId => text().nullable()();

  /// Selected harness wire name.
  TextColumn get harnessId => text()();

  /// Optional model override; null uses the harness default.
  TextColumn get model => text().nullable()();

  /// Optional effort override; null uses the harness default.
  TextColumn get effort => text().nullable()();

  /// Optional agent identifier.
  TextColumn get agentId => text().nullable()();

  /// Whether full permissions are enabled for this chat.
  BoolColumn get fullPermissions => boolean()();

  /// Optional ACP external session identifier for resuming sessions.
  TextColumn get externalSessionId => text().nullable()();

  /// Optional JSON-encoded [ChatContextUsage] last reported by the harness.
  TextColumn get contextUsageJson => text().nullable()();

  /// Why the message queue is paused (`stopped`, `failed`, etc.); null while
  /// it advances by itself.
  TextColumn get queuePauseReason => text().nullable()();

  /// UTC ISO-8601 creation timestamp.
  TextColumn get createdAt => text()();

  /// UTC ISO-8601 last-updated timestamp.
  TextColumn get updatedAt => text()();

  /// UTC ISO-8601 last-used timestamp for ordering and preset selection.
  TextColumn get lastUsedAt => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Turns within a chat (one user message and the agent's reply).
@DataClassName('ChatTurnRow')
@TableIndex(
  name: 'idx_chat_turns_chat_sequence',
  columns: {#chatId, #sequence},
  unique: true,
)
class ChatTurns extends Table {
  /// Unique turn identifier.
  TextColumn get id => text()();

  /// Owning [Chats] row.
  TextColumn get chatId =>
      text().references(Chats, #id, onDelete: KeyAction.cascade)();

  /// 1-based monotonic sequence number within the chat.
  IntColumn get sequence => integer()();

  /// Turn status wire name (`running`, `waiting`, `completed`, etc.).
  TextColumn get status => text()();

  /// Optional error message when the turn failed.
  TextColumn get errorMessage => text().nullable()();

  /// UTC ISO-8601 start timestamp.
  TextColumn get startedAt => text()();

  /// Optional UTC ISO-8601 finish timestamp.
  TextColumn get finishedAt => text().nullable()();

  /// Harness wire name that ran this turn; null on turns before ADR 0044.
  TextColumn get harnessId => text().nullable()();

  /// Model override used for this turn, or null for the harness default.
  TextColumn get model => text().nullable()();

  /// Reasoning effort override for this turn, or null for the harness default.
  TextColumn get effort => text().nullable()();

  /// Agent identifier selected for this turn, or null when none.
  TextColumn get agentId => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Timeline blocks within a chat.
@DataClassName('ChatBlockRow')
@TableIndex(
  name: 'idx_chat_blocks_chat_sequence',
  columns: {#chatId, #sequence},
)
class ChatBlocks extends Table {
  /// Unique block identifier.
  TextColumn get id => text()();

  /// Owning [Chats] row.
  TextColumn get chatId =>
      text().references(Chats, #id, onDelete: KeyAction.cascade)();

  /// Optional owning [ChatTurns] row; null for system dividers.
  TextColumn get turnId => text().nullable().references(
    ChatTurns,
    #id,
    onDelete: KeyAction.cascade,
  )();

  /// Monotonic sequence number within the chat.
  IntColumn get sequence => integer()();

  /// Union discriminator (`userMessage`, `agentMessage`, `thought`, etc.).
  TextColumn get type => text()();

  /// Serialized `ChatBlock` JSON payload.
  TextColumn get payloadJson => text()();

  /// UTC ISO-8601 creation timestamp.
  TextColumn get createdAt => text()();

  /// UTC ISO-8601 last-updated timestamp.
  TextColumn get updatedAt => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Questions a chat turn asked the human that have no answer yet.
@DataClassName('ChatPendingQuestionRow')
class ChatPendingQuestions extends Table {
  /// Unique question request identifier.
  TextColumn get id => text()();

  /// Owning [Chats] row.
  TextColumn get chatId =>
      text().references(Chats, #id, onDelete: KeyAction.cascade)();

  /// [ChatTurns] row that asked.
  TextColumn get turnId =>
      text().references(ChatTurns, #id, onDelete: KeyAction.cascade)();

  /// JSON-encoded ordered list of `Question` objects.
  TextColumn get questionsJson => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Messages of a chat that wait to start the next turn.
@DataClassName('ChatQueuedMessageRow')
@TableIndex(
  name: 'idx_chat_queued_messages_chat_position',
  columns: {#chatId, #position},
)
class ChatQueuedMessages extends Table {
  /// Unique queued message identifier.
  TextColumn get id => text()();

  /// Owning [Chats] row.
  TextColumn get chatId =>
      text().references(Chats, #id, onDelete: KeyAction.cascade)();

  /// Order within the chat; the lowest starts first.
  IntColumn get position => integer()();

  /// Message text; may be empty when there are attachments or review comments.
  TextColumn get body => text()();

  /// JSON-encoded list of [ChatReviewComment]s sent with this queued message.
  TextColumn get reviewCommentsJson =>
      text().withDefault(const Constant('[]'))();

  /// UTC ISO-8601 creation timestamp.
  TextColumn get createdAt => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Unsent review comments left on files or lines in a chat (ADR 0051).
@DataClassName('ChatReviewCommentRow')
@TableIndex(
  name: 'idx_chat_review_comments_chat_created_at',
  columns: {#chatId, #createdAt},
)
class ChatReviewComments extends Table {
  /// Unique review comment identifier.
  TextColumn get id => text()();

  /// Owning [Chats] row.
  TextColumn get chatId =>
      text().references(Chats, #id, onDelete: KeyAction.cascade)();

  /// Normalized POSIX path relative to the chat folder.
  TextColumn get path => text()();

  /// 1-based start line, or null for a file-level comment.
  IntColumn get startLine => integer().nullable()();

  /// 1-based inclusive end line for a range, or null for a single line or
  /// file-level comment.
  IntColumn get endLine => integer().nullable()();

  /// Diff side wire name (`new` or `old`).
  TextColumn get side => text().withDefault(const Constant('new'))();

  /// Quoted code snippet from the commented line(s).
  TextColumn get quotedCode => text().withDefault(const Constant(''))();

  /// User's comment text.
  TextColumn get body => text()();

  /// UTC ISO-8601 creation timestamp.
  TextColumn get createdAt => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// File attachments belonging to a chat.
@DataClassName('ChatAttachmentRow')
@TableIndex(name: 'idx_chat_attachments_chat_id', columns: {#chatId})
class ChatAttachments extends Table {
  /// Unique attachment identifier.
  TextColumn get id => text()();

  /// Owning [Chats] row.
  TextColumn get chatId =>
      text().references(Chats, #id, onDelete: KeyAction.cascade)();

  /// Optional [ChatBlocks] row that references this attachment.
  TextColumn get blockId => text().nullable().references(
    ChatBlocks,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// [ChatQueuedMessages] row that holds this attachment until it is sent.
  TextColumn get queuedMessageId => text().nullable().references(
    ChatQueuedMessages,
    #id,
    onDelete: KeyAction.cascade,
  )();

  /// Backend-only stored filename inside the chat's attachments directory.
  TextColumn get storedFileName => text()();

  /// Original display filename.
  TextColumn get fileName => text()();

  /// MIME type of the attached file.
  TextColumn get mimeType => text()();

  /// File size in bytes.
  IntColumn get sizeBytes => integer()();

  /// Attachment kind wire name (`image` or `document`).
  TextColumn get kind => text()();

  /// UTC ISO-8601 creation timestamp.
  TextColumn get createdAt => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Saved Model catalog per harness node type (ADR 0045).
@DataClassName('ModelCatalogRow')
class ModelCatalogs extends Table {
  /// Harness node type (for example `harness.codex`).
  TextColumn get nodeType => text()();

  /// JSON-encoded `ModelCatalog`.
  TextColumn get catalogJson => text()();

  /// Listing source (`native`, `acp`, or `session`).
  TextColumn get source => text()();

  /// UTC ISO-8601 timestamp when the listing completed.
  TextColumn get listedAt => text()();

  /// Resolved path of the harness executable at listing time.
  TextColumn get executablePath => text().nullable()();

  /// UTC ISO-8601 modified timestamp of the executable at listing time.
  TextColumn get executableModifiedAt => text().nullable()();

  /// File size in bytes of the executable at listing time.
  IntColumn get executableSize => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {nodeType};
}

/// Latest valid usage snapshot per harness (spec #548).
class HarnessUsageSnapshots extends Table {
  /// Wire name of the harness (`HarnessId.wireName`).
  TextColumn get harnessId => text()();

  /// UTC ISO-8601 timestamp when the snapshot was captured.
  TextColumn get checkedAt => text()();

  /// JSON-encoded `List<UsageLimitGroup>`.
  TextColumn get groupsJson => text()();

  /// UTC ISO-8601 timestamp when the row was last written.
  TextColumn get updatedAt => text()();

  @override
  Set<Column<Object>> get primaryKey => {harnessId};
}

/// Hive subagents started from chats or workflow nodes (ADR 0052).
@DataClassName('SubagentRow')
@TableIndex(name: 'idx_subagents_chat_id', columns: {#chatId})
@TableIndex(name: 'idx_subagents_run_node', columns: {#runId, #nodeId})
class Subagents extends Table {
  /// Unique subagent identifier.
  TextColumn get id => text()();

  /// Owner kind wire name (`chat` or `run_node`).
  TextColumn get ownerKind => text()();

  /// Owning [Chats] row when started from a chat.
  TextColumn get chatId =>
      text().nullable().references(Chats, #id, onDelete: KeyAction.cascade)();

  /// Owning [Runs] row when started from a workflow node.
  TextColumn get runId =>
      text().nullable().references(Runs, #id, onDelete: KeyAction.cascade)();

  /// Owning node ID when started from a workflow node.
  TextColumn get nodeId => text().nullable()();

  /// Owning 1-based attempt number when started from a workflow node.
  IntColumn get attempt => integer().nullable()();

  /// Unique name among the owning main agent's subagents.
  TextColumn get name => text()();

  /// Task prompt assigned to the subagent.
  TextColumn get task => text()();

  /// Harness wire name (`HarnessId.wireName`).
  TextColumn get harnessId => text()();

  /// Optional model name; null uses the harness default.
  TextColumn get model => text().nullable()();

  /// Optional effort level; null uses the harness default.
  TextColumn get effort => text().nullable()();

  /// Optional agent ID; null runs without an agent prompt.
  TextColumn get agentId => text().nullable()();

  /// Inherited Full permissions setting from the main agent.
  BoolColumn get fullPermissions =>
      boolean().withDefault(const Constant(false))();

  /// Working directory where the subagent runs.
  TextColumn get targetPath => text()();

  /// Worktree path when the subagent has its own worktree.
  TextColumn get worktreePath => text().nullable()();

  /// Worktree branch name when the subagent has its own worktree.
  TextColumn get worktreeBranch => text().nullable()();

  /// Whether the subagent's worktree has been removed.
  BoolColumn get worktreeRemoved =>
      boolean().withDefault(const Constant(false))();

  /// Current lifecycle status wire name (`running`, `finished`, `failed`,
  /// `cancelled`).
  TextColumn get status => text()();

  /// Final answer reported through `finish_subagent`.
  TextColumn get finalAnswer => text().nullable()();

  /// Error or cancellation reason, if any.
  TextColumn get errorMessage => text().nullable()();

  /// UTC ISO-8601 creation timestamp.
  TextColumn get createdAt => text()();

  /// UTC ISO-8601 last-updated timestamp.
  TextColumn get updatedAt => text()();

  /// UTC ISO-8601 completion timestamp, if finished/failed/cancelled.
  TextColumn get finishedAt => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Persisted transcript blocks of a [Subagents] row (ADR 0052).
@DataClassName('SubagentBlockRow')
@TableIndex(
  name: 'idx_subagent_blocks_subagent_seq',
  columns: {#subagentId, #sequence},
)
class SubagentBlocks extends Table {
  /// Unique block identifier.
  TextColumn get id => text()();

  /// Owning [Subagents] row.
  TextColumn get subagentId =>
      text().references(Subagents, #id, onDelete: KeyAction.cascade)();

  /// Monotonic sequence number within [subagentId].
  IntColumn get sequence => integer()();

  /// Union discriminator matching `ChatBlock`.
  TextColumn get type => text()();

  /// Serialized `ChatBlock` JSON payload.
  TextColumn get payloadJson => text()();

  /// UTC ISO-8601 creation timestamp.
  TextColumn get createdAt => text()();

  /// UTC ISO-8601 last-updated timestamp.
  TextColumn get updatedAt => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// The backend's SQLite database.
///
/// Raise [schemaVersion] and add a step to [migration] for every schema
/// change; never edit a migration that has shipped.
@DriftDatabase(
  tables: [
    AppMetadata,
    Workflows,
    Runs,
    Checkpoints,
    RunEvents,
    Settings,
    Snapshots,
    Pauses,
    Workspaces,
    UsageLimitAnnouncements,
    Chats,
    ChatTurns,
    ChatBlocks,
    ChatAttachments,
    ChatPendingQuestions,
    ChatQueuedMessages,
    ChatReviewComments,
    ModelCatalogs,
    HarnessUsageSnapshots,
    Subagents,
    SubagentBlocks,
  ],
)
class AppDatabase extends _$AppDatabase {
  /// Wraps an already opened query executor [e]; tests pass an in-memory
  /// one.
  new(super.e);

  /// Opens (and creates, if needed) the database file on a background isolate.
  factory open(File file) =>
      AppDatabase(NativeDatabase.createInBackground(file));

  /// Metadata key holding the UTC time the database was created.
  static const installedAtKey = 'installed_at';

  @override
  int get schemaVersion => 29;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    // One commit for the whole schema: each autocommitted statement is its own
    // disk sync, and a crash midway would leave a half-created database.
    onCreate: (m) => transaction(() async {
      await m.createAll();
      await into(appMetadata).insert(
        AppMetadataCompanion.insert(
          key: installedAtKey,
          value: DateTime.now().toUtc().toIso8601String(),
        ),
      );
    }),
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(workflows);
      }
      if (from < 3) {
        await m.createTable(runs);
        await m.createTable(checkpoints);
        await m.createTable(runEvents);
        await m.createIndex(idxCheckpointsRunSequence);
        await m.createIndex(idxRunEventsRunSequence);
      }
      if (from < 4) {
        await m.createTable(settings);
      }
      if (from < 5) {
        if (from >= 3) {
          await m.addColumn(runs, runs.isolationMode);
          await m.addColumn(runs, runs.worktreePath);
          await m.addColumn(runs, runs.worktreeBranch);
        }
        await m.createTable(snapshots);
        await m.createIndex(idxSnapshotsRunCreatedAt);
      }
      if (from < 6) {
        await m.createTable(pauses);
        await m.createIndex(idxPausesStatusCreatedAt);
        await m.createIndex(idxPausesRunStatus);
      }
      if (from < 7) {
        if (from >= 3) {
          await m.addColumn(runs, runs.input);
        }
      }
      if (from < 8) {
        await m.createTable(workspaces);
        await m.createIndex(idxWorkspacesRootPath);
        if (from >= 3) {
          await m.addColumn(runs, runs.workspaceId);
        }
        await m.createIndex(idxRunsWorkspaceId);
        await _attachRunsToWorkspaces();
      }
      if (from < 9) {
        if (from >= 6) {
          await m.addColumn(pauses, pauses.proposalJson);
          await m.addColumn(pauses, pauses.proposalSchema);
          await m.addColumn(pauses, pauses.proposalSource);
          await m.addColumn(pauses, pauses.editedProposalJson);
        }
      }
      if (from < 10) {
        if (from >= 3) {
          await m.addColumn(runs, runs.parentRunId);
          await m.addColumn(runs, runs.parentNodeId);
          await m.addColumn(runs, runs.childIndex);
          await m.addColumn(runs, runs.childName);
        }
        await m.createIndex(idxRunsParentRunId);
      }
      if (from < 11) {
        if (from >= 6) {
          await m.addColumn(pauses, pauses.parentRunId);
        }
      }
      if (from < 12) {
        if (from >= 3) {
          await m.addColumn(runs, runs.attachmentsJson);
        }
      }
      if (from < 13) {
        if (from >= 3) {
          await m.addColumn(checkpoints, checkpoints.fallbackIndexByNodeIdJson);
        }
      }
      if (from < 14) {
        if (from >= 3) {
          await m.addColumn(runs, runs.worktreeBranchCreated);
          await m.addColumn(runs, runs.worktreeBaseCommit);
        }
      }
      if (from < 15) {
        if (from >= 3) {
          await m.addColumn(runs, runs.fullPermissions);
        }
      }
      if (from < 16) {
        // Older databases create `pauses` with the column (version 6).
        if (from >= 6) {
          await m.addColumn(pauses, pauses.permissionRequestJson);
        }
      }
      if (from < 17) {
        if (from >= 6) {
          await m.addColumn(pauses, pauses.questionsJson);
          await m.addColumn(pauses, pauses.answersJson);
          await _migrateAskHumanQuestions();
        }
      }
      if (from < 18) {
        if (from >= 3) {
          await m.addColumn(runs, runs.removeWorktreeOnFinish);
          await m.addColumn(runs, runs.worktreeTemporary);
          await m.addColumn(runs, runs.worktreeCleanup);
        }
      }
      if (from < 19) {
        await m.createTable(usageLimitAnnouncements);
      }
      if (from < 20) {
        await m.createTable(chats);
        await m.createTable(chatTurns);
        await m.createTable(chatBlocks);
        await m.createTable(chatAttachments);
        await m.createIndex(idxChatsWorkspaceId);
        await m.createIndex(idxChatsLastUsedAt);
        await m.createIndex(idxChatTurnsChatSequence);
        await m.createIndex(idxChatBlocksChatSequence);
        await m.createIndex(idxChatAttachmentsChatId);
      }
      if (from == 20) {
        await m.addColumn(chatTurns, chatTurns.harnessId);
        await m.addColumn(chatTurns, chatTurns.model);
        await m.addColumn(chatTurns, chatTurns.effort);
        await m.addColumn(chatTurns, chatTurns.agentId);
      }
      if (from < 22) {
        await m.createTable(harnessUsageSnapshots);
      }
      if (from < 23) {
        await m.createTable(modelCatalogs);
      }
      if (from < 24) {
        if (from >= 3) {
          await m.addColumn(runs, runs.pausedDurationMs);
          await m.addColumn(runs, runs.pausedSince);
          await _backfillRunPausedDurations();
        }
      }
      if (from < 25) {
        await m.createTable(chatPendingQuestions);
      }
      if (from < 26) {
        if (from >= 20) {
          await m.addColumn(chats, chats.contextUsageJson);
        }
      }
      if (from < 27) {
        await m.createTable(chatQueuedMessages);
        await m.createIndex(idxChatQueuedMessagesChatPosition);
        if (from >= 20) {
          await m.addColumn(chats, chats.queuePauseReason);
          await m.addColumn(chatAttachments, chatAttachments.queuedMessageId);
        }
      }
      if (from < 28) {
        await m.createTable(subagents);
        await m.createTable(subagentBlocks);
        await m.createIndex(idxSubagentsChatId);
        await m.createIndex(idxSubagentsRunNode);
        await m.createIndex(idxSubagentBlocksSubagentSeq);
      }
      if (from < 29) {
        await m.createTable(chatReviewComments);
        await m.createIndex(idxChatReviewCommentsChatCreatedAt);
        if (from >= 27) {
          await m.addColumn(
            chatQueuedMessages,
            chatQueuedMessages.reviewCommentsJson,
          );
        }
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  /// Migration 7 to 8: creates one workspace per distinct run
  /// `workspace_path` (named after the folder) and attaches those runs to it
  /// (ADR 0025).
  Future<void> _attachRunsToWorkspaces() async {
    final rows = await customSelect(
      'SELECT workspace_path, MIN(started_at) AS first_started '
      'FROM runs GROUP BY workspace_path ORDER BY first_started ASC',
    ).get();
    final workspaceIdByKey = <String, String>{};
    final now = DateTime.now().toUtc().toIso8601String();
    for (final row in rows) {
      final path = row.read<String>('workspace_path');
      final key = p.canonicalize(path);
      var id = workspaceIdByKey[key];
      if (id == null) {
        id = randomId();
        workspaceIdByKey[key] = id;
        final rootPath = p.normalize(path);
        final name = p.basename(rootPath);
        await into(workspaces).insert(
          WorkspacesCompanion.insert(
            id: id,
            name: name.isEmpty ? rootPath : name,
            rootPath: rootPath,
            isGit:
                FileSystemEntity.typeSync(p.join(rootPath, '.git')) !=
                FileSystemEntityType.notFound,
            createdAt: now,
            updatedAt: now,
          ),
        );
      }
      await customUpdate(
        'UPDATE runs SET workspace_id = ? WHERE workspace_path = ?',
        variables: [Variable<String>(id), Variable<String>(path)],
        updates: {runs},
      );
    }
  }

  /// Migration 16 to 17: moves legacy single-question `askHuman` rows into
  /// `questions_json` and `answers_json`.
  Future<void> _migrateAskHumanQuestions() async {
    final rows = await customSelect(
      'SELECT id, question, options_json, answer '
      "FROM pauses WHERE kind = 'askHuman'",
    ).get();
    for (final row in rows) {
      final id = row.read<String>('id');
      final question = row.readNullable<String>('question');
      final optionsJson = row.read<String>('options_json');
      final answer = row.readNullable<String>('answer');
      final questions = question == null
          ? <Map<String, Object?>>[]
          : <Map<String, Object?>>[
              <String, Object?>{
                'question': question,
                'suggestions': jsonDecode(optionsJson),
              },
            ];
      final answers = answer == null ? null : <String>[answer];
      await customUpdate(
        'UPDATE pauses SET questions_json = ?, answers_json = ? WHERE id = ?',
        variables: [
          Variable<String>(jsonEncode(questions)),
          Variable<String>(answers == null ? null : jsonEncode(answers)),
          Variable<String>(id),
        ],
        updates: {pauses},
      );
    }
  }

  /// Migration 23 to 24: replays run lifecycle events to backfill
  /// `paused_duration_ms` and `paused_since` for existing runs.
  Future<void> _backfillRunPausedDurations() async {
    final runRows = await customSelect(
      'SELECT id, status, finished_at FROM runs',
    ).get();
    if (runRows.isEmpty) return;

    final eventRows = await customSelect(
      'SELECT run_id, type, created_at FROM run_events '
      "WHERE type IN ('run.paused','run.interrupted','run.resumed', "
      "'run.cancelling','run.cancelled','run.failed','run.succeeded', "
      "'run.cancellation_uncertain') "
      'ORDER BY run_id, sequence',
    ).get();

    final eventsByRunId = <String, List<({String type, DateTime at})>>{};
    for (final row in eventRows) {
      final runId = row.read<String>('run_id');
      final type = row.read<String>('type');
      final at = DateTime.parse(row.read<String>('created_at')).toUtc();
      eventsByRunId.putIfAbsent(runId, () => []).add((type: type, at: at));
    }

    for (final runRow in runRows) {
      final id = runRow.read<String>('id');
      final events = eventsByRunId[id];
      if (events == null || events.isEmpty) continue;

      var accumulatedMs = 0;
      DateTime? openSince;
      for (final event in events) {
        final target = switch (event.type) {
          'run.paused' => RunStatus.paused,
          'run.interrupted' => RunStatus.interrupted,
          'run.resumed' => RunStatus.running,
          'run.cancelling' => RunStatus.cancelling,
          'run.cancelled' => RunStatus.cancelled,
          'run.failed' => RunStatus.failed,
          'run.succeeded' => RunStatus.succeeded,
          'run.cancellation_uncertain' => RunStatus.cancellationUncertain,
          _ => null,
        };
        if (target == null) continue;
        final next = applyRunStatusPause(
          status: target,
          at: event.at,
          pausedDurationMs: accumulatedMs,
          pausedSince: openSince,
        );
        accumulatedMs = next.pausedDurationMs;
        openSince = next.pausedSince;
      }

      final status = RunStatus.fromName(runRow.read<String>('status'));
      final isPausedOrInterrupted =
          status == RunStatus.paused || status == RunStatus.interrupted;
      DateTime? finalPausedSince;
      if (isPausedOrInterrupted) {
        finalPausedSince = openSince;
      } else {
        final finishedAtStr = runRow.readNullable<String>('finished_at');
        if (openSince != null && finishedAtStr != null) {
          final finishedAt = DateTime.parse(finishedAtStr).toUtc();
          final closed = applyRunStatusPause(
            status: status,
            at: finishedAt,
            pausedDurationMs: accumulatedMs,
            pausedSince: openSince,
          );
          accumulatedMs = closed.pausedDurationMs;
        }
        finalPausedSince = null;
      }

      if (accumulatedMs == 0 && finalPausedSince == null) continue;

      if (finalPausedSince == null) {
        await customUpdate(
          'UPDATE runs SET paused_duration_ms = ?, paused_since = NULL '
          'WHERE id = ?',
          variables: [Variable<int>(accumulatedMs), Variable<String>(id)],
          updates: {runs},
        );
      } else {
        await customUpdate(
          'UPDATE runs SET paused_duration_ms = ?, paused_since = ? '
          'WHERE id = ?',
          variables: [
            Variable<int>(accumulatedMs),
            Variable<String>(finalPausedSince.toIso8601String()),
            Variable<String>(id),
          ],
          updates: {runs},
        );
      }
    }
  }
}
