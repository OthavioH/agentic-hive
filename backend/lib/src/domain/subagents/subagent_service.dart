import 'dart:async';
import 'dart:convert';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/agents/agent_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/tool_input.dart';
import 'package:agentic_hive_backend/src/domain/chats/tool_output.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/acp_harness_profile.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_service.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_permission_policy.dart'
    as policy;
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/result_contract/human_pause_gateway.dart';
import 'package:agentic_hive_backend/src/domain/subagents/subagent_live_session.dart';
import 'package:agentic_hive_backend/src/domain/subagents/subagent_owner.dart';
import 'package:agentic_hive_backend/src/domain/subagents/subagent_repository.dart';
import 'package:agentic_hive_backend/src/domain/subagents/subagent_worktree_helper.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_backend/src/util/ids.dart';
import 'package:agentic_hive_backend/src/version.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

/// Resolves the runtime context of a [SubagentOwner] (chat or workflow node).
typedef ResolveSubagentOwner = Future<Result<ResolvedSubagentOwner>> Function(
  SubagentOwner owner,
);

/// Delivers a parallel subagent message/outcome to a chat (via steer when a
/// turn is running and steering is supported, else via the chat message queue).
typedef DeliverToChatCallback = Future<void> Function(
  String chatId,
  String message,
);

/// Records a `ChatBlock.subagentStarted` row in the owning chat's timeline.
typedef RecordChatSubagentStarted = Future<void> Function(
  String chatId, {
  required Subagent subagent,
  String? turnId,
});

/// Emits a chat event (used for subagent permission requests in a chat).
typedef EmitChatEvent = void Function(ChatEventPayload event);

/// Records a restart-cancelled subagent notice in a chat's timeline.
typedef RecordChatSubagentRestartNotice = Future<void> Function(
  String chatId,
  List<String> subagentNames,
);

/// Manages hive subagents launched by chats and workflow nodes (ADR 0052).
final class SubagentService {
  /// Creates a [SubagentService].
  new({
    required this._repository,
    required this._worktreeHelper,
    required this._harnesses,
    required this._modelCatalog,
    required this._agents,
    required this._agentPrompts,
    required List<AcpHarnessProfile> profiles,
    required this._subagentsDir,
    this._hiveMcpServer,
    this._humanPauseGateway,
    this._resolveOwner,
    this._deliverToChat,
    this._recordChatSubagentStarted,
    this._emitChatEvent,
    this._recordChatRestartNotice,
    this._cancelGrace = const Duration(seconds: 3),
    this._checkpointInterval = const Duration(seconds: 2),
    this._checkpointLength = 8 * 1024,
    String Function()? generateId,
    DateTime Function()? now,
  }) : _profiles = {for (final profile in profiles) profile.harnessId: profile},
       _generateId = generateId ?? randomId,
       _now = now ?? _utcNow;

  static final Logger _log = Logger('subagents');

  /// Maximum length (in UTF-16 code units) of a subagent message, question, or
  /// final answer delivered to the parent. Longer text is truncated with an
  /// explicit marker rather than dropped silently.
  static const int maxParentMessageLength = 32 * 1024;

  /// Maximum number of non-reply `message_parent` calls a single subagent may
  /// send to its parent.
  static const int maxNonReplyMessages = 20;

  static const String _truncationMarker = '\n\n[truncated]';
  static const String _untrustedStart = '<<<SUBAGENT_OUTPUT>>>';
  static const String _untrustedEnd = '<<<END_SUBAGENT_OUTPUT>>>';
  static final RegExp _delimiterRun = RegExp('<{3,}|>{3,}');
  static const int _maxStderrLength = 64 * 1024;
  static const Duration _drainTimeout = Duration(seconds: 2);

  static DateTime _utcNow() => DateTime.now().toUtc();

  final SubagentRepository _repository;
  final SubagentWorktreeHelper _worktreeHelper;
  final HarnessService _harnesses;
  final ModelCatalogService _modelCatalog;
  final AgentService _agents;
  final AgentPromptResolver _agentPrompts;
  final Map<HarnessId, AcpHarnessProfile> _profiles;
  final String _subagentsDir;
  final AcpStdioMcpServer? Function(String subagentId)? _hiveMcpServer;
  final HumanPauseGateway? _humanPauseGateway;
  ResolveSubagentOwner? _resolveOwner;
  DeliverToChatCallback? _deliverToChat;
  RecordChatSubagentStarted? _recordChatSubagentStarted;
  EmitChatEvent? _emitChatEvent;
  RecordChatSubagentRestartNotice? _recordChatRestartNotice;
  final Duration _cancelGrace;
  final Duration _checkpointInterval;
  final int _checkpointLength;
  final String Function() _generateId;
  final DateTime Function() _now;

  final StreamController<SubagentEventPayload> _events =
      StreamController<SubagentEventPayload>.broadcast();
  final StreamController<void> _waitSignal = StreamController<void>.broadcast();
  int _waitEpoch = 0;
  final Map<String, SubagentLiveSession> _liveById =
      <String, SubagentLiveSession>{};
  // Restart notices per chat, held until the server has started.
  final Map<String, List<String>> _pendingRestartNotices =
      <String, List<String>>{};
  bool _disposed = false;

  /// Broadcast stream of subagent lifecycle, transcript, and permission
  /// events.
  Stream<SubagentEventPayload> get events => _events.stream;

  /// Wires callbacks that depend on services constructed after
  /// [SubagentService] (for example `ChatService` and `RunService`).
  void attachCallbacks({
    ResolveSubagentOwner? resolveOwner,
    DeliverToChatCallback? deliverToChat,
    RecordChatSubagentStarted? recordChatSubagentStarted,
    EmitChatEvent? emitChatEvent,
    RecordChatSubagentRestartNotice? recordChatRestartNotice,
  }) {
    if (resolveOwner != null) _resolveOwner = resolveOwner;
    if (deliverToChat != null) _deliverToChat = deliverToChat;
    if (recordChatSubagentStarted != null) {
      _recordChatSubagentStarted = recordChatSubagentStarted;
    }
    if (emitChatEvent != null) _emitChatEvent = emitChatEvent;
    if (recordChatRestartNotice != null) {
      _recordChatRestartNotice = recordChatRestartNotice;
    }
  }

  /// Lists available harnesses, models, effort levels, and agents for [owner].
  Future<Result<String>> listOptions(SubagentOwner owner) async {
    final resolvedResult = await _resolveOwnerContext(owner);
    if (resolvedResult case FailureResult<ResolvedSubagentOwner>(
      :final failure,
    )) {
      return FailureResult(failure);
    }
    final resolved = resolvedResult.valueOrNull!;
    final scope = resolved.workspace == null
        ? const GlobalScope()
        : WorkspaceScope(resolved.workspace!.id);

    final harnessesResult = await _availableAcpHarnesses();
    if (harnessesResult case FailureResult<List<HarnessInfo>>(:final failure)) {
      return FailureResult(failure);
    }
    final harnesses = harnessesResult.valueOrNull!;

    final agentsResult = await _listAgentsForScope(scope);
    final agents = agentsResult.valueOrNull ?? const <AgentSummary>[];

    final buf = StringBuffer()
      ..writeln('# Available subagent options')
      ..writeln()
      ..writeln('## Harnesses');
    if (harnesses.isEmpty) {
      buf.writeln('- None available (no harness with a working ACP adapter).');
    } else {
      for (final info in harnesses) {
        buf.writeln('- `${info.id.wireName}` (${info.id.displayName})');
        final nodeType = _nodeTypeFor(info.id);
        if (nodeType != null) {
          final catalogRes = await _modelCatalog.read(nodeType);
          final catalogResp = catalogRes.valueOrNull;
          if (catalogResp case ModelCatalogAvailable(:final catalog)) {
            if (catalog.models.isNotEmpty) {
              buf.writeln('  Models:');
              for (final model in catalog.models) {
                final efforts = model.levels.isEmpty
                    ? 'default only'
                    : model.levels.map((e) => e.id).join(', ');
                final defMark = model.id == catalog.defaultModelId
                    ? ' (default)'
                    : '';
                buf.writeln('  - `${model.id}`$defMark — efforts: $efforts');
              }
            }
          }
        }
      }
    }

    buf
      ..writeln()
      ..writeln('## Agents');
    if (agents.isEmpty) {
      buf.writeln('- None configured (omit `agent` to use no agent role).');
    } else {
      for (final agent in agents) {
        final desc = agent.description.trim();
        buf.writeln(
          desc.isEmpty ? '- `${agent.id}`' : '- `${agent.id}`: $desc',
        );
      }
    }

    return Success(buf.toString().trimRight());
  }

