import 'dart:async';
import 'dart:convert';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_active_turn.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_background_shells.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_commands_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_context_usage_merge.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_folder_store.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_form_requests.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_live_session.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_permission_requests.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_prompt_builder.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_question_requests.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_repository.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_session_opener.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_skill_commands.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_timeline.dart';
import 'package:agentic_hive_backend/src/domain/chats/updates/chat_update_handler.dart';
import 'package:agentic_hive_backend/src/domain/chats/updates/compaction_handler.dart';
import 'package:agentic_hive_backend/src/domain/chats/updates/message_chunk_handler.dart';
import 'package:agentic_hive_backend/src/domain/chats/updates/plan_handler.dart';
import 'package:agentic_hive_backend/src/domain/chats/updates/thought_chunk_handler.dart';
import 'package:agentic_hive_backend/src/domain/chats/updates/tool_call_handler.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/acp_harness_profile.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_manager.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_harness_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/harness_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/skills/skill_discovery_service.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_backend/src/util/ids.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

/// Manages long-lived ACP agent processes and turn execution for chats.
final class ChatSessionManager {
  /// Creates a session manager backed by [_chats], [_folders], and the given
  /// ACP profiles.
  new({
    required this._chats,
    required this._folders,
    required List<AcpHarnessProfile> profiles,
    this._idleTimeout = const Duration(minutes: 30),
    this._cancelGrace = const Duration(seconds: 10),
    this._hiveMcpServer,
    this._commands,
    this._skills,
    this._mcpManagers,
    this._harnessExecutablePath,
    this._pathContext,
    this._onChatNoViewers,
    String Function()? generateId,
    DateTime Function()? now,
  }) : _profiles = {for (final profile in profiles) profile.harnessId: profile},
       _generateId = generateId ?? randomId,
       _now = now ?? _utcNow;

  static final Logger _log = Logger('chats');

  static DateTime _utcNow() => DateTime.now().toUtc();

  final ChatRepository _chats;
  final ChatFolderStore _folders;
  final Map<HarnessId, AcpHarnessProfile> _profiles;
  final Duration _idleTimeout;
  final Duration _cancelGrace;
  final AcpStdioMcpServer? Function(String chatId)? _hiveMcpServer;
  final ChatCommandsService? _commands;
  final SkillDiscoveryService? _skills;
  final HarnessMcpManagerRegistry? _mcpManagers;
  final String? Function(HarnessId harnessId)? _harnessExecutablePath;
  final p.Context? _pathContext;
  final void Function(String chatId)? _onChatNoViewers;
  final String Function() _generateId;
  final DateTime Function() _now;

  late final ChatTimeline _timeline = ChatTimeline(
    chats: _chats,
    generateId: _generateId,
    now: _now,
  );
  late final ChatSessionOpener _opener = ChatSessionOpener(
    _timeline,
    _folders,
    _hiveMcpServer,
    mcpManagers: _mcpManagers,
    harnessExecutablePath: _harnessExecutablePath,
  );
  late final ChatPermissionRequests _permissions = ChatPermissionRequests(
    _timeline,
  );
  late final ChatQuestionRequests _questions = ChatQuestionRequests(_timeline);
  late final ChatFormRequests _forms = ChatFormRequests(_timeline);
  late final ChatBackgroundShells _backgroundShells = ChatBackgroundShells(
    timeline: _timeline,
    onShellFinishedDivider: (chatId, kind, {label}) async {
      final activeTurn = _activeTurns[chatId];
      if (activeTurn != null) {
        await activeTurn.enqueue(() async {
          final divider = ChatBlock.divider(
            id: _generateId(),
            sequence: activeTurn.nextBlockSeq(),
            createdAt: _now(),
            kind: kind,
            label: label,
          );
          await _timeline.saveBlock(chatId, divider);
        });
      } else {
        await addDivider(chatId, kind, label: label);
      }
    },
    onShellCountChanged: (chatId) {
      final session = _sessions[chatId];
      if (session != null && !_activeTurns.containsKey(chatId)) {
        _scheduleOrEndIdle(chatId, session);
      }
    },
  );

  /// One handler per kind of session update; other kinds are ignored.
  late final List<ChatUpdateHandler> _updateHandlers = <ChatUpdateHandler>[
    MessageChunkHandler(_timeline),
    ThoughtChunkHandler(_timeline),
    ToolCallHandler(_timeline, folders: _folders, pathContext: _pathContext),
    PlanHandler(_timeline),
    CompactionHandler(_timeline),
  ];

  final Map<String, ChatLiveSession> _sessions = <String, ChatLiveSession>{};
  final Map<String, ChatActiveTurn> _activeTurns = <String, ChatActiveTurn>{};
  final Map<String, Future<void>> _usageQueue = <String, Future<void>>{};
  final Map<String, Set<String>> _viewers = <String, Set<String>>{};
  final Set<String> _closing = <String>{};

  /// Turns being saved by [send], which are not in [_activeTurns] yet.
  final Map<String, Future<void>> _starting = <String, Future<void>>{};

  /// Calls to [onTurnEnded] in flight.
  final Map<String, Future<void>> _advancing = <String, Future<void>>{};

  /// Called when a chat becomes free for its next turn. The idle session is
  /// kept until it completes, so a turn it starts reuses the session.
  Future<void> Function(String chatId)? onTurnEnded;
  bool _disposed = false;

  /// Broadcast stream of chat turn and block events.
  Stream<ChatEventPayload> get events => _timeline.events;

  /// Whether [chatId] currently has a live ACP process.
  bool isLive(String chatId) {
    final session = _sessions[chatId];
    return session != null && session.killing == null;
  }

  /// Whether [chatId] currently has an active turn in flight.
  bool isTurnActive(String chatId) =>
      _activeTurns.containsKey(chatId) || _starting.containsKey(chatId);

  /// Identifier of the currently active turn in [chatId], or `null`.
  String? activeTurnId(String chatId) => _activeTurns[chatId]?.turn.id;

