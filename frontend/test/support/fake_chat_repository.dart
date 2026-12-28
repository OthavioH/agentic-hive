import 'dart:async';
import 'dart:typed_data';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// In-memory [ChatRepository] fake for Riverpod, widget, and flow tests.
final class FakeChatRepository implements ChatRepository {
  /// Creates a [FakeChatRepository].
  new({
    List<Chat> initialChats = const <Chat>[],
    Map<String, ChatDetail> initialDetails = const <String, ChatDetail>{},
    ChatPreset? initialPreset,
  }) : chats = List<Chat>.of(initialChats),
       details = Map<String, ChatDetail>.of(initialDetails),
       preset =
           initialPreset ??
           const ChatPreset(
             harnessId: HarnessId.claudeCode,
             fullPermissions: false,
           );

  /// Stored chats returned by [listChats] when [listResult] is null.
  final List<Chat> chats;

  /// Stored chat details keyed by chat id.
  final Map<String, ChatDetail> details;

  /// Default preset returned by [getPreset] when [presetResult] is null.
  ChatPreset preset;

  /// Broadcast controller backing [watchEvents].
  final StreamController<ChatEventPayload> eventsController =
      StreamController<ChatEventPayload>.broadcast();

  /// Optional forced results for testing error/loading paths.
  Result<List<Chat>>? listResult;
  Result<ChatPreset>? presetResult;
  Result<Chat>? createResult;
  Result<ChatDetail>? getChatResult;
  Result<Chat>? renameResult;
  Result<Chat>? updateSettingsResult;
  Result<ChatTurn>? sendResult;
  Result<ChatQueue>? queueResult;
  Result<ChatTurn>? stopResult;
  Result<ChatBackgroundShell>? stopBackgroundShellResult;
  Result<ChatTurn>? retryResult;
  Result<void>? answerPermissionResult;
  Result<void>? answerQuestionResult;
  Result<void>? answerFormResult;
  Result<void>? deleteResult;
  Result<HarnessMcpServersResponse>? mcpServersResult;
  Result<HarnessMcpServersResponse>? setMcpServerResult;
  Result<ChatReviewSummary>? reviewResult;
  Result<ChatReviewFileDiff>? reviewDiffResult;
  Result<ChatReviewFileContent>? reviewFileResult;

  /// Review summaries returned by [getReview], keyed by chat id.
  final Map<String, ChatReviewSummary> reviewByChat =
      <String, ChatReviewSummary>{};

  /// File diffs returned by [getReviewFileDiff], keyed by `chatId:path`.
  final Map<String, ChatReviewFileDiff> reviewDiffs =
      <String, ChatReviewFileDiff>{};

  /// Full file contents returned by [getReviewFileContent], keyed by
  /// `chatId:path`.
  final Map<String, ChatReviewFileContent> reviewFiles =
      <String, ChatReviewFileContent>{};

  /// Optional completers to hold review requests in flight during tests.
  Completer<Result<ChatReviewSummary>>? reviewCompleter;
  Completer<Result<ChatReviewFileDiff>>? reviewDiffCompleter;
  Completer<Result<ChatReviewFileContent>>? reviewFileCompleter;

  /// In-memory MCP servers per chat id for [listMcpServers] and
  /// [setMcpServerEnabled] when explicit results are not set.
  final Map<String, HarnessMcpServersResponse> mcpServersByChat =
      <String, HarnessMcpServersResponse>{};

  /// Attachment bytes returned by [getAttachment], by attachment id.
  final Map<String, Uint8List> attachmentBytes = <String, Uint8List>{};

  /// Tool-call image bytes returned by [getToolCallImage], keyed by
  /// `'$chatId/$blockId/$imageId'`.
  final Map<String, Uint8List> toolCallImageBytes = <String, Uint8List>{};

  /// Slash commands returned by [getCommands], by chat id.
  final Map<String, List<ChatAvailableCommand>> commandsByChat =
      <String, List<ChatAvailableCommand>>{};

  /// Slash commands returned by [getHarnessCommands], by harness id.
  final Map<HarnessId, List<ChatAvailableCommand>> commandsByHarness =
      <HarnessId, List<ChatAvailableCommand>>{};

