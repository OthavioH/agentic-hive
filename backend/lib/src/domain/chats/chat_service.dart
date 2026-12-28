import 'dart:io';
import 'dart:math' as math;

import 'package:agentic_hive_backend/src/api/result_contract/result_contract_handler.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/agents/agent_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_attachment_storage.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_attachment_validator.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_commands_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_folder_store.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_mention_search.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_message_queue.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_question_requests.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_repository.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_review_comments.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_session_manager.dart';
import 'package:agentic_hive_backend/src/domain/chats/tool_image_files.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_skill_service.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/pauses/human_answer_format.dart';
import 'package:agentic_hive_backend/src/domain/settings/execution_settings_service.dart';
import 'package:agentic_hive_backend/src/domain/subagents/subagent_owner.dart';
import 'package:agentic_hive_backend/src/domain/subagents/subagent_service.dart';
import 'package:agentic_hive_backend/src/domain/workspace/workspace_repository.dart';
import 'package:agentic_hive_backend/src/domain/worktrees/worktree_service.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_backend/src/util/canonical_folder.dart';
import 'package:agentic_hive_backend/src/util/ids.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

/// Domain service for creating, listing, configuring, renaming, and deleting
/// [Chat]s.
final class ChatService {
  /// Creates a chat service.
  new({
    required this._chats,
    required this._folders,
    required this._workspaces,
    required this._worktrees,
    required this._agents,
    required this._harnesses,
    required this._executionSettings,
    required this._sessions,
    required this._agentPrompts,
    this._commands,
    this._mentionSearch,
    this._mcpManagers,
    this._skills,
    this._subagents,
    p.Context? pathContext,
    String Function()? generateId,
    DateTime Function()? now,
  }) : _path = pathContext ?? p.context,
       _generateId = generateId ?? randomId,
       _now = now ?? _utcNow {
    _attachments = ChatAttachmentStorage(
      chats: _chats,
      folders: _folders,
      generateId: _generateId,
      now: _now,
    );
    queue = ChatMessageQueue(
      chats: _chats,
      folders: _folders,
      sessions: _sessions,
      attachments: _attachments,
      checkFolder: requireFolder,
      resolveAgent: _resolveAgent,
      generateId: _generateId,
      now: _now,
    );
  }

  static DateTime _utcNow() => DateTime.now().toUtc();

  final ChatRepository _chats;
  final ChatFolderStore _folders;
  final WorkspaceRepository _workspaces;
  final WorktreeService _worktrees;
  final AgentService _agents;
  final HarnessService _harnesses;
  final ExecutionSettingsService _executionSettings;
  final ChatSessionManager _sessions;
  final AgentPromptResolver _agentPrompts;
  final ChatCommandsService? _commands;
  final ChatMentionSearch? _mentionSearch;
  final HarnessMcpManagerRegistry? _mcpManagers;
  final HarnessSkillService? _skills;
  final SubagentService? _subagents;
  final p.Context _path;
  final String Function() _generateId;
  final DateTime Function() _now;
  late final ChatAttachmentStorage _attachments;

  /// The messages waiting for their turn.
  late final ChatMessageQueue queue;

  /// Lists chats ordered by `lastUsedAt` descending, optionally filtered to
  /// [workspaceId], with `folderMissing` computed from disk.
  Future<Result<List<Chat>>> list({String? workspaceId}) async {
    final res = await _chats.list(workspaceId: workspaceId);
    return res.map(
      (items) => [for (final chat in items) _withFolderStatus(chat)],
    );
  }

  /// Loads chat [id] and its history, with `folderMissing` computed from disk.
  Future<Result<ChatDetail>> get(String id) async {
    final res = await _chats.getDetail(id);
    if (res case FailureResult<ChatDetail>(:final failure)) {
      return FailureResult(failure);
    }
    final detail = res.valueOrNull!;
    final subagents =
        (await _subagents?.listForChat(id))?.valueOrNull ?? const <Subagent>[];
    final subagentPermissions =
        _subagents?.pendingChatPermissions(id) ??
        const <ChatEventPermissionRequested>[];
    return Success(
      detail.copyWith(
        chat: _withFolderStatus(detail.chat),
        pendingRequests: [
          ..._sessions.pendingRequests(id),
          ...subagentPermissions,
          ?restoredChatQuestion(detail),
        ],
        steeringSupported: _sessions.supportsSteering(id),
        backgroundShells: _sessions.backgroundShells(id),
        subagents: subagents,
      ),
    );
  }

  /// Computes the default settings preset for a new chat in [workspaceId] (or
  /// global when null).
  Future<Result<ChatPreset>> preset({String? workspaceId}) async {
    final availableResult = await _availableAcpHarnesses();
    if (availableResult case FailureResult<List<HarnessInfo>>(:final failure)) {
      return FailureResult(failure);
    }
    final available = availableResult.valueOrNull!;
    final availableIds = {for (final h in available) h.id};

    final lastResult = await _chats.mostRecentlyUsed();
    if (lastResult case FailureResult<Chat?>(:final failure)) {
      return FailureResult(failure);
    }
    final last = lastResult.valueOrNull;

    HarnessId? harnessId;
    String? model;
    String? effort;
    if (last != null && availableIds.contains(last.harnessId)) {
      harnessId = last.harnessId;
      model = last.model;
      effort = last.effort;
    } else if (available.isNotEmpty) {
      harnessId = available.first.id;
    }

    String? agentId;
    if (last?.agentId case final candidate?) {
      final agentResult = await _agents.getById(
        candidate,
        scope: _scopeFor(workspaceId),
      );
      if (agentResult.isSuccess) {
        agentId = candidate;
      }
    }

    final fullPermsResult = await _defaultFullPermissions(workspaceId);
    if (fullPermsResult case FailureResult<bool>(:final failure)) {
      return FailureResult(failure);
    }

    return Success(
      ChatPreset(
        harnessId: harnessId,
        model: model,
        effort: effort,
        agentId: agentId,
        fullPermissions: fullPermsResult.valueOrNull!,
      ),
    );
  }

