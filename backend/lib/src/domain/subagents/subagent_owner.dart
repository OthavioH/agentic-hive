import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Identifies the main agent that owns a set of hive subagents (ADR 0052).
sealed class SubagentOwner {
  const new();

  /// Owner kind for persistence.
  SubagentOwnerKind get kind;

  /// Stable map key for indexing in-memory state per owner.
  String get key;
}

/// A chat session owning subagents.
final class ChatSubagentOwner extends SubagentOwner {
  /// Creates a chat owner for [chatId].
  const new(this.chatId);

  /// Owning chat identifier.
  final String chatId;

  @override
  SubagentOwnerKind get kind => SubagentOwnerKind.chat;

  @override
  String get key => 'chat:$chatId';
}

/// A workflow node attempt owning subagents.
final class RunNodeSubagentOwner extends SubagentOwner {
  /// Creates a run-node owner for `(runId, nodeId, attempt)`.
  const new({required this.runId, required this.nodeId, required this.attempt});

  /// Owning run identifier.
  final String runId;

  /// Owning node identifier.
  final String nodeId;

  /// 1-based execution attempt number.
  final int attempt;

  @override
  SubagentOwnerKind get kind => SubagentOwnerKind.runNode;

  @override
  String get key => 'run:$runId:$nodeId:$attempt';
}

/// Resolved runtime context of a [SubagentOwner].
final class ResolvedSubagentOwner {
  /// Creates a [ResolvedSubagentOwner].
  const new({
    required this.owner,
    required this.workingDirectory,
    required this.fullPermissions,
    this.workspace,
    this.turnId,
  });

  /// The owning chat or workflow node attempt.
  final SubagentOwner owner;

  /// Folder the main agent is currently working in.
  final String workingDirectory;

  /// Whether Full permissions is enabled on the main agent.
  final bool fullPermissions;

  /// Registered workspace when the owner belongs to one; null for scratch
  /// chats.
  final Workspace? workspace;

  /// Active chat turn ID when the owner is a chat with a running turn.
  final String? turnId;
}

/// Input arguments for starting a subagent.
final class StartSubagentInput {
  /// Creates a [StartSubagentInput].
  const new({
    required this.name,
    required this.task,
    required this.harness,
    this.model,
    this.effort,
    this.agent,
    this.folder = 'same',
    this.mode = 'wait',
  });

  /// Unique name among the main agent's subagents.
  final String name;

  /// Task instructions for the subagent.
  final String task;

  /// Harness wire name or display name.
  final String harness;

  /// Optional model ID; null uses harness default.
  final String? model;

  /// Optional effort level; null uses harness default.
  final String? effort;

  /// Optional agent ID; null runs without an agent prompt.
  final String? agent;

  /// `'same'` (default) or `'worktree'`.
  final String folder;

  /// `'wait'` (default) or `'parallel'`.
  final String mode;
}