  /// Optional completer to hold [getCommands] or [getHarnessCommands] in
  /// flight.
  Completer<Result<List<ChatAvailableCommand>>>? commandsCompleter;

  /// `@` mention candidates returned by [searchMentions], by chat id.
  final Map<String, List<ChatMentionCandidate>> mentionsByChat =
      <String, List<ChatMentionCandidate>>{};

  /// `@` mention candidates returned by [searchWorkspaceMentions], by
  /// workspace id.
  final Map<String, List<ChatMentionCandidate>> mentionsByWorkspace =
      <String, List<ChatMentionCandidate>>{};

  /// Optional completer to hold [searchMentions] or [searchWorkspaceMentions]
  /// in flight.
  Completer<Result<ChatMentionsResponse>>? mentionsCompleter;

  /// Optional completer to hold [answerPermission] in flight.
  Completer<Result<void>>? answerPermissionCompleter;

  /// Optional completer to hold [answerQuestion] in flight.
  Completer<Result<void>>? answerQuestionCompleter;

  /// Optional completer to hold [deleteChat] in flight.
  Completer<Result<void>>? deleteCompleter;

  /// Optional completer to hold [sendMessage] in flight.
  Completer<Result<ChatTurn>>? sendCompleter;

  /// Optional completer to hold [steerMessage] in flight.
  Completer<Result<ChatSteerResult>>? steerCompleter;

  /// Optional canned result for [steerMessage] and [steerQueuedMessage].
  Result<ChatSteerResult>? steerResult;

  /// Optional completer to hold [queueMessage] in flight.
  Completer<void>? queueCompleter;

  /// Optional completer to hold [stopTurn] in flight.
  Completer<Result<ChatTurn>>? stopCompleter;

  /// Optional completer to hold [stopBackgroundShell] in flight.
  Completer<Result<ChatBackgroundShell>>? stopBackgroundShellCompleter;

  /// Optional completer to hold [setMcpServerEnabled] in flight.
  Completer<Result<HarnessMcpServersResponse>>? setMcpServerCompleter;

  /// Recorded calls.
  final List<String?> listCalls = <String?>[];
  final List<String?> presetCalls = <String?>[];
  final List<CreateChatRequest> createCalls = <CreateChatRequest>[];
  final List<String> getChatCalls = <String>[];
  final List<({String id, String title})> renameCalls =
      <({String id, String title})>[];
  final List<({String id, UpdateChatSettingsRequest request})>
  updateSettingsCalls = <({String id, UpdateChatSettingsRequest request})>[];
  final List<({String id, String text})> sendCalls =
      <({String id, String text})>[];
  final List<List<ChatAttachmentPayload>> sendAttachmentsCalls =
      <List<ChatAttachmentPayload>>[];
  final List<({String id, String text})> steerCalls =
      <({String id, String text})>[];
  final List<List<ChatAttachmentPayload>> steerAttachmentsCalls =
      <List<ChatAttachmentPayload>>[];
  final List<({String id, String messageId})> steerQueuedCalls =
      <({String id, String messageId})>[];

  /// Queue calls in order, like `add text` or `order q-2 q-1`.
  final List<String> queueCalls = <String>[];
  final List<String> stopCalls = <String>[];
  final List<({String chatId, String shellId})> stopBackgroundShellCalls =
      <({String chatId, String shellId})>[];
  final List<({String id, String turnId})> retryCalls =
      <({String id, String turnId})>[];
  final List<({String id, String requestId, String optionId})>
  answerPermissionCalls = <({String id, String requestId, String optionId})>[];
  final List<({String id, String questionId, List<String> answers})>
  answerQuestionCalls =
      <({String id, String questionId, List<String> answers})>[];
  final List<({String id, String formId, AnswerChatFormRequest request})>
  answerFormCalls =
      <({String id, String formId, AnswerChatFormRequest request})>[];
  final List<String> getAttachmentCalls = <String>[];
  final List<({String chatId, String blockId, String imageId})>
  getToolCallImageCalls = <({String chatId, String blockId, String imageId})>[];
  final List<String> getCommandsCalls = <String>[];
  final List<({HarnessId harnessId, String? workspaceId})>
  getHarnessCommandsCalls = <({HarnessId harnessId, String? workspaceId})>[];
  final List<({String chatId, String query})> searchMentionsCalls =
      <({String chatId, String query})>[];
  final List<({String? workspaceId, String? worktreeId, String query})>
  searchWorkspaceMentionsCalls =
      <({String? workspaceId, String? worktreeId, String query})>[];
  final List<String> listMcpServersCalls = <String>[];
  final List<({String chatId, String serverName, bool enabled})>
  setMcpServerCalls = <({String chatId, String serverName, bool enabled})>[];
  final List<({String chatId, ChatReviewSource source})> getReviewCalls =
      <({String chatId, ChatReviewSource source})>[];
  final List<
    ({String chatId, String path, String? oldPath, ChatReviewSource source})
  >
  getReviewDiffCalls =
      <
        ({String chatId, String path, String? oldPath, ChatReviewSource source})
      >[];
  final List<({String chatId, String path})> getReviewFileCalls =
      <({String chatId, String path})>[];
  final List<String> deleteCalls = <String>[];
  final List<({String chatId, bool viewed})> viewedCalls =
      <({String chatId, bool viewed})>[];