  /// Starts a new hive subagent for [owner].
  Future<Result<String>> start(
    SubagentOwner owner,
    StartSubagentInput input,
  ) async {
    if (_disposed) {
      return const FailureResult(
        ConflictFailure('The backend is shutting down.'),
      );
    }

    final name = input.name.trim();
    if (name.isEmpty) {
      return const FailureResult(
        ValidationFailure('Subagent "name" is required and must not be blank.'),
      );
    }
    final task = input.task.trim();
    if (task.isEmpty) {
      return const FailureResult(
        ValidationFailure('Subagent "task" is required and must not be blank.'),
      );
    }
    final folder = input.folder.trim().isEmpty ? 'same' : input.folder.trim();
    if (folder != 'same' && folder != 'worktree') {
      return FailureResult(
        ValidationFailure(
          'Invalid folder "$folder". Valid choices: "same", "worktree".',
        ),
      );
    }
    final mode = input.mode.trim().isEmpty ? 'wait' : input.mode.trim();
    if (mode != 'wait' && mode != 'parallel') {
      return FailureResult(
        ValidationFailure(
          'Invalid mode "$mode". Valid choices: "wait", "parallel".',
        ),
      );
    }

    final resolvedResult = await _resolveOwnerContext(owner);
    if (resolvedResult case FailureResult<ResolvedSubagentOwner>(
      :final failure,
    )) {
      return FailureResult(failure);
    }
    final resolved = resolvedResult.valueOrNull!;

    // Unique name among this owner's subagents.
    final existingResult = await _listForOwner(owner);
    if (existingResult case FailureResult<List<Subagent>>(:final failure)) {
      return FailureResult(failure);
    }
    if (existingResult.valueOrNull!.any(
      (s) => s.name.toLowerCase() == name.toLowerCase(),
    )) {
      return FailureResult(
        ConflictFailure(
          'A subagent named "$name" already exists for this main agent. '
          'Choose a unique name.',
        ),
      );
    }

    // Validate harness.
    final harnessesResult = await _availableAcpHarnesses();
    if (harnessesResult case FailureResult<List<HarnessInfo>>(:final failure)) {
      return FailureResult(failure);
    }
    final availableHarnesses = harnessesResult.valueOrNull!;
    final harnessId = _matchHarness(input.harness, availableHarnesses);
    if (harnessId == null) {
      final valid = availableHarnesses.isEmpty
          ? 'none'
          : availableHarnesses.map((h) => h.id.wireName).join(', ');
      return FailureResult(
        ValidationFailure(
          'Harness "${input.harness}" is not available for subagents. '
          'Valid choices: $valid.',
        ),
      );
    }
    final profile = _profiles[harnessId];
    if (profile == null) {
      return FailureResult(
        ValidationFailure(
          'Harness "${harnessId.wireName}" has no ACP profile configured.',
        ),
      );
    }

    // Validate model and effort against the harness's catalog (never replace
    // silently).
    final model = _nonEmpty(input.model);
    final effort = _nonEmpty(input.effort);
    final modelCheck = await _validateModelAndEffort(
      harnessId,
      model: model,
      effort: effort,
    );
    if (modelCheck case FailureResult<void>(:final failure)) {
      return FailureResult(failure);
    }

    // Validate agent against owner's scope.
    final agentId = _nonEmpty(input.agent);
    ResolvedAgent? resolvedAgent;
    if (agentId != null) {
      final scope = resolved.workspace == null
          ? const GlobalScope()
          : WorkspaceScope(resolved.workspace!.id);
      final agentsResult = await _listAgentsForScope(scope);
      final allAgents = agentsResult.valueOrNull ?? const <AgentSummary>[];
      final found = allAgents.any((a) => a.id == agentId);
      if (!found) {
        final validAgents = allAgents.isEmpty
            ? 'none (omit agent)'
            : allAgents.map((a) => a.id).join(', ');
        return FailureResult(
          ValidationFailure(
            'Agent "$agentId" was not found. Valid choices: $validAgents.',
          ),
        );
      }
      final promptRes = await _agentPrompts.resolveAgent(
        agentId,
        workspaceRoot: resolved.workspace?.rootPath,
      );
      if (promptRes case FailureResult<ResolvedAgent>(:final failure)) {
        return FailureResult(failure);
      }
      resolvedAgent = promptRes.valueOrNull;
    }

    final subagentId = _generateId();
    var targetPath = resolved.workingDirectory;
    String? worktreePath;
    String? worktreeBranch;
    var ownerHadUncommittedChanges = false;

    if (folder == 'worktree') {
      final wtResult = await _worktreeHelper.createForSubagent(
        workspace: resolved.workspace,
        ownerFolder: resolved.workingDirectory,
        subagentId: subagentId,
        subagentName: name,
      );
      if (wtResult case FailureResult<CreatedSubagentWorktree>(
        :final failure,
      )) {
        return FailureResult(failure);
      }
      final wt = wtResult.valueOrNull!;
      targetPath = wt.path;
      worktreePath = wt.path;
      worktreeBranch = wt.branch;
      ownerHadUncommittedChanges = wt.ownerHadUncommittedChanges;
    }

    final stamp = _now();
    final subagent = Subagent(
      id: subagentId,
      ownerKind: owner.kind,
      chatId: owner is ChatSubagentOwner ? owner.chatId : null,
      runId: owner is RunNodeSubagentOwner ? owner.runId : null,
      nodeId: owner is RunNodeSubagentOwner ? owner.nodeId : null,
      attempt: owner is RunNodeSubagentOwner ? owner.attempt : null,
      name: name,
      task: task,
      harnessId: harnessId,
      model: model,
      effort: effort,
      agentId: agentId,
      fullPermissions: resolved.fullPermissions,
      targetPath: targetPath,
      worktreePath: worktreePath,
      worktreeBranch: worktreeBranch,
      status: SubagentStatus.running,
      createdAt: stamp,
      updatedAt: stamp,
    );

    final created = await _repository.create(subagent);
    if (created case FailureResult<Subagent>(:final failure)) {
      return FailureResult(failure);
    }

    if (owner is ChatSubagentOwner) {
      await _recordChatSubagentStarted?.call(
        owner.chatId,
        subagent: subagent,
        turnId: resolved.turnId,
      );
    }
    _emitSubagent(subagent);

    final live = SubagentLiveSession(
      subagent: subagent,
      mode: mode,
      tools: (
        allowed: resolvedAgent?.allowedTools ?? const <String>[],
        denied: resolvedAgent?.deniedTools ?? const <String>[],
      ),
      ownerFolder: resolved.workingDirectory,
    );
    _liveById[subagentId] = live;

    unawaited(
      _runSubagent(
        live,
        profile: profile,
        resolvedAgent: resolvedAgent,
        owner: owner,
        turnId: resolved.turnId,
      ),
    );

    if (mode == 'wait') {
      final waitRes = await wait(owner, names: <String>[name]);
      if (waitRes case Success<String>(:final value)) {
        if (ownerHadUncommittedChanges) {
          return Success(
            'Note: your folder had uncommitted changes that were not included '
            'in the new worktree.\n\n$value',
          );
        }
        return Success(value);
      }
      return waitRes;
    }

    final buf = StringBuffer()
      ..writeln('Started subagent "$name" in parallel.')
      ..writeln('- Harness: ${harnessId.wireName}')
      ..writeln('- Model: ${model ?? 'default'}')
      ..writeln('- Effort: ${effort ?? 'default'}')
      ..writeln('- Agent: ${agentId ?? 'default'}')
      ..writeln('- Folder: $targetPath');
    if (worktreeBranch != null) {
      buf.writeln('- Branch: $worktreeBranch');
    }
    if (ownerHadUncommittedChanges) {
      buf.writeln(
        '- Note: your folder had uncommitted changes that were not included '
        'in the new worktree.',
      );
    }
    return Success(buf.toString().trimRight());
  }