  /// Broadcasts an external [ChatEventPayload] (such as a subagent permission
  /// request) on the chat event stream.
  void emitEvent(ChatEventPayload event) => _emit(event);

  /// Snapshot of every chat id that currently has an active or starting turn.
  Set<String> get activeTurnChatIds => <String>{
    ..._activeTurns.keys,
    ..._starting.keys,
  };

  /// Whether [chatId]'s live ACP session advertises `_session/steering`.
  bool supportsSteering(String chatId) {
    final session = _sessions[chatId];
    return session != null &&
        session.killing == null &&
        (session.capabilities?.steering ?? false);
  }

  /// Whether [send] would accept a turn in [chatId] now.
  bool canStartTurn(String chatId) =>
      !_disposed && !_closing.contains(chatId) && !isTurnActive(chatId);

  /// Tells listeners that the queue of [chatId] is now [queue].
  void emitQueue(String chatId, ChatQueue queue) =>
      _emit(ChatEventPayload.queueUpdated(chatId: chatId, queue: queue));

  /// Broadcasts the unsent review comments of chat [chatId].
  Future<void> emitReviewComments(String chatId) async {
    final listed = await _chats.listReviewComments(chatId);
    if (listed case Success<List<ChatReviewComment>>(:final value)) {
      _emit(
        ChatEventPayload.reviewCommentsUpdated(chatId: chatId, comments: value),
      );
    }
  }

  /// Latest merged slash commands for the live session of [chatId], or `null`
  /// when no live session has announced commands yet.
  List<ChatAvailableCommand>? liveCommands(String chatId) =>
      _sessions[chatId]?.availableCommands;

  /// Latest raw slash commands announced by the live ACP harness of [chatId],
  /// or `null` when no live session has announced commands yet.
  List<ChatAvailableCommand>? liveHarnessCommands(String chatId) =>
      _sessions[chatId]?.harnessCommands;

  /// Updates the live full-permissions flag for [chatId], if a session is live.
  void setFullPermissions(String chatId, bool value) {
    _sessions[chatId]?.fullPermissions = value;
  }

  /// Clears the persisted and live context usage for [chatId] and notifies
  /// listeners.
  Future<Result<void>> clearContextUsage(String chatId) {
    final completer = Completer<Result<void>>();
    _enqueueUsageWrite(chatId, () async {
      _sessions[chatId]?.contextUsage = null;
      final cleared = await _chats.setContextUsage(chatId, null);
      if (cleared.isSuccess) {
        _emit(ChatEventPayload.contextUsageUpdated(chatId: chatId));
      }
      completer.complete(cleared);
    });
    return completer.future;
  }

  /// Returns all currently tracked background shells for [chatId].
  List<ChatBackgroundShell> backgroundShells(String chatId) =>
      _backgroundShells.list(chatId);

  /// Requests stopping background shell [shellId] in [chatId].
  Future<Result<ChatBackgroundShell>> stopBackgroundShell(
    String chatId,
    String shellId,
  ) => _backgroundShells.stop(chatId, _sessions[chatId], shellId);

  /// Returns all currently pending permission, question and form requests for
  /// [chatId].
  List<ChatEventPayload> pendingRequests(String chatId) {
    final turn = _activeTurns[chatId];
    return <ChatEventPayload>[
      if (turn != null) ...[
        for (final entry in turn.permissions.values) entry.event,
        for (final entry in turn.questions.values) entry.event,
      ],
      ..._forms.pendingFor(chatId),
    ];
  }

  /// Answers a pending permission request [requestId] in [chatId] with
  /// [optionId].
  Result<void> answerPermission(
    String chatId,
    String requestId,
    String optionId,
  ) {
    return _permissions.answer(
      chatId,
      _activeTurns[chatId],
      requestId,
      optionId,
    );
  }

  /// Asks the human [questions] inside the active turn of [chatId] and blocks
  /// until answered or the turn ends.
  Future<Result<String>> askHuman(String chatId, List<Question> questions) {
    return _questions.ask(chatId, _activeTurns[chatId], questions);
  }

  /// Answers a pending [questionId] in [chatId] with [answers].
  Future<Result<void>> answerQuestion(
    String chatId,
    String questionId,
    List<String> answers,
  ) {
    if (_forms.hasNativeQuestion(chatId, questionId)) {
      return _forms.answerNativeQuestion(
        chatId,
        _activeTurns[chatId],
        questionId,
        answers,
      );
    }
    return _questions.answer(chatId, _activeTurns[chatId], questionId, answers);
  }

  /// Submits or dismisses a pending form [formId] in [chatId].
  Future<Result<void>> answerForm(
    String chatId,
    String formId,
    AnswerChatFormRequest request,
  ) {
    return _forms.answerForm(chatId, _activeTurns[chatId], formId, request);
  }

  /// Ends any live ACP process for [chatId] without clearing viewer presence.
  Future<Result<void>> endSession(String chatId) async {
    if (isTurnActive(chatId)) {
      return const FailureResult(
        ConflictFailure('Cannot change chat settings while a turn is running.'),
      );
    }
    _closing.add(chatId);
    try {
      final session = _sessions[chatId];
      if (session != null) {
        final killed = await _killAndDrop(chatId, session);
        if (killed case FailureResult<void>(:final failure)) {
          return FailureResult(failure);
        }
      }
      return const Success<void>(null);
    } finally {
      _closing.remove(chatId);
      // A message queued meanwhile could not start.
      unawaited(_advance(chatId));
    }
  }

  /// Persists and emits a timeline divider block for [chatId].
  Future<Result<void>> addDivider(
    String chatId,
    ChatDividerKind kind, {
    String? label,
  }) async {
    final detailResult = await _chats.getDetail(chatId);
    if (detailResult case FailureResult<ChatDetail>(:final failure)) {
      return FailureResult(failure);
    }
    final blocks = detailResult.valueOrNull!.blocks;
    final seq = blocks.isEmpty
        ? 1
        : blocks.map((b) => b.sequence).reduce((a, b) => a > b ? a : b) + 1;
    final stamp = _now();
    final divider = ChatBlock.divider(
      id: _generateId(),
      sequence: seq,
      createdAt: stamp,
      kind: kind,
      label: label,
    );
    final saved = await _chats.upsertBlock(chatId, divider, now: stamp);
    if (saved case FailureResult<void>(:final failure)) {
      return FailureResult(failure);
    }
    _emit(ChatEventPayload.blockUpserted(chatId: chatId, block: divider));
    return const Success<void>(null);
  }