  int _seq = 0;

  @override
  Future<Result<List<Chat>>> listChats({String? workspaceId}) async {
    listCalls.add(workspaceId);
    if (listResult != null) return listResult!;
    if (workspaceId == null) return Success<List<Chat>>(List<Chat>.of(chats));
    if (workspaceId == '__none__') {
      return Success<List<Chat>>(
        chats.where((c) => c.workspaceId == null).toList(),
      );
    }
    return Success<List<Chat>>(
      chats.where((c) => c.workspaceId == workspaceId).toList(),
    );
  }

  @override
  Future<Result<ChatPreset>> getPreset({String? workspaceId}) async {
    presetCalls.add(workspaceId);
    if (presetResult != null) return presetResult!;
    return Success<ChatPreset>(preset);
  }

  @override
  Future<Result<Chat>> createChat(CreateChatRequest request) async {
    createCalls.add(request);
    if (createResult != null) return createResult!;
    final now = DateTime.utc(2026, 12, 7, 10, 0, ++_seq);
    final id = 'chat-$_seq';
    final targetKind = switch (request.target) {
      RunTargetNewWorktree() || RunTargetWorktree() => ChatTargetKind.worktree,
      RunTargetPrimary() =>
        request.workspaceId == null
            ? ChatTargetKind.scratch
            : ChatTargetKind.primaryCheckout,
      null =>
        request.workspaceId == null
            ? ChatTargetKind.scratch
            : ChatTargetKind.primaryCheckout,
    };
    final chat = Chat(
      id: id,
      title: 'New chat',
      workspaceId: request.workspaceId,
      targetKind: targetKind,
      targetPath: '/tmp/$id',
      harnessId: request.harnessId ?? HarnessId.claudeCode,
      model: request.model,
      effort: request.effort,
      agentId: request.agentId,
      fullPermissions: request.fullPermissions ?? false,
      createdAt: now,
      updatedAt: now,
      lastUsedAt: now,
    );
    chats.insert(0, chat);
    details[id] = ChatDetail(
      chat: chat,
      turns: const <ChatTurn>[],
      blocks: const <ChatBlock>[],
      attachments: const <ChatAttachment>[],
    );
    return Success<Chat>(chat);
  }

  @override
  Future<Result<ChatDetail>> getChat(String id) async {
    getChatCalls.add(id);
    if (getChatResult != null) return getChatResult!;
    final detail = details[id];
    if (detail == null) {
      return FailureResult<ChatDetail>(NotFoundFailure('Chat $id not found'));
    }
    return Success<ChatDetail>(detail);
  }

  @override
  Future<Result<Chat>> renameChat(String id, String title) async {
    renameCalls.add((id: id, title: title));
    if (renameResult != null) return renameResult!;
    final index = chats.indexWhere((c) => c.id == id);
    if (index < 0) {
      return FailureResult<Chat>(NotFoundFailure('Chat $id not found'));
    }
    final updated = chats[index].copyWith(title: title);
    chats[index] = updated;
    if (details[id] case final detail?) {
      details[id] = detail.copyWith(chat: updated);
    }
    return Success<Chat>(updated);
  }