  /// Waits for [names] (or all active subagents of [owner] when omitted).
  ///
  /// Never expires (ADR 0049). Returns early if any waited subagent sends a
  /// question (`message_parent(expect_reply: true)`), preventing deadlock.
  Future<Result<String>> wait(
    SubagentOwner owner, {
    List<String>? names,
    String waitFor = 'all',
  }) async {
    if (waitFor != 'all' && waitFor != 'any') {
      return FailureResult(
        ValidationFailure(
          'Invalid wait_for "$waitFor". Valid choices: "all", "any".',
        ),
      );
    }

    final existingRes = await _listForOwner(owner);
    if (existingRes case FailureResult<List<Subagent>>(:final failure)) {
      return FailureResult(failure);
    }
    final all = existingRes.valueOrNull!;
    final List<Subagent> initialTargets;
    if (names != null && names.isNotEmpty) {
      initialTargets = <Subagent>[];
      for (final rawName in names) {
        final target = all
            .where((s) => s.name.toLowerCase() == rawName.trim().toLowerCase())
            .firstOrNull;
        if (target == null) {
          return FailureResult(
            NotFoundFailure('No subagent named "$rawName" was found.'),
          );
        }
        initialTargets.add(target);
      }
    } else {
      initialTargets = [
        for (final s in all)
          if (s.status.isRunning) s,
      ];
      if (initialTargets.isEmpty) {
        return const Success('No running subagents to wait for.');
      }
    }

    final targetIds = [for (final s in initialTargets) s.id];
    for (final id in targetIds) {
      final live = _liveById[id];
      if (live != null) live.activeWaiters++;
    }

    try {
      while (true) {
        final epoch = _waitEpoch;
        final current = <Subagent>[];
        final pendingQuestions = <({Subagent subagent, String message})>[];
        for (final id in targetIds) {
          final live = _liveById[id];
          final s =
              live?.subagent ?? (await _repository.getById(id)).valueOrNull;
          if (s == null) continue;
          current.add(s);
          if (live?.pendingQuestion case final q?) {
            pendingQuestions.add((subagent: s, message: q.message));
          }
        }

        if (pendingQuestions.isNotEmpty) {
          final buf = StringBuffer()
            ..writeln(
              'Wait ended early because a subagent asked a question. '
              'Reply with `message_subagent` and call `wait_subagents` again.',
            );
          for (final item in pendingQuestions) {
            buf
              ..writeln()
              ..writeln('### Question from "${item.subagent.name}"')
              ..writeln(_delimitSubagentOutput(item.message));
          }
          return Success(buf.toString().trimRight());
        }

        final done = waitFor == 'any'
            ? current.any((s) => !s.status.isRunning)
            : current.every((s) => !s.status.isRunning);
        if (done || _disposed) {
          return Success(_formatOutcomes(current));
        }

        if (_waitEpoch == epoch) {
          await _waitSignal.stream.first;
        }
      }
    } finally {
      for (final id in targetIds) {
        final live = _liveById[id];
        if (live != null && live.activeWaiters > 0) {
          live.activeWaiters--;
        }
      }
    }
  }

  /// Sends a message or reply to subagent [name] of [owner].
  Future<Result<String>> messageSubagent(
    SubagentOwner owner, {
    required String name,
    required String message,
  }) async {
    final trimmed = message.trim();
    if (trimmed.isEmpty) {
      return const FailureResult(
        ValidationFailure('message must not be blank.'),
      );
    }
    final foundRes = await _findByOwnerAndName(owner, name);
    if (foundRes case FailureResult<Subagent>(:final failure)) {
      return FailureResult(failure);
    }
    final subagent = foundRes.valueOrNull!;
    final live = _liveById[subagent.id];
    if (live == null || !live.subagent.status.isRunning) {
      return FailureResult(
        ConflictFailure(
          'Subagent "${subagent.name}" is not running (status: '
          '${subagent.status.wireName}).',
        ),
      );
    }

    await _appendParentMessageBlock(live, trimmed);

    final pendingQ = live.pendingQuestion;
    if (pendingQ != null) {
      live.pendingQuestion = null;
      if (!pendingQ.reply.isCompleted) {
        pendingQ.reply.complete(trimmed);
      }
      return Success('Delivered reply to subagent "${subagent.name}".');
    }

    final client = live.client;
    final sessionId = live.sessionId;
    if (client != null &&
        sessionId != null &&
        (live.capabilities?.steering ?? false)) {
      try {
        await client.steer(
          sessionId: sessionId,
          content: [AcpTextBlock(trimmed)],
        );
        return Success(
          'Steered running subagent "${subagent.name}" with your message.',
        );
      } on Object {
        // Fall through to queued follow-up turn.
      }
    }

    live.pendingParentMessages.add(trimmed);
    return Success('Queued message for subagent "${subagent.name}".');
  }

  /// Lists all subagents of [owner] as formatted text for the MCP tool.
  Future<Result<String>> listFormatted(SubagentOwner owner) async {
    final res = await _listForOwner(owner);
    if (res case FailureResult<List<Subagent>>(:final failure)) {
      return FailureResult(failure);
    }
    final items = res.valueOrNull!;
    if (items.isEmpty) {
      return const Success('No subagents started.');
    }
    final buf = StringBuffer();
    for (final s in items) {
      final live = _liveById[s.id];
      buf
        ..writeln('- **${s.name}** (${s.status.wireName})')
        ..writeln(
          '  Harness: ${s.harnessId.wireName}, '
          'Model: ${s.model ?? 'default'}, '
          'Effort: ${s.effort ?? 'default'}, '
          'Agent: ${s.agentId ?? 'default'}',
        );
      if (s.worktreeBranch != null) {
        buf.writeln(
          '  Branch: ${s.worktreeBranch} '
          '(${s.worktreeRemoved ? 'worktree removed' : s.worktreePath})',
        );
      }
      if (live?.pendingQuestion case final q?) {
        buf
          ..writeln('  Pending question:')
          ..writeln(_delimitSubagentOutput(q.message));
      }
      if (s.errorMessage != null && s.errorMessage!.isNotEmpty) {
        buf
          ..writeln('  Reason:')
          ..writeln(_delimitSubagentOutput(s.errorMessage!));
      }
    }
    return Success(buf.toString().trimRight());
  }

  /// Stops subagent [name] of [owner] and waits until its process tree exits.
  Future<Result<String>> stopByName(SubagentOwner owner, String name) async {
    final foundRes = await _findByOwnerAndName(owner, name);
    if (foundRes case FailureResult<Subagent>(:final failure)) {
      return FailureResult(failure);
    }
    final stopped = await stopById(
      foundRes.valueOrNull!.id,
      reason: 'Stopped by main agent.',
    );
    return stopped.map(
      (s) => 'Subagent "${s.name}" stopped (status: ${s.status.wireName}).',
    );
  }

  /// Stops subagent [subagentId] and waits until its process tree has exited
  /// (ADR 0009).
  Future<Result<Subagent>> stopById(
    String subagentId, {
    String reason = 'Stopped by user.',
  }) async {
    final live = _liveById[subagentId];
    if (live == null) {
      final existing = await _repository.getById(subagentId);
      return existing;
    }
    live
      ..stopRequested = true
      ..stopReason ??= reason;
    _cancelPendingInteractive(live);

    final client = live.client;
    final sessionId = live.sessionId;
    if (client != null && sessionId != null) {
      try {
        client.cancel(sessionId);
      } on Object {
        // Ignore cancel send errors; killTree handles cleanup.
      }
    }

    try {
      final settled = await live.done.future.timeout(_cancelGrace);
      return Success(settled);
    } on TimeoutException {
      await _killProcessTree(live);
      final settled = await live.done.future;
      return Success(settled);
    }
  }

  /// Stops all running subagents belonging to [owner] and confirms every
  /// process tree has exited.
  Future<void> stopAllForOwner(
    SubagentOwner owner, {
    String reason = 'Stopped because the main agent stopped.',
  }) async {
    final targets = <String>[
      for (final entry in _liveById.entries)
        if (_matchesOwner(entry.value.subagent, owner)) entry.key,
    ];
    await Future.wait([for (final id in targets) stopById(id, reason: reason)]);
  }

  /// Stops all running subagents belonging to workflow [runId].
  Future<void> stopAllForRun(
    String runId, {
    String reason = 'Stopped because the run was cancelled.',
  }) async {
    final targets = <String>[
      for (final entry in _liveById.entries)
        if (entry.value.subagent.runId == runId) entry.key,
    ];
    await Future.wait([for (final id in targets) stopById(id, reason: reason)]);
  }