  /// Creates a new chat from [request], resolving defaults from [preset] and
  /// creating the scratch folder or worktree as needed.
  Future<Result<Chat>> create(CreateChatRequest request) async {
    final workspaceId = request.workspaceId;
    if (workspaceId == null && request.target != null) {
      return const FailureResult(
        ValidationFailure('A target cannot be specified without a workspace.'),
      );
    }

    final availableResult = await _availableAcpHarnesses();
    if (availableResult case FailureResult<List<HarnessInfo>>(:final failure)) {
      return FailureResult(failure);
    }
    final available = availableResult.valueOrNull!;
    final availableIds = {for (final h in available) h.id};

    final presetResult = await preset(workspaceId: workspaceId);
    if (presetResult case FailureResult<ChatPreset>(:final failure)) {
      return FailureResult(failure);
    }
    final defaults = presetResult.valueOrNull!;

    final harnessId = request.harnessId ?? defaults.harnessId;
    if (harnessId == null) {
      return const FailureResult(
        ValidationFailure(
          'No harness with a working ACP harness adapter is available.',
        ),
      );
    }
    if (!availableIds.contains(harnessId)) {
      return FailureResult(
        ValidationFailure(
          'Harness "${harnessId.displayName}" does not have a working ACP '
          'harness adapter.',
        ),
      );
    }

    final sameHarnessAsPreset = harnessId == defaults.harnessId;
    // shortcut: model/effort stored unvalidated; validated when the session starts in #501/#505
    final model =
        request.model ?? (sameHarnessAsPreset ? defaults.model : null);
    final effort =
        request.effort ?? (sameHarnessAsPreset ? defaults.effort : null);
    final agentId = request.agentId ?? defaults.agentId;
    final fullPermissions = request.fullPermissions ?? defaults.fullPermissions;

    if (agentId != null) {
      final agentCheck = await _validateAgent(
        agentId,
        scope: _scopeFor(workspaceId),
      );
      if (agentCheck case FailureResult<void>(:final failure)) {
        return FailureResult(failure);
      }
    }

    final id = _generateId();
    final ChatTargetKind targetKind;
    final String targetPath;
    final String? worktreeId;
    var createdScratch = false;

    if (workspaceId == null) {
      final scratchResult = await _folders.createScratch(id);
      if (scratchResult case FailureResult<String>(:final failure)) {
        return FailureResult(failure);
      }
      targetKind = ChatTargetKind.scratch;
      targetPath = scratchResult.valueOrNull!;
      worktreeId = null;
      createdScratch = true;
    } else {
      final wsResult = await _workspaces.getById(workspaceId);
      if (wsResult case FailureResult<Workspace>(:final failure)) {
        return FailureResult(failure);
      }
      final workspace = wsResult.valueOrNull!;
      final resolved = await _resolveWorkspaceTarget(
        workspace,
        id,
        request.target ?? const RunTarget.primary(),
      );
      if (resolved case FailureResult<
        ({ChatTargetKind kind, String path, String? worktreeId})
      >(
        :final failure,
      )) {
        return FailureResult(failure);
      }
      final target = resolved.valueOrNull!;
      targetKind = target.kind;
      targetPath = target.path;
      worktreeId = target.worktreeId;
    }

    final now = _now();
    final chat = Chat(
      id: id,
      title: '',
      workspaceId: workspaceId,
      targetKind: targetKind,
      targetPath: targetPath,
      worktreeId: worktreeId,
      harnessId: harnessId,
      model: model,
      effort: effort,
      agentId: agentId,
      fullPermissions: fullPermissions,
      createdAt: now,
      updatedAt: now,
      lastUsedAt: now,
    );

    final created = await _chats.create(chat);
    if (created.isFailure && createdScratch) {
      await _folders.deleteChatBestEffort(id);
    }
    return created;
  }

  /// Renames chat [id]; updates `updatedAt` only and works even if the folder
  /// is missing.
  Future<Result<Chat>> rename(String id, RenameChatRequest request) async {
    final title = request.title.trim();
    if (title.isEmpty) {
      return const FailureResult(
        ValidationFailure('Field "title" must not be blank.'),
      );
    }
    final res = await _chats.rename(id, title: title, updatedAt: _now());
    return res.map(_withFolderStatus);
  }

