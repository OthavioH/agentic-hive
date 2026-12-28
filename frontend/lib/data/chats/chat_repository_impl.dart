import 'dart:typed_data';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/chats/chats_remote_data_source.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Callback that sends a [WsEnvelope] over the active backend WebSocket.
typedef ChatWsSender = Future<Result<void>> Function(WsEnvelope envelope);

/// [ChatRepository] backed by [ChatsRemoteDataSource] and live WebSocket
/// frames.
final class ChatRepositoryImpl implements ChatRepository {
  /// Creates a [ChatRepositoryImpl].
  new({
    required this._remoteDataSource,
    required this._eventsStream,
    required this._sendEnvelope,
  });

  final ChatsRemoteDataSource _remoteDataSource;
  final Stream<ChatEventPayload> _eventsStream;
  final ChatWsSender _sendEnvelope;
  int _presenceSeq = 0;

  @override
  Future<Result<List<Chat>>> listChats({String? workspaceId}) =>
      _remoteDataSource.listChats(workspaceId: workspaceId);

  @override
  Future<Result<ChatPreset>> getPreset({String? workspaceId}) =>
      _remoteDataSource.getPreset(workspaceId: workspaceId);

  @override
  Future<Result<Chat>> createChat(CreateChatRequest request) =>
      _remoteDataSource.createChat(request);

  @override
  Future<Result<ChatDetail>> getChat(String id) =>
      _remoteDataSource.getChat(id);

  @override
  Future<Result<Chat>> renameChat(String id, String title) =>
      _remoteDataSource.renameChat(id, RenameChatRequest(title: title));

  @override
  Future<Result<Chat>> updateSettings(
    String id,
    UpdateChatSettingsRequest request,
  ) => _remoteDataSource.updateSettings(id, request);

  @override
  Future<Result<ChatTurn>> sendMessage(
    String id,
    String text, {
    List<ChatAttachmentPayload> attachments = const [],
    List<String> reviewCommentIds = const [],
  }) => _remoteDataSource.sendMessage(
    id,
    SendChatMessageRequest(
      text: text,
      attachments: attachments,
      reviewCommentIds: reviewCommentIds,
    ),
  );

  @override
  Future<Result<ChatSteerResult>> steerMessage(
    String id,
    String text, {
    List<ChatAttachmentPayload> attachments = const [],
    List<String> reviewCommentIds = const [],
  }) => _remoteDataSource.steerMessage(
    id,
    SendChatMessageRequest(
      text: text,
      attachments: attachments,
      reviewCommentIds: reviewCommentIds,
    ),
  );

  @override
  Future<Result<ChatQueue>> queueMessage(
    String id,
    String text, {
    List<ChatAttachmentPayload> attachments = const [],
    List<String> reviewCommentIds = const [],
  }) => _remoteDataSource.queueMessage(
    id,
    SendChatMessageRequest(
      text: text,
      attachments: attachments,
      reviewCommentIds: reviewCommentIds,
    ),
  );

  @override
  Future<Result<ChatSteerResult>> steerQueuedMessage(
    String id,
    String messageId,
  ) => _remoteDataSource.steerQueuedMessage(id, messageId);

  @override
  Future<Result<ChatQueue>> editQueuedMessage(
    String id,
    String messageId,
    String text,
  ) => _remoteDataSource.editQueuedMessage(
    id,
    messageId,
    EditQueuedMessageRequest(text: text),
  );

  @override
  Future<Result<ChatQueue>> removeQueuedMessage(String id, String messageId) =>
      _remoteDataSource.removeQueuedMessage(id, messageId);

  @override
  Future<Result<ChatQueue>> reorderQueue(String id, List<String> messageIds) =>
      _remoteDataSource.reorderQueue(
        id,
        ReorderChatQueueRequest(messageIds: messageIds),
      );

  @override
  Future<Result<ChatQueue>> resumeQueue(String id) =>
      _remoteDataSource.resumeQueue(id);

  @override
  Future<Result<ChatTurn>> stopTurn(String id) =>
      _remoteDataSource.stopTurn(id);

  @override
  Future<Result<ChatBackgroundShell>> stopBackgroundShell(
    String id,
    String shellId,
  ) => _remoteDataSource.stopBackgroundShell(id, shellId);

  @override
  Future<Result<ChatTurn>> retryTurn(String id, String turnId) =>
      _remoteDataSource.retryTurn(id, turnId);

