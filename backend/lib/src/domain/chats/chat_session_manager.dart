import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_folder_store.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_repository.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_transcript_replay.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/acp_harness_profile.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_harness_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_permission_policy.dart'
    as policy;
import 'package:agentic_hive_backend/src/domain/nodes/harness_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/pauses/human_answer_format.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_backend/src/util/ids.dart';
import 'package:agentic_hive_backend/src/version.dart';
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
    String Function()? generateId,
    DateTime Function()? now,
  }) : _profiles = {for (final profile in profiles) profile.harnessId: profile},
       _generateId = generateId ?? randomId,
       _now = now ?? _utcNow;

  static const Duration _drainTimeout = Duration(seconds: 2);
  static const int _maxStderrLength = 64 * 1024;
  static final Logger _log = Logger('chats');

  static DateTime _utcNow() => DateTime.now().toUtc();

  final ChatRepository _chats;
  final ChatFolderStore _folders;
  final Map<HarnessId, AcpHarnessProfile> _profiles;
  final Duration _idleTimeout;
  final Duration _cancelGrace;
  final AcpStdioMcpServer? Function(String chatId)? _hiveMcpServer;
  final String Function() _generateId;
  final DateTime Function() _now;

  final StreamController<ChatEventPayload> _events =
      StreamController<ChatEventPayload>.broadcast();
  final Map<String, _LiveSession> _sessions = <String, _LiveSession>{};
  final Map<String, _ActiveTurn> _activeTurns = <String, _ActiveTurn>{};
  final Map<String, Set<String>> _viewers = <String, Set<String>>{};
  final Set<String> _closing = <String>{};
  bool _disposed = false;

  /// Broadcast stream of chat turn and block events.
  Stream<ChatEventPayload> get events => _events.stream;

  /// Whether [chatId] currently has a live ACP process.
  bool isLive(String chatId) {
    final session = _sessions[chatId];
    return session != null && session.killing == null;
  }

  /// Whether [chatId] currently has an active turn in flight.
  bool isTurnActive(String chatId) => _activeTurns.containsKey(chatId);

  /// Updates the live full-permissions flag for [chatId], if a session is live.
  void setFullPermissions(String chatId, bool value) {
    _sessions[chatId]?.fullPermissions = value;
  }

  /// Returns all currently pending permission and question requests for
  /// [chatId].
  List<ChatEventPayload> pendingRequests(String chatId) {
    final turn = _activeTurns[chatId];
    if (turn == null) return const <ChatEventPayload>[];
    return <ChatEventPayload>[
      for (final entry in turn.permissions.values) entry.event,
      for (final entry in turn.questions.values) entry.event,
    ];
  }

  /// Answers a pending permission request [requestId] in [chatId] with
  /// [optionId].
  Result<void> answerPermission(
    String chatId,
    String requestId,
    String optionId,
  ) {
    final turn = _activeTurns[chatId];
    final pending = turn?.permissions[requestId];
    if (pending == null) {
      return FailureResult(
        NotFoundFailure('Permission request "$requestId" is not pending.'),
      );
    }
    final validOption = pending.event.options.any(
      (o) => o.optionId == optionId,
    );
    if (!validOption) {
      return FailureResult(
        ValidationFailure(
          'Option "$optionId" is not offered for permission request '
          '"$requestId".',
        ),
      );
    }
    turn!.permissions.remove(requestId);
    if (!pending.reply.isCompleted) {
      pending.reply.complete(AcpPermissionRequest.selected(optionId));
    }
    _emit(
      ChatEventPayload.permissionResolved(
        chatId: chatId,
        requestId: requestId,
        optionId: optionId,
      ),
    );
    return const Success<void>(null);
  }

  /// Asks the human [questions] inside the active turn of [chatId] and blocks
  /// until answered or the turn ends.
  Future<Result<String>> askHuman(String chatId, List<Question> questions) {
    final turn = _activeTurns[chatId];
    if (turn == null || turn.stopRequested) {
      return Future<Result<String>>.value(
        const FailureResult(
          ConflictFailure('No turn is running in this chat.'),
        ),
      );
    }
    final questionId = _generateId();
    final event = ChatEventQuestionRequested(
      chatId: chatId,
      turnId: turn.turn.id,
      questionId: questionId,
      questions: questions,
    );
    final completer = Completer<Result<String>>();
    turn.questions[questionId] = (
      event: event,
      questions: questions,
      answer: completer,
    );
    _emit(event);
    return completer.future;
  }

  /// Answers a pending [questionId] in [chatId] with [answers].
  Result<void> answerQuestion(
    String chatId,
    String questionId,
    List<String> answers,
  ) {
    final turn = _activeTurns[chatId];
    final pending = turn?.questions[questionId];
    if (pending == null) {
      return FailureResult(
        NotFoundFailure('Question "$questionId" is not pending.'),
      );
    }
    if (answers.length != pending.questions.length) {
      return FailureResult(
        ValidationFailure(
          'Expected ${pending.questions.length} answer(s) '
          '(got ${answers.length}).',
        ),
      );
    }
    if (!answers.any((a) => a.trim().isNotEmpty)) {
      return const FailureResult(
        ValidationFailure('At least one answer must be non-blank.'),
      );
    }
    turn!.questions.remove(questionId);
    if (!pending.answer.isCompleted) {
      pending.answer.complete(
        Success(
          formatHumanAnswer(questions: pending.questions, answers: answers),
        ),
      );
    }
    _emit(
      ChatEventPayload.questionResolved(chatId: chatId, questionId: questionId),
    );
    return const Success<void>(null);
  }

  /// Ends any live ACP process for [chatId] without clearing viewer presence.
  Future<Result<void>> endSession(String chatId) async {
    if (_activeTurns.containsKey(chatId)) {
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
  Future<Result<ChatTurn>> send(
    Chat chat,
    String text, {
    ResolvedAgent? agent,
    List<(ChatAttachment attachment, String path)> attachments = const [],
    List<(ChatAttachment attachment, String storedFileName)> newAttachmentRows =
        const [],
  }) async {
    if (_disposed || _closing.contains(chat.id)) {
      return const FailureResult(ConflictFailure('Chat session is closing.'));
    }
    if (_activeTurns.containsKey(chat.id)) {
      return const FailureResult(
        ConflictFailure('A turn is already running in this chat.'),
      );
    }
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
    final userMessage = ChatBlockUserMessage(
      id: _generateId(),
      sequence: nextBlockSeq++,
      turnId: turn.id,
      createdAt: stamp,
      text: text,
      attachmentIds: [for (final (att, _) in attachments) att.id],
    );

    final started = await _chats.startTurn(
      chat.id,
      turn: turn,
      userMessage: userMessage,
      now: stamp,
      attachments: [
        for (final (att, storedFileName) in newAttachmentRows)
          (att.copyWith(blockId: userMessage.id), storedFileName),
      ],
    );
    if (started case FailureResult<void>(:final failure)) {
      return FailureResult(failure);
    }

    final activeTurn = _ActiveTurn(
      turn: turn,
      nextBlockSeq: () => nextBlockSeq++,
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

    unawaited(
      _runTurn(
        chat: chat,
        profile: profile,
        activeTurn: activeTurn,
        text: text,
        agentPrompt: agent?.prompt,
        tools: tools,
        attachments: attachments,
        priorBlocks: priorBlocks,
        restoreSeq: restoreSeq,
      ),
    );

    return Success(turn);
  }

  /// Requests cancellation of the active turn in [chatId], escalating to a
  /// confirmed process tree kill after [_cancelGrace].
  Future<Result<ChatTurn>> stop(String chatId) async {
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

  /// Stops any running turn in [chatId], kills its process tree if live, and
  /// clears its timers and viewer presence.
  Future<Result<void>> end(String chatId) async {
    _closing.add(chatId);
    try {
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
      _maybeEndIdleSession(chatId);
    }
  }

  /// Kills all live sessions on backend shutdown.
  Future<void> dispose() async {
    _disposed = true;
    final entries = _sessions.entries.toList();
    for (final entry in entries) {
      await _killAndDrop(entry.key, entry.value);
    }
    await _events.close();
  }

  Future<void> _runTurn({
    required Chat chat,
    required AcpHarnessProfile profile,
    required _ActiveTurn activeTurn,
    required String text,
    required String? agentPrompt,
    required ({List<String> allowed, List<String> denied}) tools,
    required List<(ChatAttachment attachment, String path)> attachments,
    required List<ChatBlock> priorBlocks,
    required int? restoreSeq,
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

    try {
      if (session == null) {
        isFreshSession = true;
        session = await _spawnSession(chat, profile, tools: tools);
        if (activeTurn.stopRequested) {
          status = ChatTurnStatus.cancelled;
          killSession = true;
        }
      }

      if (!activeTurn.stopRequested) {
        final sessionId = session.sessionId;
        String? replay;
        if (sessionId == null) {
          final init = await session.client.initialize(
            clientName: 'agentic-hive',
            clientVersion: backendVersion,
          );
          session.capabilities = init.capabilities;
          // Granted for every session: a live session cannot gain a folder
          // when a later turn first attaches files.
          final additionalDirs = profile.buildAdditionalDirectories(
            attachmentsDir: _folders.attachmentsDir(chat.id),
          );
          final mcpServers = _resolveMcpServers(chat.id);
          session.hasHiveMcp = mcpServers.isNotEmpty;
          final storedId = (await _chats.getExternalSessionId(chat.id))
              .valueOrNull;
          var usedNew = false;
          AcpNewSessionResult? reopened;
          final caps = init.capabilities;
          if (storedId != null && caps.resumeSession) {
            try {
              reopened = await session.client.resumeSession(
                sessionId: storedId,
                cwd: chat.targetPath,
                mcpServers: mcpServers,
                additionalDirectories: additionalDirs,
              );
            } on AcpRpcError {
              reopened = null;
            }
          }
          if (reopened == null && storedId != null && caps.loadSession) {
            session.discardUpdates = true;
            try {
              reopened = await session.client.loadSession(
                sessionId: storedId,
                cwd: chat.targetPath,
                mcpServers: mcpServers,
                additionalDirectories: additionalDirs,
              );
            } on AcpRpcError {
              reopened = null;
            } finally {
              // Flush queued session/update events before re-enabling.
              await Future<void>.delayed(Duration.zero);
              session.discardUpdates = false;
            }
          }
          if (reopened == null) {
            usedNew = true;
            reopened = await session.client.newSession(
              cwd: chat.targetPath,
              mcpServers: mcpServers,
              additionalDirectories: additionalDirs,
            );
          }
          if (usedNew) profile.reportSessionCatalog(reopened.configOptions);
          session.sessionId = reopened.sessionId;
          final setExtResult = await _chats.setExternalSessionId(
            chat.id,
            reopened.sessionId,
          );
          if (setExtResult case FailureResult<void>(:final failure)) {
            _log.warning(
              LogEvent(
                'chat.session.warning',
                fields: {'chatId': chat.id, 'message': failure.message},
              ),
            );
          }
          final useBypass = session.fullPermissions;
          session.bypass = useBypass;
          session.configOptions = await profile.configureSession(
            session.client,
            reopened,
            model: chat.model,
            effort: chat.effort,
            fullPermissions: useBypass,
            warn: (message) => _log.warning(
              LogEvent(
                'chat.session.warning',
                fields: {'chatId': chat.id, 'message': message},
              ),
            ),
          );
          if (usedNew && priorBlocks.any((b) => b.turnId != null)) {
            final attResult = await _chats.listAttachmentFiles(chat.id);
            final attMap = <String, ({String path, String fileName})>{
              if (attResult case Success(:final value))
                for (final (att, storedName) in value)
                  att.id: (
                    path: p.join(_folders.attachmentsDir(chat.id), storedName),
                    fileName: att.fileName,
                  ),
            };
            replay = buildChatTranscriptReplay(
              priorBlocks,
              attachments: attMap,
            );
            if (priorBlocks.lastOrNull is! ChatBlockDivider) {
              final divider = ChatBlock.divider(
                id: _generateId(),
                sequence: restoreSeq ?? activeTurn.nextBlockSeq(),
                createdAt: _now(),
                kind: ChatDividerKind.sessionRestored,
              );
              await activeTurn.enqueue(() async {
                await _chats.upsertBlock(chat.id, divider, now: _now());
                _emit(
                  ChatEventPayload.blockUpserted(
                    chatId: chat.id,
                    block: divider,
                  ),
                );
              });
            }
          }
        }

        if (activeTurn.stopRequested) {
          status = ChatTurnStatus.cancelled;
        } else {
          final freshAgentPrompt = isFreshSession
              ? (session.hasHiveMcp
                    ? (agentPrompt != null && agentPrompt.isNotEmpty
                          ? '$agentPrompt\n\n$acpAskHumanNote'
                          : acpAskHumanNote)
                    : agentPrompt)
              : null;
          final prompt = await _buildPrompt(
            text: text,
            agentPrompt: freshAgentPrompt,
            replay: replay,
            attachments: attachments,
            capabilities: session.capabilities,
          );
          await session.client.prompt(
            sessionId: session.sessionId!,
            text: prompt.text,
            content: prompt.content,
          );
          status = activeTurn.stopRequested
              ? ChatTurnStatus.cancelled
              : ChatTurnStatus.completed;
        }
      }
    } on _SpawnFailed catch (e) {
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
          _drainTimeout,
          onTimeout: () => 1,
        );
        await session?.stderrDone.future.timeout(
          _drainTimeout,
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

    await activeTurn.enqueue(() async {
      _resolvePending(chat.id, activeTurn);
      if (activeTurn.editedFilePaths.isNotEmpty) {
        final editedBlock = ChatBlockEditedFiles(
          id: _generateId(),
          sequence: activeTurn.nextBlockSeq(),
          turnId: activeTurn.turn.id,
          createdAt: _now(),
          paths: activeTurn.editedFilePaths.toList(),
        );
        await _chats.upsertBlock(chat.id, editedBlock, now: _now());
        _emit(
          ChatEventPayload.blockUpserted(chatId: chat.id, block: editedBlock),
        );
      }

      final finishedAt = _now();
      await _chats.finishTurn(
        activeTurn.turn.id,
        status,
        finishedAt: finishedAt,
        errorMessage: errorMessage,
      );
      final finishedTurn = activeTurn.turn.copyWith(
        status: status,
        finishedAt: finishedAt,
        errorMessage: errorMessage,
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
      final usageLimitReached =
          status == ChatTurnStatus.failed &&
          errorMessage != null &&
          profile.rateLimitPattern.hasMatch(errorMessage);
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

    _activeTurns.remove(chat.id);

    if (session != null) {
      if (killSession) {
        await _killAndDrop(chat.id, session);
      } else {
        _scheduleOrEndIdle(chat.id, session);
      }
    }
  }

  Future<({String? text, List<AcpContentBlock> content})> _buildPrompt({
    required String text,
    required String? agentPrompt,
    required List<(ChatAttachment attachment, String path)> attachments,
    required AcpAgentCapabilities? capabilities,
    String? replay,
  }) async {
    final content = <AcpContentBlock>[];
    final fallback = <(ChatAttachment attachment, String path)>[];
    final canImage = capabilities?.promptImage ?? false;
    final canEmbedded = capabilities?.promptEmbeddedContext ?? false;

    for (final (att, path) in attachments) {
      final uri = Uri.file(path).toString();
      if (att.kind == ChatAttachmentKind.image && canImage) {
        final bytes = await File(path).readAsBytes();
        content.add(
          AcpImageBlock(
            data: base64Encode(bytes),
            mimeType: att.mimeType,
            uri: uri,
          ),
        );
      } else if (att.mimeType == ChatAttachmentLimits.pdfMimeType &&
          canEmbedded) {
        final bytes = await File(path).readAsBytes();
        content.add(
          AcpBlobResourceBlock(
            uri: uri,
            blob: base64Encode(bytes),
            mimeType: att.mimeType,
          ),
        );
      } else if (att.mimeType == ChatAttachmentLimits.textMimeType &&
          canEmbedded) {
        final fileText = await File(path).readAsString();
        content.add(
          AcpTextResourceBlock(
            uri: uri,
            text: fileText,
            mimeType: att.mimeType,
          ),
        );
      } else {
        fallback.add((att, path));
      }
    }

    final fallbackLines = [
      for (final (att, path) in fallback) '- $path (${att.fileName})',
    ].join('\n');
    final fallbackSection =
        '## Chat attachments\n'
        'Open these files with your file-reading tool:\n'
        '$fallbackLines';
    final parts = <String>[
      if (agentPrompt != null && agentPrompt.isNotEmpty) agentPrompt,
      if (replay != null && replay.isNotEmpty) replay,
      if (text.isNotEmpty) text,
      if (fallback.isNotEmpty) fallbackSection,
    ];
    final joined = parts.join('\n\n');
    return (text: joined.isEmpty ? null : joined, content: content);
  }

  Future<_LiveSession> _spawnSession(
    Chat chat,
    AcpHarnessProfile profile, {
    required ({List<String> allowed, List<String> denied}) tools,
  }) async {
    // Granted for every session: a live session cannot gain a folder when a
    // later turn first attaches files.
    final attDirResult = await _folders.createAttachmentsDir(chat.id);
    if (attDirResult case FailureResult<String>(:final failure)) {
      throw _SpawnFailed(failure.message);
    }
    final started = await profile.processLauncher.start(
      ProcessInvocation(
        executable: profile.executable,
        arguments: profile.buildLaunchArguments(
          attachmentsDir: attDirResult.valueOrNull,
        ),
        workingDirectory: chat.targetPath,
        runId: 'chat:${chat.id}',
        nodeId: 'chat',
      ),
    );
    if (started case FailureResult<DuplexProcess>(:final failure)) {
      throw _SpawnFailed(failure.message);
    }
    final process = started.valueOrNull!;
    late final _LiveSession live;

    final client = AcpClient(
      input: process.stdout,
      output: process.stdin,
      onAgentRequest: (request) => switch (request) {
        AcpPermissionRequest() =>
          policy.answerPermission(
                request,
                fullPermissions: live.fullPermissions,
                allowedTools: live.tools.allowed,
                deniedTools: live.tools.denied,
              ) ??
              _requestPermission(chat.id, chat.harnessId, request),
        AcpQuestionRequest() => AcpQuestionRequest.declined(),
        AcpOtherRequest() => throw AcpRpcError.methodNotFound(request.method),
      },
    );

    final stderrDone = Completer<void>();
    var stderrLength = 0;

    live =
        _LiveSession(
            process: process,
            client: client,
            stderrDone: stderrDone,
            fullPermissions: chat.fullPermissions,
            tools: tools,
          )
          ..updatesSub = client.updates.listen((update) {
            if (live.discardUpdates) return;
            final activeTurn = _activeTurns[chat.id];
            if (activeTurn != null) {
              _handleUpdate(chat.id, activeTurn, update);
            }
          })
          ..stderrSub = const Utf8Decoder(allowMalformed: true)
              .bind(process.stderr)
              .transform(const LineSplitter())
              .listen(
                (line) {
                  final trimmed = line.trim();
                  if (trimmed.isNotEmpty && stderrLength < _maxStderrLength) {
                    live.lastStderrLine = trimmed;
                    stderrLength += line.length;
                  }
                },
                onError: (Object _) {},
                onDone: () {
                  if (!stderrDone.isCompleted) stderrDone.complete();
                },
              );
    _sessions[chat.id] = live;

    unawaited(
      process.exitCode.then((_) async {
        await client.done.timeout(_drainTimeout, onTimeout: () {});
        await client.close();
      }),
    );

    return live;
  }

  void _handleUpdate(String chatId, _ActiveTurn turn, AcpSessionUpdate update) {
    switch (update) {
      case AcpMessageChunk(:final text):
        if (text.isEmpty) return;
        unawaited(
          turn.enqueue(() async {
            final open = turn.openTextBlock;
            if (open is ChatBlockAgentMessage) {
              final updated = open.copyWith(markdown: '${open.markdown}$text');
              turn.openTextBlock = updated;
              await _chats.upsertBlock(chatId, updated, now: _now());
              _emit(
                ChatEventPayload.markdownDelta(
                  chatId: chatId,
                  turnId: turn.turn.id,
                  blockId: updated.id,
                  text: text,
                ),
              );
            } else {
              final block = ChatBlockAgentMessage(
                id: _generateId(),
                sequence: turn.nextBlockSeq(),
                turnId: turn.turn.id,
                createdAt: _now(),
                markdown: text,
              );
              turn.openTextBlock = block;
              await _chats.upsertBlock(chatId, block, now: _now());
              _emit(
                ChatEventPayload.blockUpserted(chatId: chatId, block: block),
              );
            }
          }),
        );
      case AcpThoughtChunk(:final text):
        if (text.isEmpty) return;
        unawaited(
          turn.enqueue(() async {
            final open = turn.openTextBlock;
            if (open is ChatBlockThought) {
              final updated = open.copyWith(text: '${open.text}$text');
              turn.openTextBlock = updated;
              await _chats.upsertBlock(chatId, updated, now: _now());
              _emit(
                ChatEventPayload.thinkingDelta(
                  chatId: chatId,
                  turnId: turn.turn.id,
                  blockId: updated.id,
                  text: text,
                ),
              );
            } else {
              final block = ChatBlockThought(
                id: _generateId(),
                sequence: turn.nextBlockSeq(),
                turnId: turn.turn.id,
                createdAt: _now(),
                text: text,
              );
              turn.openTextBlock = block;
              await _chats.upsertBlock(chatId, block, now: _now());
              _emit(
                ChatEventPayload.blockUpserted(chatId: chatId, block: block),
              );
            }
          }),
        );
      case AcpToolCallUpdate():
        unawaited(
          turn.enqueue(() async {
            turn.openTextBlock = null;
            final prev = turn.toolCalls[update.toolCallId];
            final locationPaths = update.locations != null
                ? [for (final loc in update.locations!) loc.path]
                : (prev?.locationPaths ?? const <String>[]);
            final diffs = update.content != null
                ? [
                    for (final item in update.content!)
                      if (item is AcpToolCallDiff)
                        ChatFileDiff(
                          path: item.path,
                          oldText: item.oldText,
                          newText: item.newText,
                        ),
                  ]
                : (prev?.block.diffs ?? const <ChatFileDiff>[]);
            for (final diff in diffs) {
              turn.editedFilePaths.add(diff.path);
            }
            final paths = <String>{
              ...locationPaths,
              for (final diff in diffs) diff.path,
            }.toList();

            final block = ChatBlockToolCall(
              id: prev?.block.id ?? _generateId(),
              sequence: prev?.block.sequence ?? turn.nextBlockSeq(),
              turnId: turn.turn.id,
              createdAt: prev?.block.createdAt ?? _now(),
              toolCallId: update.toolCallId,
              title: update.title ?? prev?.block.title ?? '',
              kind: update.kind ?? prev?.block.kind ?? '',
              status: update.status ?? prev?.block.status ?? 'pending',
              paths: paths,
              diffs: diffs,
            );
            turn.toolCalls[update.toolCallId] = (
              block: block,
              locationPaths: locationPaths,
            );
            await _chats.upsertBlock(chatId, block, now: _now());
            _emit(ChatEventPayload.blockUpserted(chatId: chatId, block: block));
          }),
        );
      case AcpPlanUpdate(:final entries):
        unawaited(
          turn.enqueue(() async {
            turn.openTextBlock = null;
            final prev = turn.planBlock;
            final block = ChatBlockPlan(
              id: prev?.id ?? _generateId(),
              sequence: prev?.sequence ?? turn.nextBlockSeq(),
              turnId: turn.turn.id,
              createdAt: prev?.createdAt ?? _now(),
              items: [
                for (final entry in entries)
                  ChatPlanItem(
                    content: entry.content,
                    status: switch (entry.status) {
                      'in_progress' => ChatPlanItemStatus.inProgress,
                      'completed' => ChatPlanItemStatus.completed,
                      _ => ChatPlanItemStatus.pending,
                    },
                  ),
              ],
            );
            turn.planBlock = block;
            await _chats.upsertBlock(chatId, block, now: _now());
            _emit(ChatEventPayload.blockUpserted(chatId: chatId, block: block));
          }),
        );
      case AcpUsageUpdate() ||
          AcpAvailableCommandsUpdate() ||
          AcpUnknownUpdate():
        break;
    }
  }

  void _scheduleOrEndIdle(String chatId, _LiveSession session) {
    if (_sessions[chatId] != session) return;
    final hasViewers = _viewers[chatId]?.isNotEmpty ?? false;
    if (!hasViewers) {
      unawaited(_killAndDrop(chatId, session));
      return;
    }
    session.idleTimer?.cancel();
    session.idleTimer = Timer(_idleTimeout, () {
      if (_activeTurns.containsKey(chatId)) return;
      unawaited(_killAndDrop(chatId, session));
    });
  }

  void _maybeEndIdleSession(String chatId) {
    final session = _sessions[chatId];
    if (session == null) return;
    if (_activeTurns.containsKey(chatId)) return;
    if (_viewers[chatId]?.isNotEmpty ?? false) return;
    unawaited(_killAndDrop(chatId, session));
  }

  Future<Result<void>> _killAndDrop(String chatId, _LiveSession session) {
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
    _LiveSession session,
  ) async {
    final killed = await session.process.killTree();
    if (killed.isSuccess) {
      if (_sessions[chatId] == session) {
        _sessions.remove(chatId);
      }
      await session.client.close();
      await session.close();
    } else {
      session.killing = null;
    }
    return killed;
  }

  List<AcpStdioMcpServer> _resolveMcpServers(String chatId) {
    final factory = _hiveMcpServer;
    if (factory == null) return const <AcpStdioMcpServer>[];
    final server = factory(chatId);
    if (server == null) {
      _log.warning(
        LogEvent(
          'chat.session.warning',
          fields: {
            'chatId': chatId,
            'message':
                'Could not resolve hive-mcp; starting chat session without '
                'Hive MCP tools.',
          },
        ),
      );
      return const <AcpStdioMcpServer>[];
    }
    return <AcpStdioMcpServer>[server];
  }

  Future<Map<String, Object?>> _requestPermission(
    String chatId,
    HarnessId harness,
    AcpPermissionRequest request,
  ) {
    final activeTurn = _activeTurns[chatId];
    if (activeTurn == null || activeTurn.stopRequested) {
      return Future<Map<String, Object?>>.value(
        AcpPermissionRequest.cancelled(),
      );
    }
    final perm = policy.toPermissionRequest(request, harness: harness);
    final requestId = _generateId();
    final event = ChatEventPermissionRequested(
      chatId: chatId,
      turnId: activeTurn.turn.id,
      requestId: requestId,
      toolTitle: perm.toolTitle,
      toolKind: perm.toolKind,
      details: perm.details,
      options: [
        for (final o in perm.options)
          ChatPermissionOption(optionId: o.id, name: o.label, kind: o.kind),
      ],
    );
    final completer = Completer<Map<String, Object?>>();
    activeTurn.permissions[requestId] = (event: event, reply: completer);
    _emit(event);
    return completer.future;
  }

  void _resolvePending(String chatId, _ActiveTurn activeTurn) {
    if (activeTurn.permissions.isNotEmpty) {
      final entries = activeTurn.permissions.entries.toList();
      activeTurn.permissions.clear();
      for (final entry in entries) {
        if (!entry.value.reply.isCompleted) {
          entry.value.reply.complete(AcpPermissionRequest.cancelled());
        }
        _emit(
          ChatEventPayload.permissionResolved(
            chatId: chatId,
            requestId: entry.key,
          ),
        );
      }
    }
    if (activeTurn.questions.isNotEmpty) {
      final entries = activeTurn.questions.entries.toList();
      activeTurn.questions.clear();
      for (final entry in entries) {
        if (!entry.value.answer.isCompleted) {
          entry.value.answer.complete(
            const FailureResult(
              ConflictFailure(
                'The chat turn ended before the question was answered.',
              ),
            ),
          );
        }
        _emit(
          ChatEventPayload.questionResolved(
            chatId: chatId,
            questionId: entry.key,
          ),
        );
      }
    }
  }

  void _emit(ChatEventPayload payload) {
    if (!_events.isClosed) {
      _events.add(payload);
    }
  }
}

final class _SpawnFailed implements Exception {
  const new(this.message);

  final String message;
}

final class _LiveSession {
  new({
    required this.process,
    required this.client,
    required this.stderrDone,
    required this.fullPermissions,
    required this.tools,
  });

  final DuplexProcess process;
  final AcpClient client;
  final Completer<void> stderrDone;
  bool fullPermissions;
  bool bypass = false;
  bool hasHiveMcp = false;
  ({List<String> allowed, List<String> denied}) tools;
  StreamSubscription<AcpSessionUpdate>? updatesSub;
  StreamSubscription<String>? stderrSub;
  String? sessionId;
  AcpAgentCapabilities? capabilities;
  List<AcpConfigOption> configOptions = const [];
  bool discardUpdates = false;
  String? lastStderrLine;
  Timer? idleTimer;
  Future<Result<void>>? killing;

  Future<void> close() async {
    await updatesSub?.cancel();
    await stderrSub?.cancel();
  }
}

final class _ActiveTurn {
  new({required this.turn, required this.nextBlockSeq});

  final ChatTurn turn;
  final int Function() nextBlockSeq;
  final Completer<ChatTurn> done = Completer<ChatTurn>();
  final Map<String, ({ChatBlockToolCall block, List<String> locationPaths})>
  toolCalls = {};
  final Set<String> editedFilePaths = <String>{};
  ChatBlock? openTextBlock;
  ChatBlockPlan? planBlock;
  final Map<
    String,
    ({
      ChatEventPermissionRequested event,
      Completer<Map<String, Object?>> reply,
    })
  >
  permissions = {};
  final Map<
    String,
    ({
      ChatEventQuestionRequested event,
      List<Question> questions,
      Completer<Result<String>> answer,
    })
  >
  questions = {};
  bool stopRequested = false;
  Future<void> _queue = Future<void>.value();

  Future<void> enqueue(Future<void> Function() action) => _queue = _queue.then(
    (_) => action(),
    onError: (Object _, StackTrace _) {},
  );
}