  /// Persists and emits a `subagentStarted` block in [chatId]'s timeline
  /// (ADR 0052).
  Future<Result<void>> addSubagentStarted(
    String chatId, {
    required Subagent subagent,
    String? turnId,
  }) async {
    final activeTurn = _activeTurns[chatId];
    if (activeTurn != null) {
      await activeTurn.enqueue(() async {
        final block = ChatBlock.subagentStarted(
          id: _generateId(),
          sequence: activeTurn.nextBlockSeq(),
          createdAt: _now(),
          turnId: turnId ?? activeTurn.turn.id,
          subagentId: subagent.id,
          name: subagent.name,
          harnessId: subagent.harnessId,
          model: subagent.model,
          effort: subagent.effort,
          agentId: subagent.agentId,
          branch: subagent.worktreeBranch,
        );
        await _timeline.saveBlock(chatId, block);
      });
      return const Success<void>(null);
    }
    final detailResult = await _chats.getDetail(chatId);
    if (detailResult case FailureResult<ChatDetail>(:final failure)) {
      return FailureResult(failure);
    }
    final blocks = detailResult.valueOrNull!.blocks;
    final seq = blocks.isEmpty
        ? 1
        : blocks.map((b) => b.sequence).reduce((a, b) => a > b ? a : b) + 1;
    final stamp = _now();
    final block = ChatBlock.subagentStarted(
      id: _generateId(),
      sequence: seq,
      createdAt: stamp,
      turnId: turnId,
      subagentId: subagent.id,
      name: subagent.name,
      harnessId: subagent.harnessId,
      model: subagent.model,
      effort: subagent.effort,
      agentId: subagent.agentId,
      branch: subagent.worktreeBranch,
    );
    final saved = await _chats.upsertBlock(chatId, block, now: stamp);
    if (saved case FailureResult<void>(:final failure)) {
      return FailureResult(failure);
    }
    _emit(ChatEventPayload.blockUpserted(chatId: chatId, block: block));
    return const Success<void>(null);
  }

  /// Applies [chat]'s model and effort live to an existing session.
  Future<void> applyModelAndEffort(Chat chat) async {
    final session = _sessions[chat.id];
    final sessionId = session?.sessionId;
    final profile = _profiles[chat.harnessId];
    if (session == null ||
        sessionId == null ||
        session.killing != null ||
        profile == null) {
      return;
    }
    try {
      session.selectedModel = chat.model;
      session.configOptions = await profile.configureSession(
        session.client,
        AcpNewSessionResult(
          sessionId: sessionId,
          configOptions: session.configOptions,
          raw: const {},
        ),
        model: chat.model,
        effort: chat.effort,
        fullPermissions: chat.fullPermissions,
        warn: (message) => _log.warning(
          LogEvent(
            'chat.session.warning',
            fields: {'chatId': chat.id, 'message': message},
          ),
        ),
      );
    } on AcpModelRejected catch (e) {
      _log.warning(
        LogEvent(
          'chat.session.warning',
          fields: {'chatId': chat.id, 'message': e.message},
        ),
      );
      await _killAndDrop(chat.id, session);
    } on AcpRpcError catch (e) {
      _log.warning(
        LogEvent(
          'chat.session.warning',
          fields: {'chatId': chat.id, 'message': e.message},
        ),
      );
      await _killAndDrop(chat.id, session);
    } on AcpConnectionClosed {
      await _killAndDrop(chat.id, session);
    }
  }

  /// Starts a new turn in [chat] with [text], lazily spawning an ACP session
  /// if none is live. Returns once the turn and user message are persisted.
  ///
  /// The turn replaces a question left by a restart; [answeredQuestionId] is
  /// that question when [text] answers it, and [queued] the queued message this
  /// turn sends.
  ///
  /// With [retryOf] the turn runs that turn's message again instead of adding
  /// one, and only while that turn is still the last one.
  Future<Result<ChatTurn>> send(
    Chat chat,
    String text, {
    ResolvedAgent? agent,
    List<(ChatAttachment attachment, String path)> attachments = const [],
    List<(ChatAttachment attachment, String storedFileName)> newAttachmentRows =
        const [],
    String? answeredQuestionId,
    ({String turnId, ChatBlockUserMessage message})? retryOf,
    ChatQueuedMessage? queued,
    List<ChatReviewComment> reviewComments = const [],
  }) async {
    if (_disposed || _closing.contains(chat.id)) {
      return const FailureResult(ConflictFailure('Chat session is closing.'));
    }
    if (isTurnActive(chat.id)) {
      return const FailureResult(
        ConflictFailure('A turn is already running in this chat.'),
      );
    }
    final starting = Completer<void>();
    _starting[chat.id] = starting.future;
    try {
      return await _startTurn(
        chat,
        text,
        agent: agent,
        attachments: attachments,
        newAttachmentRows: newAttachmentRows,
        answeredQuestionId: answeredQuestionId,
        retryOf: retryOf,
        queued: queued,
        reviewComments: reviewComments,
      );
    } finally {
      unawaited(_starting.remove(chat.id));
      starting.complete();
      if (queued == null && !_activeTurns.containsKey(chat.id)) {
        // A message queued while this turn failed to start still has to go.
        unawaited(_advance(chat.id));
      }
    }
  }