  @override
  Future<Result<void>> answerPermission(
    String id,
    String requestId,
    String optionId,
  ) => _remoteDataSource.answerPermission(
    id,
    requestId,
    AnswerChatPermissionRequest(optionId: optionId),
  );

  @override
  Future<Result<void>> answerQuestion(
    String id,
    String questionId,
    List<String> answers,
  ) => _remoteDataSource.answerQuestion(
    id,
    questionId,
    AnswerChatQuestionRequest(answers: answers),
  );

  @override
  Future<Result<void>> answerForm(
    String id,
    String formId,
    AnswerChatFormRequest request,
  ) => _remoteDataSource.answerForm(id, formId, request);

  @override
  Future<Result<Uint8List>> getAttachment(String id, String attachmentId) =>
      _remoteDataSource.getAttachment(id, attachmentId);

  @override
  Future<Result<Uint8List>> getToolCallImage(
    String id,
    String blockId,
    String imageId,
  ) => _remoteDataSource.getToolCallImage(id, blockId, imageId);

  @override
  Future<Result<List<ChatAvailableCommand>>> getCommands(String id) =>
      _remoteDataSource.getCommands(id);

  @override
  Future<Result<List<ChatAvailableCommand>>> getHarnessCommands(
    HarnessId harnessId, {
    String? workspaceId,
  }) =>
      _remoteDataSource.getHarnessCommands(harnessId, workspaceId: workspaceId);

  @override
  Future<Result<ChatMentionsResponse>> searchMentions(
    String id, {
    String query = '',
  }) => _remoteDataSource.searchMentions(id, query: query);

  @override
  Future<Result<ChatMentionsResponse>> searchWorkspaceMentions({
    String? workspaceId,
    String? worktreeId,
    String query = '',
  }) => _remoteDataSource.searchWorkspaceMentions(
    workspaceId: workspaceId,
    worktreeId: worktreeId,
    query: query,
  );

  @override
  Future<Result<HarnessMcpServersResponse>> listMcpServers(String id) =>
      _remoteDataSource.listMcpServers(id);

  @override
  Future<Result<HarnessMcpServersResponse>> setMcpServerEnabled(
    String id,
    String serverName, {
    required bool enabled,
  }) => _remoteDataSource.setMcpServerEnabled(
    id,
    serverName,
    SetMcpServerEnabledRequest(enabled: enabled),
  );

  @override
  Future<Result<ChatReviewSummary>> getReview(
    String id, {
    ChatReviewSource source = ChatReviewSource.uncommitted,
  }) => _remoteDataSource.getReview(id, source: source);

  @override
  Future<Result<ChatReviewFileDiff>> getReviewFileDiff(
    String id, {
    required String path,
    String? oldPath,
    ChatReviewSource source = ChatReviewSource.uncommitted,
  }) => _remoteDataSource.getReviewFileDiff(
    id,
    path: path,
    oldPath: oldPath,
    source: source,
  );

  @override
  Future<Result<ChatReviewFileContent>> getReviewFileContent(
    String id, {
    required String path,
  }) => _remoteDataSource.getReviewFileContent(id, path: path);

  @override
  Future<Result<ChatReviewComment>> addReviewComment(
    String id,
    CreateChatReviewCommentRequest request,
  ) => _remoteDataSource.addReviewComment(id, request);

  @override
  Future<Result<void>> deleteReviewComment(String id, String commentId) =>
      _remoteDataSource.deleteReviewComment(id, commentId);

  @override
  Future<Result<ChatReviewDiscardResult>> discardReviewFile(
    String id, {
    required String path,
    String? oldPath,
  }) => _remoteDataSource.discardReviewFile(
    id,
    DiscardChatReviewFileRequest(path: path, oldPath: oldPath),
  );

  @override
  Future<Result<ChatReviewUndoResult>> undoReviewDiscard(
    String id, {
    required String undoId,
  }) => _remoteDataSource.undoReviewDiscard(
    id,
    UndoChatReviewDiscardRequest(undoId: undoId),
  );

  @override
  Future<Result<void>> deleteChat(String id) =>
      _remoteDataSource.deleteChat(id);

  @override
  Stream<ChatEventPayload> watchEvents() => _eventsStream;

  @override
  Future<void> setViewed(String chatId, {required bool viewed}) async {
    await _sendEnvelope(
      WsEnvelope(
        id: 'chat-presence-${++_presenceSeq}',
        type: viewed ? WsMessageType.chatViewed : WsMessageType.chatClosed,
        payload: ChatPresencePayload(chatId: chatId).toJson(),
      ),
    );
  }
}