  @override
  Future<Result<Chat>> updateSettings(
    String id,
    UpdateChatSettingsRequest request,
  ) async {
    updateSettingsCalls.add((id: id, request: request));
    if (updateSettingsResult != null) return updateSettingsResult!;
    final index = chats.indexWhere((c) => c.id == id);
    if (index < 0) {
      return FailureResult<Chat>(NotFoundFailure('Chat $id not found'));
    }
    final updated = chats[index].copyWith(
      harnessId: request.harnessId,
      model: request.model,
      effort: request.effort,
      agentId: request.agentId,
      fullPermissions: request.fullPermissions,
    );
    chats[index] = updated;
    if (details[id] case final detail?) {
      details[id] = detail.copyWith(chat: updated);
    }
    return Success<Chat>(updated);
  }

  @override
  Future<Result<ChatTurn>> sendMessage(
    String id,
    String text, {
    List<ChatAttachmentPayload> attachments = const [],
    List<String> reviewCommentIds = const [],
  }) async {
    sentReviewCommentIds.add(reviewCommentIds);
    sendCalls.add((id: id, text: text));
    sendAttachmentsCalls.add(attachments);
    if (sendCompleter != null) return await sendCompleter!.future;
    if (sendResult != null) return sendResult!;
    final turn = ChatTurn(
      id: 'turn-${++_seq}',
      chatId: id,
      sequence: _seq,
      status: ChatTurnStatus.running,
      startedAt: DateTime.utc(2026, 12, 7, 10, 0, _seq),
    );
    return Success<ChatTurn>(turn);
  }

  @override
  Future<Result<ChatSteerResult>> steerMessage(
    String id,
    String text, {
    List<ChatAttachmentPayload> attachments = const [],
    List<String> reviewCommentIds = const [],
  }) async {
    sentReviewCommentIds.add(reviewCommentIds);
    steerCalls.add((id: id, text: text));
    steerAttachmentsCalls.add(attachments);
    if (steerCompleter != null) return await steerCompleter!.future;
    if (steerResult != null) return steerResult!;
    final detail = details[id];
    final activeTurn = detail?.turns.where((t) => t.status.isActive).lastOrNull;
    final seq = (detail?.blocks.length ?? 0) + ++_seq;
    final block = ChatBlockUserMessage(
      id: 'steer-$_seq',
      sequence: seq,
      turnId: activeTurn?.id,
      createdAt: DateTime.utc(2026, 12, 7, 10, 0, _seq),
      text: text,
      steered: true,
    );
    if (detail != null) {
      details[id] = detail.copyWith(
        blocks: <ChatBlock>[...detail.blocks, block],
      );
      eventsController.add(
        ChatEventPayload.blockUpserted(chatId: id, block: block),
      );
    }
    return Success<ChatSteerResult>(
      ChatSteerResult(outcome: ChatSteerOutcome.steered, block: block),
    );
  }

  @override
  Future<Result<ChatSteerResult>> steerQueuedMessage(
    String id,
    String messageId,
  ) async {
    steerQueuedCalls.add((id: id, messageId: messageId));
    if (steerResult != null) return steerResult!;
    final detail = details[id];
    if (detail == null) {
      return FailureResult<ChatSteerResult>(
        NotFoundFailure('Chat $id not found'),
      );
    }
    final queued = detail.queue.messages
        .where((m) => m.id == messageId)
        .firstOrNull;
    if (queued == null) {
      return FailureResult<ChatSteerResult>(
        NotFoundFailure('Message "$messageId" is no longer queued.'),
      );
    }
    final activeTurn = detail.turns.where((t) => t.status.isActive).lastOrNull;
    final block = ChatBlockUserMessage(
      id: 'steer-${++_seq}',
      sequence: detail.blocks.length + _seq,
      turnId: activeTurn?.id,
      createdAt: DateTime.utc(2026, 12, 7, 10, 0, _seq),
      text: queued.text,
      attachmentIds: <String>[for (final a in queued.attachments) a.id],
      steered: true,
    );
    final remaining = <ChatQueuedMessage>[
      for (final m in detail.queue.messages)
        if (m.id != messageId) m,
    ];
    final nextQueue = remaining.isEmpty
        ? const ChatQueue()
        : detail.queue.copyWith(messages: remaining);
    final movedAttachments = <ChatAttachment>[
      for (final a in queued.attachments) a.copyWith(blockId: block.id),
    ];
    details[id] = detail.copyWith(
      blocks: <ChatBlock>[...detail.blocks, block],
      attachments: <ChatAttachment>[...detail.attachments, ...movedAttachments],
      queue: nextQueue,
    );
    eventsController
      ..add(
        ChatEventPayload.blockUpserted(
          chatId: id,
          block: block,
          attachments: movedAttachments,
        ),
      )
      ..add(ChatEventPayload.queueUpdated(chatId: id, queue: nextQueue));
    return Success<ChatSteerResult>(
      ChatSteerResult(
        outcome: ChatSteerOutcome.steered,
        block: block,
        queue: nextQueue,
      ),
    );
  }