  Future<Result<ChatTurn>> _startTurn(
    Chat chat,
    String text, {
    required ResolvedAgent? agent,
    required List<(ChatAttachment attachment, String path)> attachments,
    required List<(ChatAttachment attachment, String storedFileName)>
    newAttachmentRows,
    required String? answeredQuestionId,
    required ({String turnId, ChatBlockUserMessage message})? retryOf,
    required ChatQueuedMessage? queued,
    required List<ChatReviewComment> reviewComments,
  }) async {
    final profile = _profiles[chat.harnessId];
    if (profile == null) {
      return FailureResult(
        ValidationFailure(
          'Harness "${chat.harnessId.displayName}" does not support ACP chats.',
        ),
      );
    }

    final detailResult = await _chats.getDetail(chat.id);
    if (detailResult case FailureResult<ChatDetail>(:final failure)) {
      return FailureResult(failure);
    }
    final detail = detailResult.valueOrNull!;
    if (retryOf != null && detail.turns.lastOrNull?.id != retryOf.turnId) {
      return const FailureResult(
        ConflictFailure('Only the last failed turn can be retried.'),
      );
    }
    final priorBlocks = detail.blocks;
    final nextTurnSeq = detail.turns.isEmpty
        ? 1
        : detail.turns.map((t) => t.sequence).reduce((a, b) => a > b ? a : b) +
              1;
    var nextBlockSeq = priorBlocks.isEmpty
        ? 1
        : priorBlocks.map((b) => b.sequence).reduce((a, b) => a > b ? a : b) +
              1;
    final hasPriorTurns = priorBlocks.any((b) => b.turnId != null);
    final tools = HarnessNode.resolveToolLists(
      allowedTools: agent?.allowedTools ?? const <String>[],
      deniedTools: agent?.deniedTools ?? const <String>[],
    );
    final currentSession = _sessions[chat.id];
    if (currentSession != null) {
      currentSession
        ..tools = tools
        ..fullPermissions = chat.fullPermissions;
    }
    final willStartFresh =
        currentSession == null ||
        currentSession.killing != null ||
        (currentSession.bypass && !currentSession.fullPermissions);
    final restoreSeq = (willStartFresh && hasPriorTurns)
        ? nextBlockSeq++
        : null;

    final stamp = _now();
    final turn = ChatTurn(
      id: _generateId(),
      chatId: chat.id,
      sequence: nextTurnSeq,
      status: ChatTurnStatus.running,
      startedAt: stamp,
      harnessId: chat.harnessId,
      model: chat.model,
      effort: chat.effort,
      agentId: chat.agentId,
    );
    final userMessage =
        retryOf?.message ??
        ChatBlockUserMessage(
          id: _generateId(),
          sequence: nextBlockSeq++,
          turnId: turn.id,
          createdAt: stamp,
          text: text,
          attachmentIds: [for (final (att, _) in attachments) att.id],
          reviewComments: queued?.reviewComments ?? reviewComments,
        );

    final started = await _chats.startTurn(
      chat.id,
      turn: turn,
      userMessage: retryOf == null ? userMessage : null,
      now: stamp,
      attachments: [
        for (final (att, storedFileName) in newAttachmentRows)
          (att.copyWith(blockId: userMessage.id), storedFileName),
      ],
      answeredQuestionId: answeredQuestionId,
      queued: queued,
      consumedReviewCommentIds: [for (final c in reviewComments) c.id],
    );
    if (started case FailureResult<void>(:final failure)) {
      return FailureResult(failure);
    }
    if (reviewComments.isNotEmpty) unawaited(emitReviewComments(chat.id));
    final queue = queued == null
        ? null
        : (await _chats.getQueue(chat.id)).valueOrNull;

    final activeTurn = ChatActiveTurn(
      turn: turn,
      nextBlockSeq: () => nextBlockSeq++,
      targetPath: chat.targetPath,
    );
    _activeTurns[chat.id] = activeTurn;
    _sessions[chat.id]?.idleTimer?.cancel();
    _sessions[chat.id]?.idleTimer = null;

    _log.info(
      LogEvent(
        'chat.turn.started',
        fields: {'chatId': chat.id, 'turnId': turn.id},
        userContent: text,
      ),
    );

    if (restoredChatQuestion(detail) case final question?) {
      _emit(
        ChatEventPayload.questionResolved(
          chatId: chat.id,
          questionId: question.questionId,
        ),
      );
    }
    _emit(ChatEventPayload.turnStarted(chatId: chat.id, turn: turn));
    _emit(
      ChatEventPayload.blockUpserted(
        chatId: chat.id,
        block: userMessage,
        attachments: [
          for (final (att, _) in attachments)
            att.copyWith(blockId: userMessage.id),
        ],
      ),
    );
    if (queue != null) emitQueue(chat.id, queue);

    unawaited(
      _runTurn(
        chat: chat,
        profile: profile,
        activeTurn: activeTurn,
        text: text,
        agentPrompt: agent?.prompt,
        tools: tools,
        attachments: attachments,
        priorBlocks: [
          // The prompt already carries the message being retried.
          for (final block in priorBlocks)
            if (block.id != retryOf?.message.id) block,
        ],
        restoreSeq: restoreSeq,
        reviewComments: userMessage.reviewComments,
      ),
    );

    return Success(turn);
  }