  /// Removes the worktree of subagent [name] after verifying it is not running,
  /// has no uncommitted changes, and has no unmerged commits.
  Future<Result<String>> removeWorktree(
    SubagentOwner owner,
    String name,
  ) async {
    final resolvedResult = await _resolveOwnerContext(owner);
    if (resolvedResult case FailureResult<ResolvedSubagentOwner>(
      :final failure,
    )) {
      return FailureResult(failure);
    }
    final resolved = resolvedResult.valueOrNull!;

    final foundRes = await _findByOwnerAndName(owner, name);
    if (foundRes case FailureResult<Subagent>(:final failure)) {
      return FailureResult(failure);
    }
    final subagent = foundRes.valueOrNull!;
    if (subagent.status.isRunning) {
      return FailureResult(
        ConflictFailure(
          'Cannot remove worktree while subagent "${subagent.name}" is still '
          'running.',
        ),
      );
    }
    final wtPath = subagent.worktreePath;
    final wtBranch = subagent.worktreeBranch;
    if (wtPath == null || wtBranch == null) {
      return FailureResult(
        ValidationFailure(
          'Subagent "${subagent.name}" did not use its own worktree.',
        ),
      );
    }
    if (subagent.worktreeRemoved) {
      return Success(
        'Worktree for subagent "${subagent.name}" was already removed.',
      );
    }

    final removed = await _worktreeHelper.removeForSubagent(
      workspace: resolved.workspace,
      ownerFolder: resolved.workingDirectory,
      worktreePath: wtPath,
      branch: wtBranch,
    );
    if (removed case FailureResult<void>(:final failure)) {
      return FailureResult(failure);
    }

    final updated = subagent.copyWith(worktreeRemoved: true, updatedAt: _now());
    await _repository.update(updated);
    _emitSubagent(updated);
    return Success(
      'Removed worktree for subagent "${subagent.name}" (branch "$wtBranch").',
    );
  }

  /// Handles `message_parent` called by a running subagent.
  Future<Result<String>> handleMessageParent(
    String subagentId, {
    required String message,
    bool expectReply = false,
  }) async {
    final trimmed = message.trim();
    if (trimmed.isEmpty) {
      return const FailureResult(
        ValidationFailure('message must not be blank.'),
      );
    }
    final live = _liveById[subagentId];
    if (live == null || !live.subagent.status.isRunning) {
      return FailureResult(
        NotFoundFailure('No active subagent "$subagentId".'),
      );
    }
    if (live.pendingQuestion != null) {
      return const FailureResult(
        ConflictFailure('A question to the main agent is already pending.'),
      );
    }

    final subagent = live.subagent;
    if (!expectReply) {
      if (live.nonReplyMessagesSent >= maxNonReplyMessages) {
        return const FailureResult(
          ConflictFailure(
            'Message limit reached for this subagent '
            '($maxNonReplyMessages non-reply messages). '
            'Combine updates or call finish_subagent when done.',
          ),
        );
      }
      live.nonReplyMessagesSent++;
      final bounded = _boundText(trimmed);
      if (subagent.chatId case final chatId?) {
        unawaited(
          _deliverToChat?.call(
            chatId,
            'Message from subagent "${subagent.name}":\n\n'
            '${_delimitSubagentOutput(bounded)}',
          ),
        );
      }
      return const Success('Message sent to the main agent.');
    }

    final bounded = _boundText(trimmed);
    final replyCompleter = Completer<String>();
    live.pendingQuestion = (message: bounded, reply: replyCompleter);
    _notifyWaiters();

    // If no wait_subagents call is watching right now and this is a chat
    // subagent, deliver the question so the main agent can reply.
    if (live.activeWaiters == 0 && subagent.chatId != null) {
      unawaited(
        _deliverToChat?.call(
          subagent.chatId!,
          'Question from subagent "${subagent.name}" (reply with '
          '`message_subagent`):\n\n${_delimitSubagentOutput(bounded)}',
        ),
      );
    }

    final reply = await replyCompleter.future;
    if (live.stopRequested) {
      return const FailureResult(
        ConflictFailure('Subagent was stopped while waiting for a reply.'),
      );
    }
    return Success(reply);
  }

  /// Handles `finish_subagent` called by a running subagent (ADR 0003).
  Result<String> handleFinish(String subagentId, {required String answer}) {
    final trimmed = answer.trim();
    if (trimmed.isEmpty) {
      return const FailureResult(
        ValidationFailure('answer must not be blank.'),
      );
    }
    final live = _liveById[subagentId];
    if (live == null || !live.subagent.status.isRunning) {
      return FailureResult(
        NotFoundFailure('No active subagent "$subagentId".'),
      );
    }
    if (live.finalAnswer != null) {
      return const FailureResult(
        ConflictFailure('Final answer was already reported.'),
      );
    }
    live.finalAnswer = _boundText(trimmed);
    return const Success('Final answer recorded.');
  }

  /// Returns active subagent names for a workflow node attempt (used to refuse
  /// `report_result` while subagents are still running).
  List<String> activeSubagentNamesForAttempt({
    required String runId,
    required String nodeId,
    required int attempt,
  }) => [
    for (final live in _liveById.values)
      if (live.subagent.status.isRunning &&
          live.subagent.runId == runId &&
          live.subagent.nodeId == nodeId &&
          live.subagent.attempt == attempt)
        live.subagent.name,
  ];

  /// Returns a subagent and its persisted blocks + live pending permissions.
  Future<Result<SubagentDetail>> getDetail(String subagentId) async {
    final res = await _repository.getDetail(subagentId);
    return res.map((detail) {
      final live = _liveById[subagentId];
      if (live == null) return detail;
      return detail.copyWith(
        subagent: live.subagent,
        blocks: _overlayLiveBuffers(detail.blocks, live),
        pendingPermissions: [
          for (final entry in live.permissions.values) entry.event,
        ],
      );
    });
  }

  static List<ChatBlock> _overlayLiveBuffers(
    List<ChatBlock> persisted,
    SubagentLiveSession live,
  ) {
    final msgBlock = live.openMessageDirty ? live.openMessage : null;
    final thoughtBlock = live.openThoughtDirty ? live.openThought : null;
    if (msgBlock == null && thoughtBlock == null) return persisted;

    final msgText = msgBlock == null ? null : live.openMessageBuffer.toString();
    final thoughtText = thoughtBlock == null
        ? null
        : live.openThoughtBuffer.toString();
    var replacedMsg = false;
    var replacedThought = false;
    final out = <ChatBlock>[];
    for (final block in persisted) {
      if (msgBlock != null && block.id == msgBlock.id) {
        replacedMsg = true;
        out.add(msgBlock.copyWith(markdown: msgText!));
      } else if (thoughtBlock != null && block.id == thoughtBlock.id) {
        replacedThought = true;
        out.add(thoughtBlock.copyWith(text: thoughtText!));
      } else {
        out.add(block);
      }
    }
    if (msgBlock != null && !replacedMsg) {
      out.add(msgBlock.copyWith(markdown: msgText!));
    }
    if (thoughtBlock != null && !replacedThought) {
      out.add(thoughtBlock.copyWith(text: thoughtText!));
    }
    return out;
  }

  /// Lists persisted subagents of chat [chatId].
  Future<Result<List<Subagent>>> listForChat(String chatId) =>
      _repository.listForChat(chatId);

  /// Lists persisted subagents of workflow [runId], optionally filtered by
  /// [nodeId] and [attempt].
  Future<Result<List<Subagent>>> listForRun(
    String runId, {
    String? nodeId,
    int? attempt,
  }) => _repository.listForRun(runId, nodeId: nodeId, attempt: attempt);

  /// Pending permission events of running subagents belonging to [chatId].
  List<ChatEventPermissionRequested> pendingChatPermissions(String chatId) => [
    for (final live in _liveById.values)
      if (live.subagent.chatId == chatId)
        for (final entry in live.permissions.values) entry.event,
  ];

  /// Answers a pending permission request on [subagentId].
  Result<void> answerPermission(
    String subagentId,
    String requestId,
    String optionId,
  ) {
    final live = _liveById[subagentId];
    if (live == null) {
      return FailureResult(
        NotFoundFailure('Permission request "$requestId" is not pending.'),
      );
    }
    return _answerLivePermission(live, requestId, optionId);
  }

  /// Answers a pending subagent permission request by [requestId] alone (used
  /// when the user answers from the parent chat's permission card).
  Result<void>? tryAnswerChatPermission(
    String chatId,
    String requestId,
    String optionId,
  ) {
    for (final live in _liveById.values) {
      if (live.subagent.chatId == chatId &&
          live.permissions.containsKey(requestId)) {
        return _answerLivePermission(live, requestId, optionId);
      }
    }
    return null;
  }

  /// Marks any subagents left `running` by a previous backend process as
  /// `cancelled` and notifies their owning chats.
  Future<Result<int>> recoverInterruptedOnStartup() async {
    final runningRes = await _repository.listRunning();
    if (runningRes case FailureResult<List<Subagent>>(:final failure)) {
      return FailureResult(failure);
    }
    final running = runningRes.valueOrNull!;
    if (running.isEmpty) return const Success(0);

    final stamp = _now();
    final byChat = <String, List<String>>{};
    for (final s in running) {
      final cancelled = s.copyWith(
        status: SubagentStatus.cancelled,
        errorMessage: 'Cancelled because the backend restarted.',
        updatedAt: stamp,
        finishedAt: stamp,
      );
      await _repository.update(cancelled);
      _emitSubagent(cancelled);
      if (s.chatId case final chatId?) {
        byChat.putIfAbsent(chatId, () => <String>[]).add(s.name);
      }
    }
    for (final entry in byChat.entries) {
      await _recordChatRestartNotice?.call(entry.key, entry.value);
    }
    // The timeline divider is not sent to the harness, so the main agent is
    // told through the chat message path once the server is up.
    _pendingRestartNotices.addAll(byChat);
    return Success(running.length);
  }