  /// Applies [change] to the queue of chat [id] and emits the event, like the
  /// backend.
  Result<ChatQueue> _changeQueue(
    String id,
    ChatQueue Function(ChatQueue queue) change,
  ) {
    if (queueResult != null) return queueResult!;
    final detail = details[id]!;
    final queue = change(detail.queue);
    details[id] = detail.copyWith(queue: queue);
    eventsController.add(
      ChatEventPayload.queueUpdated(chatId: id, queue: queue),
    );
    return Success<ChatQueue>(queue);
  }

  @override
  Future<Result<ChatQueue>> queueMessage(
    String id,
    String text, {
    List<ChatAttachmentPayload> attachments = const [],
    List<String> reviewCommentIds = const [],
  }) async {
    sentReviewCommentIds.add(reviewCommentIds);
    queueCalls.add('add $text');
    if (queueCompleter != null) await queueCompleter!.future;
    final messageId = 'q-${++_seq}';
    final createdAt = DateTime.utc(2026, 12, 7, 10, 0, _seq);
    return _changeQueue(
      id,
      (queue) => queue.copyWith(
        messages: <ChatQueuedMessage>[
          ...queue.messages,
          ChatQueuedMessage(
            id: messageId,
            text: text,
            createdAt: createdAt,
            attachments: <ChatAttachment>[
              for (final (index, file) in attachments.indexed)
                ChatAttachment(
                  id: '$messageId-$index',
                  chatId: id,
                  fileName: file.fileName,
                  mimeType: file.mimeType ?? 'text/plain',
                  sizeBytes: 1,
                  kind: ChatAttachmentKind.document,
                  createdAt: createdAt,
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Future<Result<ChatQueue>> editQueuedMessage(
    String id,
    String messageId,
    String text,
  ) async {
    queueCalls.add('edit $messageId $text');
    if (!details[id]!.queue.messages.any((m) => m.id == messageId)) {
      return const FailureResult<ChatQueue>(NotFoundFailure('Not queued'));
    }
    return _changeQueue(
      id,
      (queue) => queue.copyWith(
        messages: <ChatQueuedMessage>[
          for (final message in queue.messages)
            if (message.id == messageId)
              message.copyWith(text: text)
            else
              message,
        ],
      ),
    );
  }

  @override
  Future<Result<ChatQueue>> removeQueuedMessage(
    String id,
    String messageId,
  ) async {
    queueCalls.add('remove $messageId');
    return _changeQueue(
      id,
      (queue) => queue.copyWith(
        messages: <ChatQueuedMessage>[
          for (final message in queue.messages)
            if (message.id != messageId) message,
        ],
      ),
    );
  }

  @override
  Future<Result<ChatQueue>> reorderQueue(
    String id,
    List<String> messageIds,
  ) async {
    queueCalls.add('order ${messageIds.join(' ')}');
    return _changeQueue(
      id,
      (queue) => queue.copyWith(
        messages: <ChatQueuedMessage>[
          for (final messageId in messageIds)
            queue.messages.singleWhere((m) => m.id == messageId),
        ],
      ),
    );
  }

  @override
  Future<Result<ChatQueue>> resumeQueue(String id) async {
    queueCalls.add('resume');
    return _changeQueue(id, (queue) => queue.copyWith(pauseReason: null));
  }

  @override
  Future<Result<ChatTurn>> stopTurn(String id) async {
    stopCalls.add(id);
    if (stopCompleter != null) return await stopCompleter!.future;
    if (stopResult != null) return stopResult!;
    final turn = ChatTurn(
      id: 'turn-${++_seq}',
      chatId: id,
      sequence: _seq,
      status: ChatTurnStatus.cancelled,
      startedAt: DateTime.utc(2026, 12, 7, 10, 0, _seq),
    );
    return Success<ChatTurn>(turn);
  }

  @override
  Future<Result<ChatBackgroundShell>> stopBackgroundShell(
    String id,
    String shellId,
  ) async {
    stopBackgroundShellCalls.add((chatId: id, shellId: shellId));
    if (stopBackgroundShellCompleter != null) {
      return await stopBackgroundShellCompleter!.future;
    }
    if (stopBackgroundShellResult != null) return stopBackgroundShellResult!;
    final existing = details[id]?.backgroundShells
        .where((s) => s.id == shellId)
        .firstOrNull;
    final stopped =
        (existing ??
                ChatBackgroundShell(
                  id: shellId,
                  name: shellId,
                  command: shellId,
                  status: ChatBackgroundShellStatus.running,
                  startedAt: DateTime.utc(2026, 12, 7, 10),
                ))
            .copyWith(
              status: ChatBackgroundShellStatus.stopped,
              finishedAt: DateTime.utc(2026, 12, 7, 10, 1),
              canStop: false,
            );
    return Success<ChatBackgroundShell>(stopped);
  }

  @override
  Future<Result<ChatTurn>> retryTurn(String id, String turnId) async {
    retryCalls.add((id: id, turnId: turnId));
    if (retryResult != null) return retryResult!;
    final turn = ChatTurn(
      id: 'turn-${++_seq}',
      chatId: id,
      sequence: _seq,
      status: ChatTurnStatus.running,
      startedAt: DateTime.utc(2026, 12, 7, 10, 0, _seq),
    );
    return Success<ChatTurn>(turn);
  }

  @override
  Future<Result<void>> answerPermission(
    String id,
    String requestId,
    String optionId,
  ) async {
    answerPermissionCalls.add((
      id: id,
      requestId: requestId,
      optionId: optionId,
    ));
    if (answerPermissionCompleter != null) {
      return await answerPermissionCompleter!.future;
    }
    if (answerPermissionResult != null) return answerPermissionResult!;
    return const Success<void>(null);
  }

  @override
  Future<Result<void>> answerQuestion(
    String id,
    String questionId,
    List<String> answers,
  ) async {
    answerQuestionCalls.add((id: id, questionId: questionId, answers: answers));
    if (answerQuestionCompleter != null) {
      return await answerQuestionCompleter!.future;
    }
    if (answerQuestionResult != null) return answerQuestionResult!;
    return const Success<void>(null);
  }

  @override
  Future<Result<void>> answerForm(
    String id,
    String formId,
    AnswerChatFormRequest request,
  ) async {
    answerFormCalls.add((id: id, formId: formId, request: request));
    return answerFormResult ?? const Success<void>(null);
  }

  @override
  Future<Result<Uint8List>> getAttachment(
    String id,
    String attachmentId,
  ) async {
    getAttachmentCalls.add(attachmentId);
    final bytes = attachmentBytes[attachmentId];
    return bytes == null
        ? FailureResult(NotFoundFailure('Attachment $attachmentId not found'))
        : Success(bytes);
  }

  @override
  Future<Result<Uint8List>> getToolCallImage(
    String id,
    String blockId,
    String imageId,
  ) async {
    getToolCallImageCalls.add((chatId: id, blockId: blockId, imageId: imageId));
    final bytes = toolCallImageBytes['$id/$blockId/$imageId'];
    return bytes == null
        ? FailureResult(NotFoundFailure('Tool image $imageId not found'))
        : Success(bytes);
  }

  @override
  Future<Result<List<ChatAvailableCommand>>> getCommands(String id) async {
    getCommandsCalls.add(id);
    if (commandsCompleter case final completer?) {
      return await completer.future;
    }
    final chat = chats.where((c) => c.id == id).firstOrNull;
    return Success<List<ChatAvailableCommand>>(
      commandsByChat[id] ??
          (chat == null ? null : commandsByHarness[chat.harnessId]) ??
          const <ChatAvailableCommand>[],
    );
  }

  @override
  Future<Result<List<ChatAvailableCommand>>> getHarnessCommands(
    HarnessId harnessId, {
    String? workspaceId,
  }) async {
    getHarnessCommandsCalls.add((
      harnessId: harnessId,
      workspaceId: workspaceId,
    ));
    if (commandsCompleter case final completer?) {
      return await completer.future;
    }
    return Success<List<ChatAvailableCommand>>(
      commandsByHarness[harnessId] ?? const <ChatAvailableCommand>[],
    );
  }

  @override
  Future<Result<ChatMentionsResponse>> searchMentions(
    String id, {
    String query = '',
  }) async {
    searchMentionsCalls.add((chatId: id, query: query));
    if (mentionsCompleter case final completer?) {
      return await completer.future;
    }
    final all = mentionsByChat[id] ?? const <ChatMentionCandidate>[];
    final lower = query.trim().toLowerCase();
    final matched = lower.isEmpty
        ? all
        : all
              .where(
                (m) =>
                    m.path.toLowerCase().contains(lower) ||
                    m.label.toLowerCase().contains(lower),
              )
              .toList();
    return Success<ChatMentionsResponse>(ChatMentionsResponse(items: matched));
  }

  @override
  Future<Result<ChatMentionsResponse>> searchWorkspaceMentions({
    String? workspaceId,
    String? worktreeId,
    String query = '',
  }) async {
    searchWorkspaceMentionsCalls.add((
      workspaceId: workspaceId,
      worktreeId: worktreeId,
      query: query,
    ));
    if (mentionsCompleter case final completer?) {
      return await completer.future;
    }
    final all = workspaceId == null
        ? const <ChatMentionCandidate>[]
        : (mentionsByWorkspace[workspaceId] ?? const <ChatMentionCandidate>[]);
    final lower = query.trim().toLowerCase();
    final matched = lower.isEmpty
        ? all
        : all
              .where(
                (m) =>
                    m.path.toLowerCase().contains(lower) ||
                    m.label.toLowerCase().contains(lower),
              )
              .toList();
    return Success<ChatMentionsResponse>(ChatMentionsResponse(items: matched));
  }

  @override
  Future<Result<HarnessMcpServersResponse>> listMcpServers(String id) async {
    listMcpServersCalls.add(id);
    if (mcpServersResult != null) return mcpServersResult!;
    final existing = mcpServersByChat[id];
    if (existing != null) return Success<HarnessMcpServersResponse>(existing);
    final harnessId = details[id]?.chat.harnessId ?? HarnessId.claudeCode;
    return Success<HarnessMcpServersResponse>(
      HarnessMcpServersResponse(
        harnessId: harnessId,
        defaultReach: harnessId == HarnessId.claudeCode
            ? McpServerReach.thisFolder
            : McpServerReach.allFolders,
        supported: true,
        servers: const <McpServerInfo>[],
      ),
    );
  }

  @override
  Future<Result<HarnessMcpServersResponse>> setMcpServerEnabled(
    String id,
    String serverName, {
    required bool enabled,
  }) async {
    setMcpServerCalls.add((
      chatId: id,
      serverName: serverName,
      enabled: enabled,
    ));
    if (setMcpServerCompleter != null) {
      return await setMcpServerCompleter!.future;
    }
    if (setMcpServerResult != null) return setMcpServerResult!;
    final current = mcpServersByChat[id];
    if (current == null) {
      return FailureResult<HarnessMcpServersResponse>(
        NotFoundFailure('Server $serverName not found'),
      );
    }
    final updated = current.copyWith(
      servers: <McpServerInfo>[
        for (final server in current.servers)
          if (server.name == serverName)
            server.copyWith(
              enabled: enabled,
              status: enabled ? McpServerStatus.unknown : McpServerStatus.off,
              reason: enabled
                  ? 'Changes apply on the next message.'
                  : (server.reach == McpServerReach.thisFolder
                        ? 'Disabled for this folder.'
                        : 'Disabled for all folders.'),
            )
          else
            server,
      ],
    );
    mcpServersByChat[id] = updated;
    return Success<HarnessMcpServersResponse>(updated);
  }

  @override
  Future<Result<ChatReviewSummary>> getReview(
    String id, {
    ChatReviewSource source = ChatReviewSource.uncommitted,
  }) async {
    getReviewCalls.add((chatId: id, source: source));
    if (reviewCompleter case final completer?) {
      return await completer.future;
    }
    if (reviewResult != null) return reviewResult!;
    final existing = reviewByChat[id];
    if (existing != null) return Success<ChatReviewSummary>(existing);
    return Success<ChatReviewSummary>(
      ChatReviewSummary(
        gitAvailable: true,
        isGitRepo: true,
        hasCommits: true,
        folderMissing: false,
        source: source,
      ),
    );
  }

  @override
  Future<Result<ChatReviewFileDiff>> getReviewFileDiff(
    String id, {
    required String path,
    String? oldPath,
    ChatReviewSource source = ChatReviewSource.uncommitted,
  }) async {
    getReviewDiffCalls.add((
      chatId: id,
      path: path,
      oldPath: oldPath,
      source: source,
    ));
    if (reviewDiffCompleter case final completer?) {
      return await completer.future;
    }
    if (reviewDiffResult != null) return reviewDiffResult!;
    final existing = reviewDiffs['$id:$path'];
    if (existing != null) return Success<ChatReviewFileDiff>(existing);
    return FailureResult<ChatReviewFileDiff>(
      NotFoundFailure('Diff not found for $path'),
    );
  }

  final List<List<String>> sentReviewCommentIds = <List<String>>[];
  final List<CreateChatReviewCommentRequest> addedComments =
      <CreateChatReviewCommentRequest>[];

  @override
  Future<Result<ChatReviewComment>> addReviewComment(
    String id,
    CreateChatReviewCommentRequest request,
  ) async {
    addedComments.add(request);
    return Success<ChatReviewComment>(
      ChatReviewComment(
        id: 'comment-1',
        path: request.path,
        body: request.body,
        startLine: request.startLine,
        createdAt: DateTime.utc(2026),
      ),
    );
  }

  @override
  Future<Result<void>> deleteReviewComment(String id, String commentId) async =>
      const Success<void>(null);

  final List<String> discardedPaths = <String>[];
  final List<String> undoneDiscards = <String>[];

  @override
  Future<Result<ChatReviewDiscardResult>> discardReviewFile(
    String id, {
    required String path,
    String? oldPath,
  }) async {
    discardedPaths.add(path);
    return Success<ChatReviewDiscardResult>(
      ChatReviewDiscardResult(
        undoId: 'undo-1',
        path: path,
        status: ChatReviewFileStatus.modified,
      ),
    );
  }

  @override
  Future<Result<ChatReviewUndoResult>> undoReviewDiscard(
    String id, {
    required String undoId,
  }) async {
    undoneDiscards.add(undoId);
    return const Success<ChatReviewUndoResult>(
      ChatReviewUndoResult(path: 'lib/app.dart'),
    );
  }

  @override
  Future<Result<ChatReviewFileContent>> getReviewFileContent(
    String id, {
    required String path,
  }) async {
    getReviewFileCalls.add((chatId: id, path: path));
    if (reviewFileCompleter case final completer?) {
      return await completer.future;
    }
    if (reviewFileResult != null) return reviewFileResult!;
    final existing = reviewFiles['$id:$path'];
    if (existing != null) return Success<ChatReviewFileContent>(existing);
    return FailureResult<ChatReviewFileContent>(
      NotFoundFailure('File not found for $path'),
    );
  }

  @override
  Future<Result<void>> deleteChat(String id) async {
    deleteCalls.add(id);
    if (deleteCompleter != null) return await deleteCompleter!.future;
    if (deleteResult != null) return deleteResult!;
    chats.removeWhere((c) => c.id == id);
    details.remove(id);
    return const Success<void>(null);
  }

  @override
  Stream<ChatEventPayload> watchEvents() => eventsController.stream;

  @override
  Future<void> setViewed(String chatId, {required bool viewed}) async {
    viewedCalls.add((chatId: chatId, viewed: viewed));
  }

  /// Releases the event stream controller.
  Future<void> dispose() => eventsController.close();
}