  /// Sends a steering message into the running turn of [chat].
  ///
  /// Returns `Success(null)` when no running turn can accept the steer (no
  /// active turn, session not ready, steering not advertised, adapter answered
  /// `promptRequired` or `-32601`, or connection closed), so the caller can
  /// fall back to the message queue without losing the message.
  Future<Result<({ChatBlockUserMessage block, ChatQueue? queue})?>> steer(
    Chat chat,
    String text, {
    List<(ChatAttachment attachment, String path)> attachments = const [],
    List<(ChatAttachment attachment, String storedFileName)> newAttachmentRows =
        const [],
    String? queuedMessageId,
    List<ChatReviewComment> reviewComments = const [],
  }) async {
    if (_disposed || _closing.contains(chat.id)) {
      return const Success(null);
    }
    final activeTurn = _activeTurns[chat.id];
    final session = _sessions[chat.id];
    final sessionId = session?.sessionId;
    if (activeTurn == null ||
        activeTurn.stopRequested ||
        session == null ||
        session.killing != null ||
        sessionId == null ||
        !(session.capabilities?.steering ?? false)) {
      return const Success(null);
    }

    var promptText = text;
    if (_skills case final skills?) {
      promptText = resolveSkillPromptText(
        text: text,
        skills: skills.discover(
          workspaceDirectory: chat.targetPath,
          harnessId: chat.harnessId,
        ),
        harnessCommands:
            session.harnessCommands ??
            _commands?.cachedHarnessCommands(chat.harnessId, chat.targetPath),
        pathContext: _pathContext,
      );
    }
    final prompt = await buildChatPrompt(
      text: promptText,
      agentPrompt: null,
      attachments: attachments,
      capabilities: session.capabilities,
      reviewComments: reviewComments,
    );

    final AcpSteeringResult result;
    try {
      result = await session.client.steer(
        sessionId: sessionId,
        text: prompt.text,
        content: prompt.content,
      );
    } on AcpRpcError catch (e) {
      if (e.code == AcpRpcError.methodNotFoundCode) {
        return const Success(null);
      }
      return FailureResult(
        UnexpectedFailure('Failed to steer the running turn: ${e.message}'),
      );
    } on AcpConnectionClosed {
      return const Success(null);
    }

    if (result.outcome != AcpSteeringOutcome.injected) {
      return const Success(null);
    }

    // enqueue swallows errors, so a throwing write must still yield a result.
    Result<({ChatBlockUserMessage block, ChatQueue? queue})?> outcome =
        const FailureResult(
          UnexpectedFailure('Failed to record the steered message.'),
        );
    await activeTurn.enqueue(() async {
      await _timeline.endOpenText(chat.id, activeTurn);
      final stamp = _now();
      final userMessage = ChatBlockUserMessage(
        id: _generateId(),
        sequence: activeTurn.nextBlockSeq(),
        turnId: activeTurn.turn.id,
        createdAt: stamp,
        text: text,
        attachmentIds: [for (final (att, _) in attachments) att.id],
        reviewComments: reviewComments,
        steered: true,
      );

      if (queuedMessageId != null) {
        final promoted = await _chats.promoteQueuedMessageToBlock(
          chat.id,
          messageId: queuedMessageId,
          block: userMessage,
          now: stamp,
        );
        switch (promoted) {
          case FailureResult<
            ({ChatQueue queue, List<ChatAttachment> attachments})
          >(:final failure):
            outcome = FailureResult(failure);
            return;
          case Success<({ChatQueue queue, List<ChatAttachment> attachments})>(
            :final value,
          ):
            _emit(
              ChatEventPayload.blockUpserted(
                chatId: chat.id,
                block: userMessage,
                attachments: value.attachments,
              ),
            );
            emitQueue(chat.id, value.queue);
            outcome = Success((block: userMessage, queue: value.queue));
        }
      } else {
        final saved = await _chats.addSteeredMessage(
          chat.id,
          block: userMessage,
          now: stamp,
          attachments: [
            for (final (att, storedFileName) in newAttachmentRows)
              (att.copyWith(blockId: userMessage.id), storedFileName),
          ],
          consumedReviewCommentIds: [for (final c in reviewComments) c.id],
        );
        if (reviewComments.isNotEmpty) unawaited(emitReviewComments(chat.id));
        if (saved case FailureResult<void>(:final failure)) {
          outcome = FailureResult(failure);
          return;
        }
        _emit(
          ChatEventPayload.blockUpserted(
            chatId: chat.id,
            block: userMessage,
            attachments: [
              for (final (att, _) in attachments)
                att.copyWith(blockId: userMessage.id),
            ],
          ),
        );
        outcome = Success((block: userMessage, queue: null));
      }

      _log.info(
        LogEvent(
          'chat.turn.steered',
          fields: {'chatId': chat.id, 'turnId': activeTurn.turn.id},
          userContent: text,
        ),
      );
    });
    return outcome;
  }

  /// Requests cancellation of the active turn in [chatId], escalating to a
  /// confirmed process tree kill after [_cancelGrace].
  ///
  /// A Stop that arrives between two queued turns stops the one that starts.
  Future<Result<ChatTurn>> stop(String chatId) async {
    if (!_activeTurns.containsKey(chatId)) await _settleStart(chatId);
    final activeTurn = _activeTurns[chatId];
    if (activeTurn == null) {
      return const FailureResult(
        ConflictFailure('No turn is currently running in this chat.'),
      );
    }

    activeTurn.stopRequested = true;
    final session = _sessions[chatId];
    final sessionId = session?.sessionId;
    if (session != null && sessionId != null) {
      session.client.cancel(sessionId);
    }
    _resolvePending(chatId, activeTurn);
    await _chats.deletePendingQuestions(chatId);

    try {
      final finished = await activeTurn.done.future.timeout(_cancelGrace);
      return Success(finished);
    } on TimeoutException {
      final current = session ?? _sessions[chatId];
      if (current != null) {
        final killed = await _killAndDrop(chatId, current);
        if (killed case FailureResult<void>(:final failure)) {
          return FailureResult(failure);
        }
      }
      final finished = await activeTurn.done.future;
      return Success(finished);
    }
  }

  /// Ends every idle live ACP session for [harnessId] so MCP configuration
  /// changes apply before the next message without interrupting running turns.
  Future<void> endIdleSessionsForHarness(HarnessId harnessId) async {
    final targets = <(String, ChatLiveSession)>[
      for (final entry in _sessions.entries)
        if (entry.value.harnessId == harnessId &&
            !isTurnActive(entry.key) &&
            entry.value.killing == null)
          (entry.key, entry.value),
    ];
    for (final (chatId, session) in targets) {
      await _killAndDrop(chatId, session);
    }
  }