  /// Delivers the restart notices held by [recoverInterruptedOnStartup]. Call
  /// after the server has started. A failed delivery is logged, never thrown.
  Future<void> deliverPendingRestartNotices() async {
    final pending = Map<String, List<String>>.of(_pendingRestartNotices);
    _pendingRestartNotices.clear();
    for (final entry in pending.entries) {
      final names = entry.value.map((n) => '"$n"').join(', ');
      try {
        await _deliverToChat?.call(
          entry.key,
          'Subagent(s) $names were cancelled because the backend restarted. '
          'Their work may be incomplete; call list_subagents to check their '
          'state.',
        );
      } on Object catch (error) {
        _log.warning(
          LogEvent(
            'subagent.restart_notice_failed',
            fields: {'chatId': entry.key, 'error': '$error'},
          ),
        );
      }
    }
  }

  /// Stops all running subagents on backend shutdown.
  Future<void> dispose() async {
    _disposed = true;
    final ids = _liveById.keys.toList();
    await Future.wait([
      for (final id in ids)
        stopById(id, reason: 'Stopped because the backend shut down.'),
    ]);
    await _events.close();
    await _waitSignal.close();
  }

  Future<void> _runSubagent(
    SubagentLiveSession live, {
    required AcpHarnessProfile profile,
    required ResolvedAgent? resolvedAgent,
    required SubagentOwner owner,
    required String? turnId,
  }) async {
    final subagent = live.subagent;
    var finalStatus = SubagentStatus.failed;
    String? errorMessage;

    try {
      final mcpDir = p.join(_subagentsDir, subagent.id, 'mcp');
      final server = _hiveMcpServer?.call(subagent.id);
      final hiveMcp = server == null
          ? null
          : await profile.prepareHiveMcp(server, configDir: mcpDir);
      if (live.stopRequested) return;

      final started = await profile.processLauncher.start(
        ProcessInvocation(
          executable: profile.executable,
          arguments: <String>[
            ...profile.buildLaunchArguments(),
            ...?hiveMcp?.arguments,
          ],
          workingDirectory: subagent.targetPath,
          environment: hiveMcp?.environment ?? const <String, String>{},
          runId: 'subagent:${subagent.id}',
          nodeId: 'subagent',
        ),
      );
      if (started case FailureResult<DuplexProcess>(:final failure)) {
        throw Exception(failure.message);
      }
      final process = started.valueOrNull!;
      live.process = process;
      if (live.stopRequested) return;

      final client = AcpClient(
        input: process.stdout,
        output: process.stdin,
        onAgentRequest: (request) => switch (request) {
          AcpPermissionRequest() =>
            policy.answerPermission(
                  request,
                  fullPermissions: subagent.fullPermissions,
                  allowedTools: live.tools.allowed,
                  deniedTools: live.tools.denied,
                ) ??
                _requestPermission(live, owner, turnId, request),
          AcpQuestionRequest() => AcpQuestionRequest.declined(),
          AcpOtherRequest() => throw AcpRpcError.methodNotFound(request.method),
        },
      );
      live.client = client;

      var stderrLen = 0;
      live
        ..updatesSub = client.updates.listen(
          (update) => _handleUpdate(live, update),
        )
        ..stderrSub = const Utf8Decoder(allowMalformed: true)
            .bind(process.stderr)
            .transform(const LineSplitter())
            .listen((line) {
              final trimmed = line.trim();
              if (trimmed.isNotEmpty && stderrLen < _maxStderrLength) {
                live.lastStderrLine = _boundText(trimmed);
                stderrLen += line.length;
              }
            }, onError: (Object _) {});

      var processExited = false;
      // A child of the agent can hold stdout open after the agent exits, so the
      // exit also ends the connection once buffered output is read.
      unawaited(
        process.exitCode.then((_) async {
          processExited = true;
          if (live.killing != null) return;
          await client.done.timeout(_drainTimeout, onTimeout: () {});
          await client.close();
        }),
      );

      final init = await client.initialize(
        clientName: 'agentic-hive',
        clientVersion: backendVersion,
      );
      live.capabilities = init.capabilities;
      if (live.stopRequested) return;

      final session = await client.newSession(
        cwd: subagent.targetPath,
        mcpServers: hiveMcp?.sessionServers ?? const <AcpStdioMcpServer>[],
        additionalDirectories: profile.buildAdditionalDirectories(),
      );
      live.sessionId = session.sessionId;
      if (live.stopRequested) return;

      await profile.configureSession(
        client,
        session,
        model: subagent.model,
        effort: subagent.effort,
        fullPermissions: subagent.fullPermissions,
        warn: (msg) => _log.warning(
          LogEvent(
            'subagent.session.warning',
            fields: {'subagentId': subagent.id, 'message': msg},
          ),
        ),
      );
      if (live.stopRequested) return;

      final serverNote = profile.subagentMcpServerNote.trim();
      final promptText = _buildSubagentPrompt(
        subagent,
        agentPrompt: resolvedAgent?.prompt,
        serverNote: serverNote,
      );
      await _appendParentMessageBlock(live, subagent.task);

      await client.prompt(
        sessionId: session.sessionId,
        content: [AcpTextBlock(promptText)],
      );

      var sentFinishReminder = false;
      while (!live.stopRequested &&
          !processExited &&
          live.killing == null &&
          live.finalAnswer == null) {
        if (live.pendingParentMessages.isNotEmpty) {
          final nextMsg = live.pendingParentMessages.removeAt(0);
          await live.enqueueWrite(() => _closeOpenBlocks(live));
          await client.prompt(
            sessionId: session.sessionId,
            content: [AcpTextBlock(nextMsg)],
          );
          continue;
        }
        if (sentFinishReminder) break;
        sentFinishReminder = true;
        await live.enqueueWrite(() => _closeOpenBlocks(live));
        final reminder = _buildFinishReminderPrompt(serverNote: serverNote);
        await client.prompt(
          sessionId: session.sessionId,
          content: [AcpTextBlock(reminder)],
        );
      }

      if (live.stopRequested) {
        finalStatus = SubagentStatus.cancelled;
        errorMessage = live.stopReason ?? 'Stopped.';
      } else if (live.finalAnswer != null) {
        finalStatus = SubagentStatus.finished;
      } else {
        finalStatus = SubagentStatus.failed;
        errorMessage =
            'Subagent ended without reporting a final answer via '
            'finish_subagent.';
      }
    } on Object catch (error) {
      if (live.stopRequested) {
        finalStatus = SubagentStatus.cancelled;
        errorMessage = live.stopReason ?? 'Stopped.';
      } else {
        finalStatus = SubagentStatus.failed;
        final stderr = live.lastStderrLine;
        final rawError = stderr != null && stderr.isNotEmpty
            ? '$error ($stderr)'
            : '$error';
        errorMessage = _boundText(rawError);
      }
    } finally {
      if (live.stopRequested) {
        finalStatus = SubagentStatus.cancelled;
        errorMessage = live.stopReason ?? 'Stopped.';
      }
      _cancelPendingInteractive(live);
      live.cancelCheckpointTimer();
      await _killProcessTree(live);
      await live.enqueueWrite(() => _closeOpenBlocks(live));

      final stamp = _now();
      final settled = live.subagent.copyWith(
        status: finalStatus,
        finalAnswer: live.finalAnswer,
        errorMessage: errorMessage,
        updatedAt: stamp,
        finishedAt: stamp,
      );
      live.subagent = settled;
      await _repository.update(settled);
      _emitSubagent(settled);
      _liveById.remove(subagent.id);
      if (!live.done.isCompleted) {
        live.done.complete(settled);
      }
      _notifyWaiters();

      // In parallel mode in a chat, deliver the outcome when no waiter is
      // currently blocked on this subagent.
      if (live.mode == 'parallel' &&
          live.activeWaiters == 0 &&
          owner is ChatSubagentOwner &&
          !_disposed) {
        unawaited(
          _deliverToChat?.call(owner.chatId, _formatOutcomes([settled])),
        );
      }
    }
  }