  /// Replaces the harness, model, effort, agent, and permission settings of
  /// chat [id].
  Future<Result<Chat>> updateSettings(
    String id,
    UpdateChatSettingsRequest request,
  ) async {
    final existingResult = await _chats.getById(id);
    if (existingResult case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    final existing = existingResult.valueOrNull!;

    final folderCheck = requireFolder(existing);
    if (folderCheck case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }

    final onlyFullPermissions =
        request.harnessId == existing.harnessId &&
        request.model == existing.model &&
        request.effort == existing.effort &&
        request.agentId == existing.agentId;
    if (onlyFullPermissions) {
      final updated = await _chats.updateSettings(
        id,
        harnessId: request.harnessId,
        model: request.model,
        effort: request.effort,
        agentId: request.agentId,
        fullPermissions: request.fullPermissions,
        now: _now(),
      );
      if (updated case FailureResult<Chat>(:final failure)) {
        return FailureResult(failure);
      }
      _sessions.setFullPermissions(id, request.fullPermissions);
      return Success(_withFolderStatus(updated.valueOrNull!));
    }

    final activeResult = await _chats.hasActiveTurn(id);
    if (activeResult case FailureResult<bool>(:final failure)) {
      return FailureResult(failure);
    }
    if (activeResult.valueOrNull! || _sessions.isTurnActive(id)) {
      return const FailureResult(
        ConflictFailure('Cannot change chat settings while a turn is running.'),
      );
    }

    final availableResult = await _availableAcpHarnesses();
    if (availableResult case FailureResult<List<HarnessInfo>>(:final failure)) {
      return FailureResult(failure);
    }
    final availableIds = {for (final h in availableResult.valueOrNull!) h.id};
    if (!availableIds.contains(request.harnessId)) {
      return FailureResult(
        ValidationFailure(
          'Harness "${request.harnessId.displayName}" does not have a working '
          'ACP harness adapter.',
        ),
      );
    }

    if (request.agentId case final agentId?) {
      final agentCheck = await _validateAgent(
        agentId,
        scope: _scopeFor(existing.workspaceId),
      );
      if (agentCheck case FailureResult<void>(:final failure)) {
        return FailureResult(failure);
      }
    }

    final switching =
        request.harnessId != existing.harnessId ||
        request.agentId != existing.agentId;
    if (switching) {
      final ended = await _sessions.endSession(id);
      if (ended case FailureResult<void>(:final failure)) {
        return FailureResult(failure);
      }
    }

    // shortcut: model/effort stored unvalidated; validated when the session starts in #501/#505
    final updated = await _chats.updateSettings(
      id,
      harnessId: request.harnessId,
      model: request.model,
      effort: request.effort,
      agentId: request.agentId,
      fullPermissions: request.fullPermissions,
      now: _now(),
    );
    if (updated case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    final updatedChat = updated.valueOrNull!;
    _sessions.setFullPermissions(id, request.fullPermissions);
    var resultChat = updatedChat;

    if (switching) {
      final clearedExt = await _chats.setExternalSessionId(id, null);
      if (clearedExt case FailureResult<void>(:final failure)) {
        return FailureResult(failure);
      }
      final clearedUsage = await _sessions.clearContextUsage(id);
      if (clearedUsage case FailureResult<void>(:final failure)) {
        return FailureResult(failure);
      }
      resultChat = updatedChat.copyWith(contextUsage: null);
      if (request.harnessId != existing.harnessId) {
        final dividerRes = await _sessions.addDivider(
          id,
          ChatDividerKind.harnessChanged,
          label: request.harnessId.displayName,
        );
        if (dividerRes case FailureResult<void>(:final failure)) {
          return FailureResult(failure);
        }
      } else {
        final String? label;
        if (request.agentId case final newAgentId?) {
          final agentRes = await _agents.getById(
            newAgentId,
            scope: _scopeFor(existing.workspaceId),
          );
          label = agentRes.valueOrNull?.name ?? newAgentId;
        } else {
          label = null;
        }
        final dividerRes = await _sessions.addDivider(
          id,
          ChatDividerKind.agentChanged,
          label: label,
        );
        if (dividerRes case FailureResult<void>(:final failure)) {
          return FailureResult(failure);
        }
      }
    } else {
      final modelChanged = request.model != existing.model;
      final effortChanged = request.effort != existing.effort;
      if (modelChanged || effortChanged) {
        final clearedToDefault =
            (modelChanged && (request.model?.trim().isEmpty ?? true)) ||
            (effortChanged && (request.effort?.trim().isEmpty ?? true));
        if (clearedToDefault) {
          // shortcut: adapter may keep old model across resume; upgrade when
          // adapters expose an unset.
          await _sessions.endSession(id);
        } else {
          await _sessions.applyModelAndEffort(updatedChat);
        }
      }
    }

    return Success(_withFolderStatus(resultChat));
  }

  /// Sends a user message to chat [id], starting a new turn.
  ///
  /// [answeredQuestionId] is the question left by a restart that the message
  /// answers.
  Future<Result<ChatTurn>> sendMessage(
    String id,
    SendChatMessageRequest request, {
    String? answeredQuestionId,
  }) async {
    final preparedResult = prepareChatMessage(request);
    if (preparedResult case FailureResult<List<PreparedChatAttachment>>(
      :final failure,
    )) {
      return FailureResult(failure);
    }
    final prepared = preparedResult.valueOrNull!;

    final existingResult = await _chats.getById(id);
    if (existingResult case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    final chat = existingResult.valueOrNull!;

    final folderCheck = requireFolder(chat);
    if (folderCheck case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }

    final activeResult = await _chats.hasActiveTurn(id);
    if (activeResult case FailureResult<bool>(:final failure)) {
      return FailureResult(failure);
    }
    if (activeResult.valueOrNull!) {
      return const FailureResult(
        ConflictFailure('A turn is already running in this chat.'),
      );
    }

    final agentResult = await _resolveAgent(chat);
    if (agentResult case FailureResult<ResolvedAgent?>(:final failure)) {
      return FailureResult(failure);
    }

    final storedResult = await _attachments.store(id, prepared);
    if (storedResult case FailureResult<StoredChatAttachments>(
      :final failure,
    )) {
      return FailureResult(failure);
    }
    final stored = storedResult.valueOrNull!;

    final commentsResult = await resolveReviewComments(
      _chats,
      id,
      request.reviewCommentIds,
    );
    if (commentsResult case FailureResult<List<ChatReviewComment>>(
      :final failure,
    )) {
      await stored.discard();
      return FailureResult(failure);
    }

    final sent = await _sessions.send(
      chat,
      request.text,
      agent: agentResult.valueOrNull,
      attachments: stored.files,
      newAttachmentRows: stored.rows,
      answeredQuestionId: answeredQuestionId,
      reviewComments: commentsResult.valueOrNull!,
    );
    if (sent.isFailure) await stored.discard();
    return sent;
  }

  /// Steers the running turn in chat [id] with [request].
  ///
  /// When no turn is running, the turn ended before the steer arrived, or the
  /// harness does not support steering, the message is queued instead (and
  /// starts a new turn if the chat is idle and not paused) so it is never lost.
  Future<Result<ChatSteerResult>> steer(
    String id,
    SendChatMessageRequest request,
  ) async {
    final preparedResult = prepareChatMessage(request);
    if (preparedResult case FailureResult<List<PreparedChatAttachment>>(
      :final failure,
    )) {
      return FailureResult(failure);
    }
    final prepared = preparedResult.valueOrNull!;

    final existingResult = await _chats.getById(id);
    if (existingResult case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    final chat = existingResult.valueOrNull!;

    final folderCheck = requireFolder(chat);
    if (folderCheck case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }

    if (_sessions.supportsSteering(id) && _sessions.isTurnActive(id)) {
      final storedResult = await _attachments.store(id, prepared);
      if (storedResult case FailureResult<StoredChatAttachments>(
        :final failure,
      )) {
        return FailureResult(failure);
      }
      final stored = storedResult.valueOrNull!;

      final commentsResult = await resolveReviewComments(
        _chats,
        id,
        request.reviewCommentIds,
      );
      if (commentsResult case FailureResult<List<ChatReviewComment>>(
        :final failure,
      )) {
        await stored.discard();
        return FailureResult(failure);
      }

      final steered = await _sessions.steer(
        chat,
        request.text,
        reviewComments: commentsResult.valueOrNull!,
        attachments: stored.files,
        newAttachmentRows: stored.rows,
      );
      switch (steered) {
        case FailureResult<({ChatBlockUserMessage block, ChatQueue? queue})?>(
          :final failure,
        ):
          await stored.discard();
          return FailureResult(failure);
        case Success<({ChatBlockUserMessage block, ChatQueue? queue})?>(
          value: final injected?,
        ):
          return Success(
            ChatSteerResult(
              outcome: ChatSteerOutcome.steered,
              block: injected.block,
            ),
          );
        case Success<({ChatBlockUserMessage block, ChatQueue? queue})?>(
          value: null,
        ):
          await stored.discard();
      }
    }

    final queued = await queue.add(id, request);
    return queued.map(
      (q) => ChatSteerResult(outcome: ChatSteerOutcome.queued, queue: q),
    );
  }

  /// Adds an unsent review comment to chat [id].
  Future<Result<ChatReviewComment>> addReviewComment(
    String id,
    CreateChatReviewCommentRequest request,
  ) async {
    if (validateReviewCommentRequest(request) case final problem?) {
      return FailureResult(ValidationFailure(problem));
    }
    final added = await _chats.addReviewComment(
      id,
      ChatReviewComment(
        id: _generateId(),
        path: request.path.replaceAll(r'\', '/'),
        body: request.body.trim(),
        createdAt: _now(),
        startLine: request.startLine,
        endLine: request.endLine == request.startLine ? null : request.endLine,
        side: request.side,
        quotedCode: request.quotedCode,
      ),
    );
    if (added.isSuccess) await _sessions.emitReviewComments(id);
    return added;
  }

  /// Replaces the text of unsent review comment [commentId] of chat [id].
  Future<Result<ChatReviewComment>> updateReviewComment(
    String id,
    String commentId,
    UpdateChatReviewCommentRequest request,
  ) async {
    if (request.body.trim().isEmpty) {
      return const FailureResult(
        ValidationFailure('A review comment needs text.'),
      );
    }
    final updated = await _chats.updateReviewComment(
      id,
      commentId,
      request.body.trim(),
    );
    if (updated.isSuccess) await _sessions.emitReviewComments(id);
    return updated;
  }

  /// Deletes unsent review comment [commentId] of chat [id].
  Future<Result<void>> deleteReviewComment(String id, String commentId) async {
    final deleted = await _chats.deleteReviewComment(id, commentId);
    if (deleted.isSuccess) await _sessions.emitReviewComments(id);
    return deleted;
  }

  /// Stops the active turn in chat [id] and all of its running subagents.
  Future<Result<ChatTurn>> stop(String id) async {
    final existingResult = await _chats.getById(id);
    if (existingResult case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    await _subagents?.stopAllForOwner(
      ChatSubagentOwner(id),
      reason: 'Stopped because the main chat turn was stopped.',
    );
    return await _sessions.stop(id);
  }

  /// Delivers a parallel subagent outcome or message to chat [id]: steers the
  /// running turn when supported, otherwise queues it for the next turn so it
  /// is never lost (ADR 0052).
  Future<void> deliverSubagentMessage(String id, String message) async {
    final chatResult = await _chats.getById(id);
    if (chatResult case FailureResult<Chat>()) return;
    final chat = chatResult.valueOrNull!;
    if (_sessions.isTurnActive(id) && _sessions.supportsSteering(id)) {
      final steered = await _sessions.steer(chat, message);
      if (steered case Success(value: != null)) {
        return;
      }
    }
    await queue.add(id, SendChatMessageRequest(text: message));
  }

  /// Stops a running background shell [shellId] in chat [id].
  Future<Result<ChatBackgroundShell>> stopBackgroundShell(
    String id,
    String shellId,
  ) async {
    final existingResult = await _chats.getById(id);
    if (existingResult case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    return await _sessions.stopBackgroundShell(id, shellId);
  }

  /// Retries the failed turn [turnId] in chat [id] with the same user message,
  /// which is not added to the history again.
  ///
  /// Only the last turn can be retried, so a repeated or late request is
  /// rejected with [ConflictFailure].
  Future<Result<ChatTurn>> retry(String id, String turnId) async {
    final detailResult = await _chats.getDetail(id);
    if (detailResult case FailureResult<ChatDetail>(:final failure)) {
      return FailureResult(failure);
    }
    final detail = detailResult.valueOrNull!;

    final folderCheck = requireFolder(detail.chat);
    if (folderCheck case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }

    final activeResult = await _chats.hasActiveTurn(id);
    if (activeResult case FailureResult<bool>(:final failure)) {
      return FailureResult(failure);
    }
    if (activeResult.valueOrNull!) {
      return const FailureResult(
        ConflictFailure('A turn is already running in this chat.'),
      );
    }

    final last = detail.turns.lastOrNull;
    if (last == null ||
        last.id != turnId ||
        last.status != ChatTurnStatus.failed) {
      return const FailureResult(
        ConflictFailure('Only the last failed turn can be retried.'),
      );
    }

    // A turn that was itself a retry has no message of its own.
    final messages = detail.blocks.whereType<ChatBlockUserMessage>();
    final message = messages
        .where((m) => m.turnId == messages.last.turnId)
        .firstOrNull;
    if (message == null) {
      return const FailureResult(
        ConflictFailure('No user message found to retry.'),
      );
    }

    final agentResult = await _resolveAgent(detail.chat);
    if (agentResult case FailureResult<ResolvedAgent?>(:final failure)) {
      return FailureResult(failure);
    }

    final files = await _attachments.find(id, message.attachmentIds);
    if (files case FailureResult<List<(ChatAttachment, String)>>(
      :final failure,
    )) {
      return FailureResult(failure);
    }

    return await _sessions.send(
      detail.chat,
      message.text,
      agent: agentResult.valueOrNull,
      attachments: files.valueOrNull!,
      retryOf: (turnId: turnId, message: message),
    );
  }

  /// Answers a pending permission request [requestId] in chat [id].
  Future<Result<void>> answerPermission(
    String id,
    String requestId,
    AnswerChatPermissionRequest request,
  ) async {
    final existing = await _chats.getById(id);
    if (existing case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    final subagentHandled = _subagents?.tryAnswerChatPermission(
      id,
      requestId,
      request.optionId,
    );
    if (subagentHandled != null) return subagentHandled;
    return _sessions.answerPermission(id, requestId, request.optionId);
  }

  /// Answers a pending question [questionId] in chat [id].
  ///
  /// The agent that asked a question left by a restart is gone, so that answer
  /// starts a new turn with the question and the answer.
  Future<Result<void>> answerQuestion(
    String id,
    String questionId,
    AnswerChatQuestionRequest request,
  ) async {
    final detailResult = await _chats.getDetail(id);
    if (detailResult case FailureResult<ChatDetail>(:final failure)) {
      return FailureResult(failure);
    }
    final restored = restoredChatQuestion(detailResult.valueOrNull!);
    if (restored == null || restored.questionId != questionId) {
      return await _sessions.answerQuestion(id, questionId, request.answers);
    }
    final valid = validateChatAnswers(restored.questions, request.answers);
    if (valid.isFailure) return valid;
    final sent = await sendMessage(
      id,
      SendChatMessageRequest(
        text: formatHumanAnswer(
          questions: restored.questions,
          answers: request.answers,
        ),
      ),
      answeredQuestionId: questionId,
    );
    return sent.map((_) {});
  }

  /// Submits or dismisses a pending form [formId] in chat [id].
  Future<Result<void>> answerForm(
    String id,
    String formId,
    AnswerChatFormRequest request,
  ) async {
    final existing = await _chats.getById(id);
    if (existing case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    return await _sessions.answerForm(id, formId, request);
  }

  /// Handles `ask_human` from chat-scoped `hive-mcp` for chat [id].
  Future<Result<String>> askHuman(String id, JsonMap body) async {
    final parsed = parseAskHumanQuestions(body);
    if (parsed.error != null) {
      return FailureResult(ValidationFailure(parsed.error!));
    }
    final existing = await _chats.getById(id);
    if (existing case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    return await _sessions.askHuman(id, parsed.questions!);
  }

  /// Resolves the attachment metadata and on-disk file path for
  /// [attachmentId] in chat [chatId].
  Future<Result<({ChatAttachment attachment, String path})>> attachmentFile(
    String chatId,
    String attachmentId,
  ) async {
    final chatResult = await _chats.getById(chatId);
    if (chatResult case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    final filesResult = await _chats.listAttachmentFiles(chatId);
    if (filesResult case FailureResult<List<(ChatAttachment, String)>>(
      :final failure,
    )) {
      return FailureResult(failure);
    }
    final match = filesResult.valueOrNull!
        .where((entry) => entry.$1.id == attachmentId)
        .firstOrNull;
    if (match == null) {
      return FailureResult(
        NotFoundFailure(
          'Attachment "$attachmentId" not found in chat "$chatId".',
        ),
      );
    }
    final (att, storedName) = match;
    final path = p.join(_folders.attachmentsDir(chatId), storedName);
    if (!File(path).existsSync()) {
      return FailureResult(
        NotFoundFailure('Attachment "$attachmentId" file is missing on disk.'),
      );
    }
    return Success((attachment: att, path: path));
  }

  /// Resolves and validates an image belonging to tool call block [blockId] in
  /// chat [chatId].
  ///
  /// Only serves images recorded on that chat's persisted tool call blocks:
  /// inline tool-result images from `<chatsDir>/<chatId>/tool_images/`, or
  /// image files whose symlink-resolved real path is strictly inside the chat's
  /// target folder.
  Future<Result<ServedToolImage>> toolCallImage(
    String chatId,
    String blockId,
    String imageId,
  ) async {
    final detailResult = await _chats.getDetail(chatId);
    if (detailResult case FailureResult<ChatDetail>(:final failure)) {
      return FailureResult(failure);
    }
    final detail = detailResult.valueOrNull!;
    final block = detail.blocks
        .whereType<ChatBlockToolCall>()
        .where((b) => b.id == blockId)
        .firstOrNull;
    if (block == null) {
      return const FailureResult(NotFoundFailure('Tool image not found.'));
    }
    final image = block.images.where((img) => img.id == imageId).firstOrNull;
    if (image == null) {
      return const FailureResult(NotFoundFailure('Tool image not found.'));
    }
    if (image.path case final filePath?) {
      return await readValidatedToolImageFile(
        filePath,
        allowedRoot: detail.chat.targetPath,
        pathContext: _path,
      );
    }
    return await readStoredInlineToolImage(
      _folders.toolImagesDir(chatId),
      image.id,
      pathContext: _path,
    );
  }

  /// Best-effort startup sweep that deletes `<chatsDir>/<id>` folders for
  /// chats no longer present in the database. Never throws.
  Future<void> sweepOrphanFolders() async {
    final log = Logger('chats');
    try {
      final idsResult = await _folders.listChatIds();
      if (idsResult case FailureResult<List<String>>(:final failure)) {
        log.warning(
          LogEvent(
            'chats.orphan_sweep_list_failed',
            fields: {'error': failure.message},
          ),
        );
        return;
      }
      for (final id in idsResult.valueOrNull!) {
        final chatResult = await _chats.getById(id);
        switch (chatResult) {
          case Success<Chat>():
            continue;
          case FailureResult<Chat>(failure: NotFoundFailure()):
            await _folders.deleteChatBestEffort(id);
          case FailureResult<Chat>(:final failure):
            log.warning(
              LogEvent(
                'chats.orphan_sweep_check_failed',
                fields: {'chatId': id, 'error': failure.message},
              ),
            );
        }
      }
    } on Object catch (error) {
      log.warning(
        LogEvent('chats.orphan_sweep_failed', fields: {'error': '$error'}),
      );
    }
  }

  Future<Result<ResolvedAgent?>> _resolveAgent(Chat chat) async {
    final agentId = chat.agentId;
    if (agentId == null) return const Success(null);
    String? workspaceRoot;
    if (chat.workspaceId case final wsId?) {
      final wsResult = await _workspaces.getById(wsId);
      if (wsResult case FailureResult<Workspace>(:final failure)) {
        return FailureResult(failure);
      }
      workspaceRoot = wsResult.valueOrNull!.rootPath;
    }
    final resolved = await _agentPrompts.resolveAgent(
      agentId,
      workspaceRoot: workspaceRoot,
    );
    return resolved.map((agent) => agent);
  }

  /// Returns available slash commands for chat [id], using the live session
  /// first, then the cache, then a short-lived probe when the chat is idle.
  Future<Result<ChatCommandsResponse>> listCommands(String id) async {
    final existingResult = await _chats.getById(id);
    if (existingResult case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    final chat = _withFolderStatus(existingResult.valueOrNull!);
    final commands = _commands;
    final liveHarness = _sessions.liveHarnessCommands(id);
    if (liveHarness != null) {
      final merged = commands == null
          ? (_sessions.liveCommands(id) ?? liveHarness)
          : commands.merge(
              liveHarness,
              harnessId: chat.harnessId,
              workingDirectory: chat.folderMissing ? null : chat.targetPath,
            );
      return Success(ChatCommandsResponse(commands: merged));
    }
    if (commands == null) {
      return const Success(ChatCommandsResponse(commands: []));
    }
    if (chat.folderMissing) {
      return Success(
        ChatCommandsResponse(
          commands:
              commands.cachedHarnessCommands(chat.harnessId, chat.targetPath) ??
              const [],
        ),
      );
    }
    if (_sessions.isLive(id)) {
      final cachedRaw =
          commands.cachedHarnessCommands(chat.harnessId, chat.targetPath) ??
          const [];
      return Success(
        ChatCommandsResponse(
          commands: commands.merge(
            cachedRaw,
            harnessId: chat.harnessId,
            workingDirectory: chat.targetPath,
          ),
        ),
      );
    }
    final fetched = await commands.read(
      harnessId: chat.harnessId,
      workingDirectory: chat.targetPath,
    );
    return Success(ChatCommandsResponse(commands: fetched));
  }

  /// Returns available slash commands for [harnessId] in [workspaceId] (or
  /// global scope when null) before a chat is created.
  Future<Result<ChatCommandsResponse>> listHarnessCommands({
    required HarnessId harnessId,
    String? workspaceId,
  }) async {
    String? workingDirectory;
    if (workspaceId != null) {
      final wsResult = await _workspaces.getById(workspaceId);
      if (wsResult case FailureResult<Workspace>(:final failure)) {
        return FailureResult(failure);
      }
      workingDirectory = wsResult.valueOrNull!.rootPath;
    }
    final commands = _commands;
    if (commands == null) {
      return const Success(ChatCommandsResponse(commands: []));
    }
    final fetched = await commands.read(
      harnessId: harnessId,
      workingDirectory: workingDirectory,
    );
    return Success(ChatCommandsResponse(commands: fetched));
  }

  /// Searches `@` mention candidates for chat [id].
  ///
  /// For a chat with a workspace or worktree, searches files and folders inside
  /// `chat.targetPath` excluding git-ignored paths and never leaving that
  /// folder. For a chat without a workspace (`workspaceId == null`), returns
  /// only that chat's persisted attachments.
  Future<Result<ChatMentionsResponse>> searchMentions(
    String id, {
    String query = '',
    int limit = ChatMentionSearch.defaultLimit,
  }) async {
    final existingResult = await _chats.getById(id);
    if (existingResult case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    final chat = existingResult.valueOrNull!;
    final cappedLimit = limit.clamp(1, ChatMentionSearch.maxLimit);

    if (chat.workspaceId == null) {
      return await _searchChatAttachments(id, query: query, limit: cappedLimit);
    }

    final folderCheck = requireFolder(chat);
    if (folderCheck case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    final mentionSearch = _mentionSearch;
    if (mentionSearch == null) {
      return const Success(
        ChatMentionsResponse(items: <ChatMentionCandidate>[]),
      );
    }
    return await mentionSearch.searchFolder(
      chat.targetPath,
      query: query,
      limit: cappedLimit,
    );
  }

  /// Searches `@` mention candidates for a New Chat draft before a chat exists.
  ///
  /// Without a workspace, returns an empty list (there are no persisted chat
  /// attachments yet). With a workspace (and optional [worktreeId]), searches
  /// that folder.
  Future<Result<ChatMentionsResponse>> searchWorkspaceMentions({
    String? workspaceId,
    String? worktreeId,
    String query = '',
    int limit = ChatMentionSearch.defaultLimit,
  }) async {
    if (workspaceId == null) {
      return const Success(
        ChatMentionsResponse(items: <ChatMentionCandidate>[]),
      );
    }
    final wsResult = await _workspaces.getById(workspaceId);
    if (wsResult case FailureResult<Workspace>(:final failure)) {
      return FailureResult(failure);
    }
    final workspace = wsResult.valueOrNull!;
    var folderPath = workspace.rootPath;
    if (worktreeId != null && worktreeId.isNotEmpty && workspace.isGit) {
      final found = await _worktrees.find(workspace, worktreeId);
      if (found case FailureResult<Worktree?>(:final failure)) {
        return FailureResult(failure);
      }
      final worktree = found.valueOrNull;
      if (worktree == null) {
        return FailureResult(
          NotFoundFailure('Worktree "$worktreeId" not found.'),
        );
      }
      folderPath = worktree.path;
    }
    final mentionSearch = _mentionSearch;
    if (mentionSearch == null) {
      return const Success(
        ChatMentionsResponse(items: <ChatMentionCandidate>[]),
      );
    }
    return await mentionSearch.searchFolder(
      folderPath,
      query: query,
      limit: limit.clamp(1, ChatMentionSearch.maxLimit),
    );
  }

  Future<Result<ChatMentionsResponse>> _searchChatAttachments(
    String chatId, {
    required String query,
    required int limit,
  }) async {
    final filesResult = await _chats.listAttachmentFiles(chatId);
    if (filesResult case FailureResult<List<(ChatAttachment, String)>>(
      :final failure,
    )) {
      return FailureResult(failure);
    }
    final attDir = _folders.attachmentsDir(chatId);
    if (!Directory(attDir).existsSync()) {
      return const Success(
        ChatMentionsResponse(items: <ChatMentionCandidate>[]),
      );
    }
    final canonicalAttDir = canonicalFolder(attDir, _path);
    final normalizedQuery = query.trim().toLowerCase();

    final scored = <({int score, ChatMentionCandidate candidate})>[];
    for (final (att, storedName) in filesResult.valueOrNull!) {
      final fullPath = _path.join(attDir, storedName);
      final String resolved;
      try {
        resolved = File(fullPath).resolveSymbolicLinksSync();
      } on FileSystemException {
        continue;
      }
      if (FileSystemEntity.typeSync(resolved, followLinks: false) !=
          FileSystemEntityType.file) {
        continue;
      }
      if (!_path.isWithin(canonicalAttDir, _path.canonicalize(resolved))) {
        continue;
      }
      final score = scoreMentionMatch(
        haystack: att.fileName,
        label: att.fileName,
        query: normalizedQuery,
      );
      if (score == null) continue;
      scored.add((
        score: score,
        candidate: ChatMentionCandidate(
          path: resolved,
          label: att.fileName,
          kind: ChatMentionKind.attachment,
        ),
      ));
    }

    scored.sort((a, b) {
      final byScore = a.score.compareTo(b.score);
      if (byScore != 0) return byScore;
      return a.candidate.label.toLowerCase().compareTo(
        b.candidate.label.toLowerCase(),
      );
    });

    final truncated = scored.length > limit;
    final items = <ChatMentionCandidate>[
      for (final item in scored.take(limit)) item.candidate,
    ];
    return Success(ChatMentionsResponse(items: items, truncated: truncated));
  }

  /// Lists MCP servers configured in chat [id]'s harness for its target
  /// folder (ADR 0047).
  Future<Result<HarnessMcpServersResponse>> listMcpServers(String id) async {
    final existingResult = await _chats.getById(id);
    if (existingResult case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    final chat = existingResult.valueOrNull!;
    final manager = _mcpManagers?[chat.harnessId];
    if (manager == null) {
      return Success(
        HarnessMcpServersResponse(
          harnessId: chat.harnessId,
          defaultReach: McpServerReach.allFolders,
          supported: false,
          servers: const <McpServerInfo>[],
          message:
              'MCP server management is not supported for '
              '${chat.harnessId.displayName}.',
        ),
      );
    }
    final executablePath = await _resolveHarnessExecutable(chat.harnessId);
    return await manager.listServers(
      executablePath: executablePath,
      folderPath: chat.targetPath,
    );
  }

  /// Enables or disables [serverName] in chat [id]'s harness configuration,
  /// ends the idle session so the change applies by the next message without
  /// losing the conversation, and returns the refreshed server list.
  Future<Result<HarnessMcpServersResponse>> setMcpServerEnabled(
    String id,
    String serverName,
    SetMcpServerEnabledRequest request,
  ) async {
    final validName = validateMcpServerName(serverName);
    if (validName case FailureResult<String>(:final failure)) {
      return FailureResult(failure);
    }
    final existingResult = await _chats.getById(id);
    if (existingResult case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    final chat = existingResult.valueOrNull!;

    final folderCheck = requireFolder(chat);
    if (folderCheck case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }

    final activeResult = await _chats.hasActiveTurn(id);
    if (activeResult case FailureResult<bool>(:final failure)) {
      return FailureResult(failure);
    }
    if (activeResult.valueOrNull! || _sessions.isTurnActive(id)) {
      return const FailureResult(
        ConflictFailure('Cannot change MCP servers while a turn is running.'),
      );
    }

    final manager = _mcpManagers?[chat.harnessId];
    if (manager == null) {
      return FailureResult(
        ConflictFailure(
          'MCP server management is not supported for '
          '${chat.harnessId.displayName}.',
        ),
      );
    }

    final executablePath = await _resolveHarnessExecutable(chat.harnessId);
    final toggled = await manager.setServerEnabled(
      executablePath: executablePath,
      folderPath: chat.targetPath,
      serverName: serverName,
      enabled: request.enabled,
    );
    if (toggled case FailureResult<void>(:final failure)) {
      return FailureResult(failure);
    }

    Logger('chats').info(
      LogEvent(
        'chat.mcp.toggled',
        fields: <String, Object?>{
          'chatId': id,
          'harnessId': chat.harnessId.wireName,
          'server': serverName,
          'enabled': request.enabled,
          'reach': manager.defaultReach.name,
        },
      ),
    );

    final ended = await _sessions.endSession(id);
    if (ended case FailureResult<void>(:final failure)) {
      return FailureResult(failure);
    }

    return await manager.listServers(
      executablePath: executablePath,
      folderPath: chat.targetPath,
    );
  }

  static const Failure _skillsUnavailable = ConflictFailure(
    'Skills are not available.',
  );

  /// Lists the skills chat [id]'s harness has for its folder (ADR 0047).
  Future<Result<HarnessSkillsResponse>> listSkills(String id) async {
    final skills = _skills;
    if (skills == null) return const FailureResult(_skillsUnavailable);
    return switch (await _chats.getById(id)) {
      FailureResult<Chat>(:final failure) => FailureResult(failure),
      Success<Chat>(value: final chat) => await skills.list(
        chat.harnessId,
        folderPath: chat.targetPath,
      ),
    };
  }

  /// Switches the skill [skillId] in chat [id]'s harness configuration. The
  /// idle session ends so that the next message resumes it with the change.
  Future<Result<HarnessSkillsResponse>> setSkillEnabled(
    String id,
    String skillId,
    SetSkillEnabledRequest request,
  ) async {
    final skills = _skills;
    if (skills == null) return const FailureResult(_skillsUnavailable);
    final chatResult = (await _chats.getById(id)).flatMap(requireFolder);
    if (chatResult case FailureResult<Chat>(:final failure)) {
      return FailureResult(failure);
    }
    final chat = chatResult.valueOrNull!;
    final activeResult = await _chats.hasActiveTurn(id);
    if (activeResult case FailureResult<bool>(:final failure)) {
      return FailureResult(failure);
    }
    if (activeResult.valueOrNull! || _sessions.isTurnActive(id)) {
      return const FailureResult(
        ConflictFailure('Cannot change skills while a turn is running.'),
      );
    }
    final updated = await skills.setEnabled(
      chat.harnessId,
      skillId,
      enabled: request.enabled,
      folderPath: chat.targetPath,
    );
    if (updated.isSuccess) {
      final ended = await _sessions.endSession(id);
      if (ended case FailureResult<void>(:final failure)) {
        return FailureResult(failure);
      }
    }
    return updated;
  }

  /// Opens the folder or the `SKILL.md` of the skill [skillId] of chat [id].
  Future<Result<void>> openSkill(
    String id,
    String skillId,
    OpenSkillRequest request,
  ) async {
    final skills = _skills;
    if (skills == null) return const FailureResult(_skillsUnavailable);
    return switch (await _chats.getById(id)) {
      FailureResult<Chat>(:final failure) => FailureResult(failure),
      Success<Chat>(value: final chat) => await skills.open(
        chat.harnessId,
        skillId,
        request.target,
        folderPath: chat.targetPath,
      ),
    };
  }

  Future<String?> _resolveHarnessExecutable(HarnessId harnessId) async {
    final cached = _harnesses.cachedInfo(harnessId);
    if (cached != null) return cached.executablePath;
    final listed = await _harnesses.listHarnesses();
    if (listed case Success<List<HarnessInfo>>(:final value)) {
      for (final info in value) {
        if (info.id == harnessId) return info.executablePath;
      }
    }
    return null;
  }

  /// Deletes chat [id] and its backend-managed folder, leaving any workspace
  /// checkout or git worktree untouched.
  Future<Result<void>> delete(String id) async {
    await _subagents?.stopAllForOwner(
      ChatSubagentOwner(id),
      reason: 'Stopped because the chat was deleted.',
    );
    final ended = await _sessions.end(id);
    if (ended case FailureResult<void>(:final failure)) {
      return FailureResult(failure);
    }
    final deleted = await _chats.delete(id);
    if (deleted.isSuccess) {
      // A turn may have started just before the delete.
      final late = await _sessions.end(id);
      if (late case FailureResult<void>(:final failure)) {
        return FailureResult(failure);
      }
      await _folders.deleteChatBestEffort(id);
    }
    return deleted;
  }

  /// Marks any `running` or `waiting` turns from a previous backend process as
  /// `interrupted` and pauses the queues it left.
  Future<Result<int>> markInterruptedTurns() =>
      _chats.markActiveTurnsInterrupted(now: _now());

  /// Verifies that [chat]'s target folder exists on disk, returning
  /// [ChatFolderMissingFailure] otherwise.
  Result<Chat> requireFolder(Chat chat) {
    if (!Directory(chat.targetPath).existsSync()) {
      return FailureResult(
        ChatFolderMissingFailure(
          "This chat's folder no longer exists. History is read-only.",
          path: chat.targetPath,
        ),
      );
    }
    return Success(chat);
  }

  Chat _withFolderStatus(Chat chat) =>
      chat.copyWith(folderMissing: !Directory(chat.targetPath).existsSync());

  DefinitionScope _scopeFor(String? workspaceId) =>
      workspaceId == null ? const GlobalScope() : WorkspaceScope(workspaceId);

  Future<Result<List<HarnessInfo>>> _availableAcpHarnesses() async {
    final result = await _harnesses.listHarnesses();
    return result.map(
      (list) => [
        for (final info in list)
          if (info.adapterStatus == HarnessAdapterStatus.acpInUse) info,
      ],
    );
  }

  Future<Result<bool>> _defaultFullPermissions(String? workspaceId) async {
    if (workspaceId != null) {
      final res = await _executionSettings.effectiveFor(workspaceId);
      return res.map((effective) => effective.fullPermissions);
    }
    final res = await _executionSettings.getGlobal();
    return res.map((global) => global.fullPermissions ?? false);
  }

  Future<Result<void>> _validateAgent(
    String agentId, {
    required DefinitionScope scope,
  }) async {
    final res = await _agents.getById(agentId, scope: scope);
    return switch (res) {
      Success() => const Success<void>(null),
      FailureResult(:final failure) when failure is NotFoundFailure =>
        FailureResult(ValidationFailure(failure.message)),
      FailureResult(:final failure) => FailureResult(failure),
    };
  }

  Future<Result<({ChatTargetKind kind, String path, String? worktreeId})>>
  _resolveWorkspaceTarget(
    Workspace workspace,
    String chatId,
    RunTarget target,
  ) async {
    switch (target) {
      case RunTargetPrimary():
        if (!workspace.isGit) {
          return Success((
            kind: ChatTargetKind.primaryCheckout,
            path: workspace.rootPath,
            worktreeId: null,
          ));
        }
        final found = await _worktrees.find(workspace, primaryWorktreeId);
        if (found case FailureResult<Worktree?>(:final failure)) {
          return FailureResult(failure);
        }
        return Success((
          kind: ChatTargetKind.primaryCheckout,
          path: found.valueOrNull?.path ?? workspace.rootPath,
          worktreeId: null,
        ));
      case RunTargetWorktree(:final worktreeId):
        if (!workspace.isGit) {
          return const FailureResult(
            ValidationFailure(
              'Cannot target a worktree in a non-git workspace.',
            ),
          );
        }
        final found = await _worktrees.find(workspace, worktreeId);
        if (found case FailureResult<Worktree?>(:final failure)) {
          return FailureResult(failure);
        }
        final worktree = found.valueOrNull;
        if (worktree == null) {
          return FailureResult(
            NotFoundFailure('Worktree "$worktreeId" not found.'),
          );
        }
        return Success((
          kind: ChatTargetKind.worktree,
          path: worktree.path,
          worktreeId: worktree.id,
        ));
      case RunTargetNewWorktree(:final name, :final branch, :final baseBranch):
        if (!workspace.isGit) {
          return const FailureResult(
            ValidationFailure(
              'Cannot create a worktree in a non-git workspace.',
            ),
          );
        }
        final prefix = chatId.substring(0, math.min(8, chatId.length));
        final created = await _worktrees.create(
          workspace,
          CreateWorktreeRequest(
            name: name ?? 'chat-$prefix',
            branch: branch,
            baseBranch: baseBranch,
          ),
        );
        if (created case FailureResult<Worktree>(:final failure)) {
          return FailureResult(failure);
        }
        final worktree = created.valueOrNull!;
        return Success((
          kind: ChatTargetKind.worktree,
          path: worktree.path,
          worktreeId: worktree.id,
        ));
    }
  }
}