  /// Stops any running turn in [chatId], kills its process tree if live, and
  /// clears its timers and viewer presence.
  Future<Result<void>> end(String chatId) async {
    _closing.add(chatId);
    try {
      await _settleStart(chatId);
      if (_activeTurns.containsKey(chatId)) {
        final stopped = await stop(chatId);
        if (stopped case FailureResult<ChatTurn>(:final failure)) {
          return FailureResult(failure);
        }
      }
      final session = _sessions[chatId];
      if (session != null) {
        final killed = await _killAndDrop(chatId, session);
        if (killed case FailureResult<void>(:final failure)) {
          return FailureResult(failure);
        }
      }
      _viewers.remove(chatId);
      _onChatNoViewers?.call(chatId);
      return const Success<void>(null);
    } finally {
      _closing.remove(chatId);
    }
  }

  /// Records that [viewerId] is viewing [chatId].
  void viewed(String chatId, String viewerId) {
    _viewers.putIfAbsent(chatId, () => <String>{}).add(viewerId);
  }

  /// Records that [viewerId] closed [chatId].
  void closed(String chatId, String viewerId) {
    final set = _viewers[chatId];
    if (set == null) return;
    set.remove(viewerId);
    if (set.isEmpty) {
      _viewers.remove(chatId);
      _onChatNoViewers?.call(chatId);
      _maybeEndIdleSession(chatId);
    }
  }

  /// Removes [viewerId] from all chats it was viewing.
  void viewerGone(String viewerId) {
    final emptied = <String>[];
    for (final entry in _viewers.entries) {
      if (entry.value.remove(viewerId) && entry.value.isEmpty) {
        emptied.add(entry.key);
      }
    }
    for (final chatId in emptied) {
      _viewers.remove(chatId);
      _onChatNoViewers?.call(chatId);
      _maybeEndIdleSession(chatId);
    }
  }

  /// Kills all live sessions on backend shutdown.
  Future<void> dispose() async {
    _disposed = true;
    _backgroundShells.dispose();
    await Future.wait(_starting.values.toList());
    for (final (chatId, turn) in [
      for (final entry in _activeTurns.entries) (entry.key, entry.value),
    ]) {
      await turn.enqueue(() => _timeline.endOpenText(chatId, turn));
    }
    final entries = _sessions.entries.toList();
    for (final entry in entries) {
      await _killAndDrop(entry.key, entry.value);
    }
    await _timeline.close();
  }