  Future<Map<String, Object?>> _requestPermission(
    SubagentLiveSession live,
    SubagentOwner owner,
    String? turnId,
    AcpPermissionRequest request,
  ) async {
    if (live.stopRequested) {
      return AcpPermissionRequest.cancelled();
    }
    final subagent = live.subagent;
    final perm = policy
        .toPermissionRequest(request, harness: subagent.harnessId)
        .copyWith(subagentName: subagent.name);

    if (owner is RunNodeSubagentOwner && _humanPauseGateway != null) {
      final result = await _humanPauseGateway.requestPermission(
        runId: owner.runId,
        nodeId: owner.nodeId,
        attempt: owner.attempt,
        request: perm,
      );
      return switch (result) {
        Success<String>(:final value) => AcpPermissionRequest.selected(value),
        FailureResult<String>() => AcpPermissionRequest.cancelled(),
      };
    }

    final requestId = _generateId();
    final options = <ChatPermissionOption>[
      for (final o in perm.options)
        ChatPermissionOption(optionId: o.id, name: o.label, kind: o.kind),
    ];
    final chatEvent = ChatEventPermissionRequested(
      chatId: subagent.chatId ?? '',
      turnId: turnId ?? 'subagent:${subagent.id}',
      requestId: requestId,
      toolTitle: perm.toolTitle,
      toolKind: perm.toolKind,
      details: perm.details,
      options: options,
      subagentId: subagent.id,
      subagentName: subagent.name,
    );
    final completer = Completer<Map<String, Object?>>();
    live.permissions[requestId] = (event: chatEvent, reply: completer);

    if (subagent.chatId != null) {
      _emitChatEvent?.call(chatEvent);
    }
    _emitEvent(
      SubagentEventPayload.permissionRequested(
        subagentId: subagent.id,
        requestId: requestId,
        toolTitle: perm.toolTitle,
        toolKind: perm.toolKind,
        details: perm.details,
        options: options,
        subagentName: subagent.name,
      ),
    );
    return await completer.future;
  }

  Result<void> _answerLivePermission(
    SubagentLiveSession live,
    String requestId,
    String optionId,
  ) {
    final pending = live.permissions[requestId];
    if (pending == null) {
      return FailureResult(
        NotFoundFailure('Permission request "$requestId" is not pending.'),
      );
    }
    if (!pending.event.options.any((o) => o.optionId == optionId)) {
      return FailureResult(
        ValidationFailure(
          'Option "$optionId" is not offered for permission request '
          '"$requestId".',
        ),
      );
    }
    live.permissions.remove(requestId);
    if (!pending.reply.isCompleted) {
      pending.reply.complete(AcpPermissionRequest.selected(optionId));
    }
    if (live.subagent.chatId case final chatId?) {
      _emitChatEvent?.call(
        ChatEventPayload.permissionResolved(
          chatId: chatId,
          requestId: requestId,
          optionId: optionId,
        ),
      );
    }
    _emitEvent(
      SubagentEventPayload.permissionResolved(
        subagentId: live.subagent.id,
        requestId: requestId,
        optionId: optionId,
      ),
    );
    return const Success<void>(null);
  }

  void _cancelPendingInteractive(SubagentLiveSession live) {
    if (live.permissions.isNotEmpty) {
      final entries = live.permissions.entries.toList();
      live.permissions.clear();
      for (final entry in entries) {
        if (!entry.value.reply.isCompleted) {
          entry.value.reply.complete(AcpPermissionRequest.cancelled());
        }
        if (live.subagent.chatId case final chatId?) {
          _emitChatEvent?.call(
            ChatEventPayload.permissionResolved(
              chatId: chatId,
              requestId: entry.key,
            ),
          );
        }
        _emitEvent(
          SubagentEventPayload.permissionResolved(
            subagentId: live.subagent.id,
            requestId: entry.key,
          ),
        );
      }
    }
    final q = live.pendingQuestion;
    if (q != null) {
      live.pendingQuestion = null;
      if (!q.reply.isCompleted) {
        q.reply.complete('');
      }
    }
  }

  Future<void> _killProcessTree(SubagentLiveSession live) {
    final existing = live.killing;
    if (existing != null) return existing;
    final hasTarget = live.process != null || live.client != null;
    final future = _performKill(live);
    if (hasTarget) {
      live.killing = future;
    }
    return future;
  }

  Future<void> _performKill(SubagentLiveSession live) async {
    final process = live.process;
    if (process != null) {
      await process.killTree();
    }
    final client = live.client;
    if (client != null) {
      await client.done.timeout(_drainTimeout, onTimeout: () {});
      await client.close();
    }
    await live.closeStreams();
  }

  void _handleUpdate(SubagentLiveSession live, AcpSessionUpdate update) {
    final subagentId = live.subagent.id;
    switch (update) {
      case AcpMessageChunk(:final text):
        if (text.isEmpty) return;
        unawaited(
          live.enqueueWrite(() async {
            if (live.openThought != null) {
              await _closeOpenThought(live);
            }
            final existing = live.openMessage;
            if (existing == null) {
              final block = ChatBlockAgentMessage(
                id: _generateId(),
                sequence: live.nextBlockSeq(),
                createdAt: _now(),
                markdown: text,
              );
              live
                ..openMessage = block
                ..openMessageBuffer.clear()
                ..openMessageBuffer.write(text)
                ..openMessageFlushedLength = text.length
                ..openMessageNextCheckpointLength = _nextCheckpointLength(
                  text.length,
                )
                ..openMessageDirty = false
                ..openMessageHadDeltas = false;
              await _saveBlock(subagentId, block);
            } else {
              live
                ..openMessageBuffer.write(text)
                ..openMessageDirty = true
                ..openMessageHadDeltas = true;
              _emitEvent(
                SubagentEventPayload.markdownDelta(
                  subagentId: subagentId,
                  blockId: existing.id,
                  text: text,
                ),
              );
              if (live.openMessageBuffer.length >=
                  live.openMessageNextCheckpointLength) {
                live.cancelCheckpointTimer();
                await _flushOpenMessage(live);
              } else {
                _scheduleCheckpoint(live);
              }
            }
          }),
        );
      case AcpThoughtChunk(:final text):
        if (text.isEmpty) return;
        unawaited(
          live.enqueueWrite(() async {
            if (live.openMessage != null) {
              await _closeOpenMessage(live);
            }
            final existing = live.openThought;
            if (existing == null) {
              final block = ChatBlockThought(
                id: _generateId(),
                sequence: live.nextBlockSeq(),
                createdAt: _now(),
                text: text,
              );
              live
                ..openThought = block
                ..openThoughtBuffer.clear()
                ..openThoughtBuffer.write(text)
                ..openThoughtFlushedLength = text.length
                ..openThoughtNextCheckpointLength = _nextCheckpointLength(
                  text.length,
                )
                ..openThoughtDirty = false;
              await _saveBlock(subagentId, block);
            } else {
              live
                ..openThoughtBuffer.write(text)
                ..openThoughtDirty = true;
              _emitEvent(
                SubagentEventPayload.thinkingDelta(
                  subagentId: subagentId,
                  blockId: existing.id,
                  text: text,
                ),
              );
              if (live.openThoughtBuffer.length >=
                  live.openThoughtNextCheckpointLength) {
                live.cancelCheckpointTimer();
                await _flushOpenThought(live);
              } else {
                _scheduleCheckpoint(live);
              }
            }
          }),
        );
      case AcpToolCallUpdate():
        unawaited(
          live.enqueueWrite(() async {
            await _closeOpenBlocks(live);
            final existing = live.toolBlocks[update.toolCallId];
            final locationPaths = update.locations != null
                ? <String>[for (final loc in update.locations!) loc.path]
                : (existing?.paths ?? const <String>[]);
            final diffs = update.content != null
                ? <ChatFileDiff>[
                    for (final item in update.content!)
                      if (item is AcpToolCallDiff)
                        ChatFileDiff(
                          path: item.path,
                          oldText: item.oldText,
                          newText: item.newText,
                        ),
                  ]
                : (existing?.diffs ?? const <ChatFileDiff>[]);
            final paths = <String>{
              ...locationPaths,
              for (final diff in diffs) diff.path,
            }.toList();
            final rawOut = ToolOutput();
            if (update.terminalOutput case final data?) rawOut.replace(data);
            if (rawOut.isEmpty) {
              if (update.resultText case final text?) rawOut.replace(text);
            }
            final storedOut = rawOut.isEmpty ? null : rawOut.stored();
            final mcp = update.mcpTool;

            final call = existing == null
                ? ChatBlockToolCall(
                    id: _generateId(),
                    sequence: live.nextBlockSeq(),
                    createdAt: _now(),
                    toolCallId: update.toolCallId,
                    title: update.title ?? update.toolName ?? 'Tool call',
                    kind: update.kind,
                    status: update.status,
                    toolName: update.toolName,
                    mcpServer: mcp?.server,
                    mcpTool: mcp?.tool,
                    exitCode: update.exitCode,
                    output: storedOut?.text,
                    outputTruncated: storedOut?.truncated ?? false,
                    paths: paths,
                    diffs: diffs,
                  )
                : existing.copyWith(
                    title: update.title ?? existing.title,
                    kind: update.kind ?? existing.kind,
                    status: update.status ?? existing.status,
                    toolName: update.toolName ?? existing.toolName,
                    mcpServer: mcp?.server ?? existing.mcpServer,
                    mcpTool: mcp?.tool ?? existing.mcpTool,
                    exitCode: update.exitCode ?? existing.exitCode,
                    output: storedOut?.text ?? existing.output,
                    outputTruncated:
                        storedOut?.truncated ?? existing.outputTruncated,
                    paths: paths,
                    diffs: diffs,
                  );
            final args = update.toolArguments;
            final storedIn = args == null ? null : storedToolInput(call, args);
            final block = storedIn == null
                ? call
                : call.copyWith(
                    input: storedIn.text,
                    inputTruncated: storedIn.truncated,
                  );
            live.toolBlocks[update.toolCallId] = block;
            await _saveBlock(subagentId, block);
          }),
        );
      case AcpPlanUpdate(:final entries):
        unawaited(
          live.enqueueWrite(() async {
            await _closeOpenBlocks(live);
            final id = live.planBlockId ?? _generateId();
            live.planBlockId = id;
            final block = ChatBlockPlan(
              id: id,
              sequence: live.nextBlockSeq(),
              createdAt: _now(),
              items: [
                for (final e in entries)
                  ChatPlanItem(
                    content: e.content,
                    status: switch (e.status) {
                      'completed' => ChatPlanItemStatus.completed,
                      'in_progress' => ChatPlanItemStatus.inProgress,
                      _ => ChatPlanItemStatus.pending,
                    },
                  ),
              ],
            );
            await _saveBlock(subagentId, block);
          }),
        );
      default:
        break;
    }
  }