  Future<void> _runTurn({
    required Chat chat,
    required AcpHarnessProfile profile,
    required ChatActiveTurn activeTurn,
    required String text,
    required String? agentPrompt,
    required ({List<String> allowed, List<String> denied}) tools,
    required List<(ChatAttachment attachment, String path)> attachments,
    required List<ChatBlock> priorBlocks,
    required int? restoreSeq,
    required List<ChatReviewComment> reviewComments,
  }) async {
    var session = _sessions[chat.id];
    if (session != null && session.killing != null) {
      await session.killing;
      session = _sessions[chat.id];
    }
    if (session != null && session.bypass && !session.fullPermissions) {
      await _killAndDrop(chat.id, session);
      session = null;
    }
    var isFreshSession = false;
    var killSession = false;
    var status = ChatTurnStatus.completed;
    String? errorMessage;
    AcpTokenUsage? promptUsage;

    try {
      if (_disposed) throw Exception('The backend is shutting down.');
      if (session == null) {
        isFreshSession = true;
        session =
            await _opener.spawn(
                chat,
                profile,
                tools: tools,
                onUpdate: (update) => _handleUpdate(chat.id, profile, update),
                onPermissionRequest: (request) => _permissions.request(
                  chat.id,
                  _activeTurns[chat.id],
                  chat.harnessId,
                  request,
                ),
                onQuestionRequest: (request) =>
                    _forms.handle(chat.id, _activeTurns[chat.id], request),
              )
              ..contextUsage = chat.contextUsage
              ..selectedModel = chat.model;
        _sessions[chat.id] = session;
        if (activeTurn.stopRequested) {
          status = ChatTurnStatus.cancelled;
          killSession = true;
        }
      } else {
        session
          ..contextUsage ??= chat.contextUsage
          ..selectedModel = chat.model;
      }

      if (!activeTurn.stopRequested) {
        final sessionId = session.sessionId;
        String? replay;
        if (sessionId == null) {
          replay = await _opener.open(
            chat,
            profile,
            session,
            activeTurn,
            priorBlocks: priorBlocks,
            restoreSeq: restoreSeq,
          );
        }

        if (activeTurn.stopRequested) {
          status = ChatTurnStatus.cancelled;
        } else {
          final freshAgentPrompt = isFreshSession
              ? (session.hasHiveMcp
                    ? (agentPrompt != null && agentPrompt.isNotEmpty
                          ? '$agentPrompt\n\n${profile.askHumanNote}'
                          : profile.askHumanNote)
                    : agentPrompt)
              : null;
          final skills = _skills;
          var promptText = text;
          if (skills != null) {
            if (session.harnessCommands == null) {
              // Allow an available_commands_update buffered right behind
              // session/new to be processed before deciding whether the
              // harness already knows the invoked skill.
              await Future<void>.delayed(Duration.zero);
            }
            promptText = resolveSkillPromptText(
              text: text,
              skills: skills.discover(
                workspaceDirectory: chat.targetPath,
                harnessId: chat.harnessId,
              ),
              harnessCommands:
                  session.harnessCommands ??
                  _commands?.cachedHarnessCommands(
                    chat.harnessId,
                    chat.targetPath,
                  ),
              pathContext: _pathContext,
            );
          }
          final prompt = await buildChatPrompt(
            text: promptText,
            agentPrompt: freshAgentPrompt,
            replay: replay,
            attachments: attachments,
            capabilities: session.capabilities,
            reviewComments: reviewComments,
          );
          final promptResult = await session.client.prompt(
            sessionId: session.sessionId!,
            text: prompt.text,
            content: prompt.content,
          );
          promptUsage = promptResult.usage;
          status = activeTurn.stopRequested
              ? ChatTurnStatus.cancelled
              : ChatTurnStatus.completed;
        }
      }
    } on ChatSpawnFailed catch (e) {
      status = activeTurn.stopRequested
          ? ChatTurnStatus.cancelled
          : ChatTurnStatus.failed;
      if (status == ChatTurnStatus.failed) {
        errorMessage = e.message;
      }
    } on AcpModelRejected catch (e) {
      status = activeTurn.stopRequested
          ? ChatTurnStatus.cancelled
          : ChatTurnStatus.failed;
      if (status == ChatTurnStatus.failed) {
        errorMessage = e.message;
      }
      killSession = true;
    } on AcpRpcError catch (e) {
      status = activeTurn.stopRequested
          ? ChatTurnStatus.cancelled
          : ChatTurnStatus.failed;
      if (status == ChatTurnStatus.failed) {
        errorMessage = e.data != null
            ? '${e.message} ${jsonEncode(e.data)}'
            : e.message;
      }
    } on AcpConnectionClosed {
      killSession = true;
      if (activeTurn.stopRequested) {
        status = ChatTurnStatus.cancelled;
      } else {
        status = ChatTurnStatus.failed;
        final exitCode = await session?.process.exitCode.timeout(
          ChatLiveSession.drainTimeout,
          onTimeout: () => 1,
        );
        await session?.stderrDone.future.timeout(
          ChatLiveSession.drainTimeout,
          onTimeout: () {},
        );
        errorMessage =
            session?.lastStderrLine ??
            'The harness exited unexpectedly (exit code ${exitCode ?? 1}).';
      }
    } on Exception catch (e) {
      killSession = true;
      status = activeTurn.stopRequested
          ? ChatTurnStatus.cancelled
          : ChatTurnStatus.failed;
      if (status == ChatTurnStatus.failed) {
        errorMessage = '$e';
      }
    }

    // Let any microtasks from client.updates enqueue before finishing the turn.
    await Future<void>.delayed(Duration.zero);

    // A turn cut by the shutdown stays active in the database, so the next
    // start marks it interrupted and offers its question again.
    final cutByShutdown = _disposed && status == ChatTurnStatus.failed;

    await activeTurn.enqueue(() async {
      if (cutByShutdown) return;
      _resolvePending(chat.id, activeTurn);
      await _timeline.endOpenText(chat.id, activeTurn);
      for (final handler in _updateHandlers) {
        await handler.endTurn(chat.id, activeTurn);
      }
      if (activeTurn.editedFilePaths.isNotEmpty) {
        final editedBlock = ChatBlockEditedFiles(
          id: _generateId(),
          sequence: activeTurn.nextBlockSeq(),
          turnId: activeTurn.turn.id,
          createdAt: _now(),
          paths: activeTurn.editedFilePaths.toList(),
        );
        await _timeline.saveBlock(chat.id, editedBlock);
      }
      if (promptUsage != null && session != null) {
        final nextUsage = mergePromptTokenUsage(
          previous: session.contextUsage ?? chat.contextUsage,
          usage: promptUsage,
          now: _now(),
          configModel: modelFromConfigOptions(session.configOptions),
          selectedModel: session.selectedModel,
        );
        if (nextUsage != null) {
          await _saveContextUsage(chat.id, session, nextUsage);
        }
      }

      final usageLimitReached =
          status == ChatTurnStatus.failed &&
          errorMessage != null &&
          profile.rateLimitPattern.hasMatch(errorMessage);
      final shownError = sanitizeHarnessText(errorMessage);
      final finishedAt = _now();
      await _chats.finishTurn(
        activeTurn.turn.id,
        status,
        finishedAt: finishedAt,
        errorMessage: shownError,
      );
      if (status != ChatTurnStatus.completed) {
        await _pauseQueue(
          chat.id,
          status == ChatTurnStatus.failed
              ? ChatQueuePauseReason.failed
              : ChatQueuePauseReason.stopped,
        );
      }
      final finishedTurn = activeTurn.turn.copyWith(
        status: status,
        finishedAt: finishedAt,
        errorMessage: shownError,
      );
      _log.info(
        LogEvent(
          'chat.turn.finished',
          fields: {
            'chatId': chat.id,
            'turnId': activeTurn.turn.id,
            'status': status.name,
          },
        ),
      );
      _emit(
        ChatEventPayload.turnFinished(
          chatId: chat.id,
          turn: finishedTurn,
          usageLimitReached: usageLimitReached,
        ),
      );
      if (!activeTurn.done.isCompleted) {
        activeTurn.done.complete(finishedTurn);
      }
    });

    if (activeTurn.stopRequested && status == ChatTurnStatus.completed) {
      // Stop arrived while the finished turn was being saved.
      await _pauseQueue(chat.id, ChatQueuePauseReason.stopped);
    }
    _activeTurns.remove(chat.id);

    if (session != null && killSession) await _killAndDrop(chat.id, session);
    await _advance(chat.id);
    if (session != null && !killSession && !isTurnActive(chat.id)) {
      _scheduleOrEndIdle(chat.id, session);
    }
  }

  Future<void> _pauseQueue(String chatId, ChatQueuePauseReason reason) async {
    final paused = await _chats.setQueuePause(chatId, reason);
    if (paused.valueOrNull case final queue? when queue.messages.isNotEmpty) {
      emitQueue(chatId, queue);
    }
  }

  Future<void> _advance(String chatId) async {
    final advancing = onTurnEnded?.call(chatId);
    if (advancing == null) return;
    _advancing[chatId] = advancing;
    try {
      await advancing;
    } finally {
      if (identical(_advancing[chatId], advancing)) {
        unawaited(_advancing.remove(chatId));
      }
    }
  }

  /// Waits until no turn of [chatId] is about to start.
  Future<void> _settleStart(String chatId) async {
    await _advancing[chatId];
    await _starting[chatId];
  }