  Future<void> _appendParentMessageBlock(
    SubagentLiveSession live,
    String text,
  ) async {
    await live.enqueueWrite(() async {
      await _closeOpenBlocks(live);
      final block = ChatBlockUserMessage(
        id: _generateId(),
        sequence: live.nextBlockSeq(),
        createdAt: _now(),
        text: text,
      );
      await _saveBlock(live.subagent.id, block);
    });
  }

  /// Buffer length at which the next size-triggered checkpoint runs.
  ///
  /// Scales with [currentLength] (at least [_checkpointLength]) so rewriting
  /// the whole open buffer stays amortized linear instead of quadratic.
  int _nextCheckpointLength(int currentLength) =>
      currentLength +
      (currentLength > _checkpointLength ? currentLength : _checkpointLength);

  void _scheduleCheckpoint(SubagentLiveSession live) {
    if (live.checkpointTimer != null) return;
    live.checkpointTimer = Timer(_checkpointInterval, () {
      live.checkpointTimer = null;
      unawaited(
        live.enqueueWrite(() async {
          await _flushOpenMessage(live);
          await _flushOpenThought(live);
        }),
      );
    });
  }

  Future<void> _flushOpenMessage(SubagentLiveSession live) async {
    final message = live.openMessage;
    if (message == null || !live.openMessageDirty) return;
    final text = live.openMessageBuffer.toString();
    final flushed = message.copyWith(markdown: text);
    try {
      final result = await _repository.upsertBlock(
        live.subagent.id,
        flushed,
        now: _now(),
      );
      if (result case FailureResult<void>(:final failure)) {
        _log.warning(
          LogEvent(
            'subagent.checkpoint_flush_failed',
            fields: {
              'subagentId': live.subagent.id,
              'blockId': message.id,
              'errorType':
                  '${failure.cause?.runtimeType ?? failure.runtimeType}',
            },
          ),
        );
        live.openMessageNextCheckpointLength = _nextCheckpointLength(
          text.length,
        );
        _scheduleCheckpoint(live);
        return;
      }
      live
        ..openMessage = flushed
        ..openMessageDirty = false
        ..openMessageFlushedLength = text.length
        ..openMessageNextCheckpointLength = _nextCheckpointLength(text.length);
    } on Object catch (error) {
      _log.warning(
        LogEvent(
          'subagent.checkpoint_flush_failed',
          fields: {
            'subagentId': live.subagent.id,
            'blockId': message.id,
            'errorType': '${error.runtimeType}',
          },
        ),
      );
      live.openMessageNextCheckpointLength = _nextCheckpointLength(text.length);
      _scheduleCheckpoint(live);
    }
  }

  Future<void> _flushOpenThought(SubagentLiveSession live) async {
    final thought = live.openThought;
    if (thought == null || !live.openThoughtDirty) return;
    final text = live.openThoughtBuffer.toString();
    final flushed = thought.copyWith(text: text);
    try {
      final result = await _repository.upsertBlock(
        live.subagent.id,
        flushed,
        now: _now(),
      );
      if (result case FailureResult<void>(:final failure)) {
        _log.warning(
          LogEvent(
            'subagent.checkpoint_flush_failed',
            fields: {
              'subagentId': live.subagent.id,
              'blockId': thought.id,
              'errorType':
                  '${failure.cause?.runtimeType ?? failure.runtimeType}',
            },
          ),
        );
        live.openThoughtNextCheckpointLength = _nextCheckpointLength(
          text.length,
        );
        _scheduleCheckpoint(live);
        return;
      }
      live
        ..openThought = flushed
        ..openThoughtDirty = false
        ..openThoughtFlushedLength = text.length
        ..openThoughtNextCheckpointLength = _nextCheckpointLength(text.length);
    } on Object catch (error) {
      _log.warning(
        LogEvent(
          'subagent.checkpoint_flush_failed',
          fields: {
            'subagentId': live.subagent.id,
            'blockId': thought.id,
            'errorType': '${error.runtimeType}',
          },
        ),
      );
      live.openThoughtNextCheckpointLength = _nextCheckpointLength(text.length);
      _scheduleCheckpoint(live);
    }
  }

  Future<void> _closeOpenBlocks(SubagentLiveSession live) async {
    live.cancelCheckpointTimer();
    await _closeOpenMessage(live);
    await _closeOpenThought(live);
  }

  Future<void> _closeOpenMessage(SubagentLiveSession live) async {
    final message = live.openMessage;
    if (message == null) return;
    live.openMessage = null;
    if (!live.openThoughtDirty) {
      live.cancelCheckpointTimer();
    }
    final dirty = live.openMessageDirty;
    final hadDeltas = live.openMessageHadDeltas;
    final text = dirty ? live.openMessageBuffer.toString() : message.markdown;
    live
      ..openMessageDirty = false
      ..openMessageHadDeltas = false
      ..openMessageFlushedLength = 0
      ..openMessageNextCheckpointLength = 0
      ..openMessageBuffer.clear();
    if (dirty) {
      final flushed = message.copyWith(markdown: text);
      await _saveBlock(live.subagent.id, flushed);
    } else if (hadDeltas) {
      _emitEvent(
        SubagentEventPayload.blockUpserted(
          subagentId: live.subagent.id,
          block: message,
        ),
      );
    }
  }

  Future<void> _closeOpenThought(SubagentLiveSession live) async {
    final thought = live.openThought;
    if (thought == null) return;
    live.openThought = null;
    if (!live.openMessageDirty) {
      live.cancelCheckpointTimer();
    }
    final dirty = live.openThoughtDirty;
    final text = dirty ? live.openThoughtBuffer.toString() : thought.text;
    live
      ..openThoughtDirty = false
      ..openThoughtFlushedLength = 0
      ..openThoughtNextCheckpointLength = 0
      ..openThoughtBuffer.clear();
    final closed = thought.copyWith(text: text, endedAt: _now());
    await _saveBlock(live.subagent.id, closed);
  }

  Future<void> _saveBlock(String subagentId, ChatBlock block) async {
    await _repository.upsertBlock(subagentId, block, now: _now());
    _emitEvent(
      SubagentEventPayload.blockUpserted(subagentId: subagentId, block: block),
    );
  }

  Future<Result<ResolvedSubagentOwner>> _resolveOwnerContext(
    SubagentOwner owner,
  ) async {
    final resolver = _resolveOwner;
    if (resolver == null) {
      return const FailureResult(
        UnexpectedFailure('Subagent owner resolver is not configured.'),
      );
    }
    return await resolver(owner);
  }

  Future<Result<List<Subagent>>> _listForOwner(SubagentOwner owner) =>
      switch (owner) {
        ChatSubagentOwner(:final chatId) => _repository.listForChat(chatId),
        RunNodeSubagentOwner(:final runId, :final nodeId, :final attempt) =>
          _repository.listForRun(runId, nodeId: nodeId, attempt: attempt),
      };

  Future<Result<Subagent>> _findByOwnerAndName(
    SubagentOwner owner,
    String name,
  ) async {
    final listRes = await _listForOwner(owner);
    if (listRes case FailureResult<List<Subagent>>(:final failure)) {
      return FailureResult(failure);
    }
    final match = listRes.valueOrNull!
        .where((s) => s.name.toLowerCase() == name.trim().toLowerCase())
        .firstOrNull;
    if (match == null) {
      return FailureResult(
        NotFoundFailure('No subagent named "$name" was found.'),
      );
    }
    return Success(match);
  }

  Future<Result<List<AgentSummary>>> _listAgentsForScope(
    DefinitionScope scope,
  ) async {
    final res = await _agents.list(scope: scope);
    if (res.isSuccess || scope is GlobalScope) return res;
    return await _agents.list();
  }

  Future<Result<List<HarnessInfo>>> _availableAcpHarnesses() async {
    final result = await _harnesses.listHarnesses();
    return result.map(
      (list) => [
        for (final info in list)
          if (info.adapterStatus == HarnessAdapterStatus.acpInUse &&
              _profiles.containsKey(info.id))
            info,
      ],
    );
  }

  Future<Result<void>> _validateModelAndEffort(
    HarnessId harnessId, {
    required String? model,
    required String? effort,
  }) async {
    if (model == null && effort == null) return const Success<void>(null);
    final nodeType = _nodeTypeFor(harnessId);
    if (nodeType == null) return const Success<void>(null);
    final catalogRes = await _modelCatalog.read(nodeType);
    final catalogResp = catalogRes.valueOrNull;
    if (catalogResp is! ModelCatalogAvailable) {
      return const Success<void>(null);
    }
    final catalog = catalogResp.catalog;
    CatalogModel? matchedModel;
    if (model != null) {
      if (catalog.models.isNotEmpty) {
        matchedModel = catalog.models.where((m) => m.id == model).firstOrNull;
        if (matchedModel == null) {
          final valid = catalog.models.map((m) => m.id).join(', ');
          return FailureResult(
            ValidationFailure(
              'Model "$model" is not valid for harness '
              '"${harnessId.wireName}". Valid choices: $valid.',
            ),
          );
        }
      }
    } else if (catalog.defaultModelId != null) {
      matchedModel = catalog.models
          .where((m) => m.id == catalog.defaultModelId)
          .firstOrNull;
    }

    if (effort != null) {
      final supportedEfforts = matchedModel?.levels ?? const <EffortLevel>[];
      if (supportedEfforts.isNotEmpty &&
          !supportedEfforts.any((e) => e.id == effort)) {
        final valid = supportedEfforts.map((e) => e.id).join(', ');
        return FailureResult(
          ValidationFailure(
            'Effort "$effort" is not valid for harness "${harnessId.wireName}"'
            '${model == null ? '' : ' and model "$model"'}. '
            'Valid choices: $valid.',
          ),
        );
      }
      if (matchedModel != null && supportedEfforts.isEmpty) {
        return FailureResult(
          ValidationFailure(
            'Model "${matchedModel.id}" on harness "${harnessId.wireName}" '
            'does not support custom effort levels. Omit "effort" to use the '
            'harness default.',
          ),
        );
      }
    }
    return const Success<void>(null);
  }

  static HarnessId? _matchHarness(String raw, List<HarnessInfo> available) {
    final needle = raw.trim().toLowerCase();
    for (final info in available) {
      if (info.id.wireName.toLowerCase() == needle ||
          info.id.displayName.toLowerCase() == needle) {
        return info.id;
      }
    }
    return null;
  }

  static String? _nodeTypeFor(HarnessId id) => switch (id) {
    HarnessId.claudeCode => NodeTypeId.claudeCode,
    HarnessId.codex => NodeTypeId.codex,
    HarnessId.geminiCli => NodeTypeId.geminiCli,
    HarnessId.antigravity => NodeTypeId.antigravity,
  };

  static bool _matchesOwner(Subagent s, SubagentOwner owner) => switch (owner) {
    ChatSubagentOwner(:final chatId) => s.chatId == chatId,
    RunNodeSubagentOwner(:final runId, :final nodeId, :final attempt) =>
      s.runId == runId && s.nodeId == nodeId && s.attempt == attempt,
  };

  static String _buildSubagentPrompt(
    Subagent s, {
    String? agentPrompt,
    String serverNote = '',
  }) {
    final buf = StringBuffer();
    if (agentPrompt != null && agentPrompt.trim().isNotEmpty) {
      buf
        ..writeln(agentPrompt.trim())
        ..writeln();
    }
    buf
      ..writeln('# Subagent task')
      ..writeln(s.task)
      ..writeln()
      ..writeln('## Subagent rules')
      ..writeln(
        '- You are hive subagent "${s.name}" working for a main agent.',
      );
    if (s.worktreeBranch != null) {
      buf.writeln(
        '- You are working in your own git worktree at `${s.targetPath}` on '
        'branch `${s.worktreeBranch}`. Commit all your changes on this branch '
        'before finishing.',
      );
    }
    buf
      ..writeln(
        '- Use `message_parent` to send an update or ask your main agent a '
        'question (pass `expect_reply: true` when you need a reply).',
      )
      ..writeln(
        '- When you are done, you MUST call `finish_subagent` with your final '
        'answer. Ending without calling `finish_subagent` is reported as a '
        'failure.',
      );
    final trimmedServerNote = serverNote.trim();
    if (trimmedServerNote.isNotEmpty) {
      buf.writeln('- $trimmedServerNote');
    }
    buf.writeln('- You cannot start subagents of your own.');
    return buf.toString().trimRight();
  }

  static String _buildFinishReminderPrompt({String serverNote = ''}) {
    final buf = StringBuffer(
      'You ended your turn without calling `finish_subagent`. '
      'Call `finish_subagent` now with your final answer; otherwise this '
      'subagent will be marked as failed.',
    );
    if (serverNote.isNotEmpty) {
      buf
        ..write(' ')
        ..write(serverNote);
    }
    return buf.toString();
  }

  static String _formatOutcomes(List<Subagent> subagents) {
    final buf = StringBuffer();
    for (var i = 0; i < subagents.length; i++) {
      if (i > 0) buf.writeln();
      final s = subagents[i];
      buf.writeln('### Subagent "${s.name}" — ${s.status.wireName}');
      if (s.worktreeBranch != null) {
        buf.writeln('- Branch: `${s.worktreeBranch}`');
      }
      if (s.worktreePath != null) {
        buf.writeln('- Worktree: `${s.worktreePath}`');
      }
      if (s.finalAnswer != null && s.finalAnswer!.isNotEmpty) {
        buf
          ..writeln()
          ..writeln(_delimitSubagentOutput(s.finalAnswer!));
      } else if (s.errorMessage != null && s.errorMessage!.isNotEmpty) {
        buf
          ..writeln('- Reason:')
          ..writeln(_delimitSubagentOutput(s.errorMessage!));
      }
    }
    return buf.toString().trimRight();
  }

  /// Wraps subagent-authored text in explicit untrusted-output delimiters,
  /// breaking every `<<<` / `>>>` run so nested or overlapping inputs cannot
  /// rebuild a delimiter marker.
  static String _delimitSubagentOutput(String text) {
    final safe = text.replaceAllMapped(
      _delimiterRun,
      (match) => match[0]!.split('').join(' '),
    );
    return '$_untrustedStart\n$safe\n$_untrustedEnd';
  }

  /// Truncates [text] to [maxParentMessageLength] with an explicit marker.
  static String _boundText(String text) {
    if (text.length <= maxParentMessageLength) return text;
    const cut = maxParentMessageLength - _truncationMarker.length;
    return '${text.substring(0, cut)}$_truncationMarker';
  }

  void _emitSubagent(Subagent subagent) =>
      _emitEvent(SubagentEventPayload.upserted(subagent: subagent));

  void _emitEvent(SubagentEventPayload payload) {
    if (!_events.isClosed) {
      _events.add(payload);
    }
  }

  void _notifyWaiters() {
    _waitEpoch++;
    if (!_waitSignal.isClosed) {
      _waitSignal.add(null);
    }
  }

  static String? _nonEmpty(String? value) {
    if (value == null) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