  void _handleUpdate(
    String chatId,
    AcpHarnessProfile profile,
    AcpSessionUpdate update,
  ) {
    if (update is AcpAvailableCommandsUpdate) {
      final rawCommands = List<ChatAvailableCommand>.unmodifiable([
        for (final cmd in update.commands) toChatAvailableCommand(cmd),
      ]);
      final session = _sessions[chatId];
      final merged = session != null && _commands != null
          ? _commands.merge(
              rawCommands,
              harnessId: session.harnessId,
              workingDirectory: session.workingDirectory,
            )
          : session != null && _skills != null
          ? mergeCommandsWithSkills(
              harnessCommands: rawCommands,
              skills: _skills.discover(
                workspaceDirectory: session.workingDirectory,
                harnessId: session.harnessId,
              ),
              pathContext: _pathContext,
            )
          : rawCommands;
      if (session != null) {
        session
          ..harnessCommands = rawCommands
          ..availableCommands = merged;
        _commands?.record(
          session.harnessId,
          session.workingDirectory,
          rawCommands,
        );
      }
      _emit(
        ChatEventPayload.availableCommandsUpdated(
          chatId: chatId,
          commands: merged,
        ),
      );
      return;
    }
    final activeTurn = _activeTurns[chatId];
    if (update is AcpUsageUpdate) {
      Future<void> applyUsage() async {
        final session = _sessions[chatId];
        if (session == null) return;
        final nextUsage = mergeContextUsageUpdate(
          previous: session.contextUsage,
          update: update,
          now: _now(),
          updateModel: profile.modelFromUsageUpdate(update),
          configModel: modelFromConfigOptions(session.configOptions),
          selectedModel: session.selectedModel,
        );
        if (nextUsage != null) {
          await _saveContextUsage(chatId, session, nextUsage);
        }
      }

      if (activeTurn != null) {
        unawaited(activeTurn.enqueue(applyUsage));
      } else {
        _enqueueUsageWrite(chatId, applyUsage);
      }
      return;
    }
    if (update is AcpAsyncTaskSpawned) {
      _backgroundShells.handleSpawned(chatId, update);
      return;
    }
    if (update is AcpAsyncTaskProgress) {
      _backgroundShells.handleProgress(chatId, update);
      return;
    }
    if (update is AcpAsyncTaskStateUpdate) {
      _backgroundShells.handleStateUpdate(chatId, update);
      return;
    }
    if (update is AcpToolCallUpdate) {
      _backgroundShells.handleToolCallUpdate(chatId, update);
    }
    if (activeTurn != null) {
      for (final handler in _updateHandlers) {
        if (handler.accepts(update)) {
          handler.handle(chatId, activeTurn, update);
        }
      }
    }
  }

  Future<void> _saveContextUsage(
    String chatId,
    ChatLiveSession session,
    ChatContextUsage usage,
  ) async {
    session.contextUsage = usage;
    final saved = await _chats.setContextUsage(chatId, usage);
    if (saved case FailureResult<void>(:final failure)) {
      _log.warning(
        LogEvent(
          'chat.session.warning',
          fields: {'chatId': chatId, 'message': failure.message},
        ),
      );
      return;
    }
    _emit(
      ChatEventPayload.contextUsageUpdated(chatId: chatId, contextUsage: usage),
    );
  }

  void _enqueueUsageWrite(String chatId, Future<void> Function() action) {
    final previous = _usageQueue[chatId] ?? Future<void>.value();
    final next = previous.then(
      (_) => action(),
      onError: (Object _, StackTrace _) {},
    );
    _usageQueue[chatId] = next;
    unawaited(
      next.whenComplete(() {
        if (identical(_usageQueue[chatId], next)) {
          unawaited(_usageQueue.remove(chatId));
        }
      }),
    );
  }

  void _scheduleOrEndIdle(String chatId, ChatLiveSession session) {
    if (_sessions[chatId] != session) return;
    if (_backgroundShells.hasRunning(chatId)) {
      session.idleTimer?.cancel();
      session.idleTimer = null;
      return;
    }
    final hasViewers = _viewers[chatId]?.isNotEmpty ?? false;
    if (!hasViewers) {
      unawaited(_killAndDrop(chatId, session));
      return;
    }
    session.idleTimer?.cancel();
    session.idleTimer = Timer(_idleTimeout, () {
      if (isTurnActive(chatId)) return;
      if (_backgroundShells.hasRunning(chatId)) return;
      unawaited(_killAndDrop(chatId, session));
    });
  }

  void _maybeEndIdleSession(String chatId) {
    final session = _sessions[chatId];
    if (session == null) return;
    if (isTurnActive(chatId)) return;
    if (_backgroundShells.hasRunning(chatId)) return;
    if (_viewers[chatId]?.isNotEmpty ?? false) return;
    unawaited(_killAndDrop(chatId, session));
  }

  Future<Result<void>> _killAndDrop(String chatId, ChatLiveSession session) {
    final existing = session.killing;
    if (existing != null) return existing;
    session.idleTimer?.cancel();
    session.idleTimer = null;
    final future = _performKillAndDrop(chatId, session);
    session.killing = future;
    return future;
  }

  Future<Result<void>> _performKillAndDrop(
    String chatId,
    ChatLiveSession session,
  ) async {
    _forms.cancelAll(chatId);
    final killed = await session.process.killTree();
    if (killed.isSuccess) {
      if (_sessions[chatId] == session) {
        _sessions.remove(chatId);
        if (session.capabilities?.steering ?? false) {
          _emit(
            ChatEventPayload.steeringSupportChanged(
              chatId: chatId,
              supported: false,
            ),
          );
        }
      }
      _backgroundShells.clearSession(chatId, notify: !_disposed);
      await session.client.close();
      await session.close();
    } else {
      session.killing = null;
    }
    return killed;
  }

  void _resolvePending(String chatId, ChatActiveTurn activeTurn) {
    _permissions.cancelPending(chatId, activeTurn);
    _questions.cancelPending(chatId, activeTurn);
    _forms.cancelForTurn(chatId, activeTurn);
  }

  void _emit(ChatEventPayload payload) {
    _timeline.emit(payload);
  }
}
