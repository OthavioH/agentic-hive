import 'dart:typed_data';

import 'package:agentic_hive_frontend/core/backend/backend_client.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Remote data source for querying and mutating chats over the backend REST
/// API.
abstract interface class ChatsRemoteDataSource {
  /// Fetches chats (`GET /api/v1/chats`).
  Future<Result<List<Chat>>> listChats({String? workspaceId});

  /// Fetches default new-chat preset (`GET /api/v1/chats/preset`).
  Future<Result<ChatPreset>> getPreset({String? workspaceId});

  /// Creates a new chat (`POST /api/v1/chats`).
  Future<Result<Chat>> createChat(CreateChatRequest request);

  /// Fetches full chat detail (`GET /api/v1/chats/:id`).
  Future<Result<ChatDetail>> getChat(String id);

  /// Renames a chat (`PATCH /api/v1/chats/:id`).
  Future<Result<Chat>> renameChat(String id, RenameChatRequest request);

  /// Updates chat settings (`PUT /api/v1/chats/:id/settings`).
  Future<Result<Chat>> updateSettings(
    String id,
    UpdateChatSettingsRequest request,
  );

  /// Sends a user message (`POST /api/v1/chats/:id/messages`).
  Future<Result<ChatTurn>> sendMessage(
    String id,
    SendChatMessageRequest request,
  );

  /// Steers the running turn (`POST /api/v1/chats/:id/steer`).
  Future<Result<ChatSteerResult>> steerMessage(
    String id,
    SendChatMessageRequest request,
  );

  /// Queues a user message (`POST /api/v1/chats/:id/queue`).
  Future<Result<ChatQueue>> queueMessage(
    String id,
    SendChatMessageRequest request,
  );

  /// Turns a queued message into a steer
  /// (`POST /api/v1/chats/:id/queue/:messageId/steer`).
  Future<Result<ChatSteerResult>> steerQueuedMessage(
    String id,
    String messageId,
  );

  /// Edits a queued message (`PUT /api/v1/chats/:id/queue/:messageId`).
  Future<Result<ChatQueue>> editQueuedMessage(
    String id,
    String messageId,
    EditQueuedMessageRequest request,
  );

  /// Removes a queued message (`DELETE /api/v1/chats/:id/queue/:messageId`).
  Future<Result<ChatQueue>> removeQueuedMessage(String id, String messageId);

  /// Orders the queued messages (`PUT /api/v1/chats/:id/queue`).
  Future<Result<ChatQueue>> reorderQueue(
    String id,
    ReorderChatQueueRequest request,
  );

  /// Resumes the paused queue (`POST /api/v1/chats/:id/queue/resume`).
  Future<Result<ChatQueue>> resumeQueue(String id);

  /// Requests stopping the active turn (`POST /api/v1/chats/:id/stop`).
  Future<Result<ChatTurn>> stopTurn(String id);

  /// Requests stopping a background shell
  /// (`POST /api/v1/chats/:id/background-shells/:shellId/stop`).
  Future<Result<ChatBackgroundShell>> stopBackgroundShell(
    String id,
    String shellId,
  );

  /// Retries the last failed turn
  /// (`POST /api/v1/chats/:id/turns/:turnId/retry`).
  Future<Result<ChatTurn>> retryTurn(String id, String turnId);

  /// Answers a pending permission request
  /// (`POST /api/v1/chats/:id/permissions/:requestId/answer`).
  Future<Result<void>> answerPermission(
    String id,
    String requestId,
    AnswerChatPermissionRequest request,
  );

  /// Answers a pending question
  /// (`POST /api/v1/chats/:id/questions/:questionId/answer`).
  Future<Result<void>> answerQuestion(
    String id,
    String questionId,
    AnswerChatQuestionRequest request,
  );

  /// Submits or dismisses a pending form
  /// (`POST /api/v1/chats/:id/forms/:formId/answer`).
  Future<Result<void>> answerForm(
    String id,
    String formId,
    AnswerChatFormRequest request,
  );

  /// Fetches the bytes of an attachment
  /// (`GET /api/v1/chats/:id/attachments/:attachmentId`).
  Future<Result<Uint8List>> getAttachment(String id, String attachmentId);

  /// Fetches the bytes of a tool-call image
  /// (`GET /api/v1/chats/:id/tool-calls/:blockId/images/:imageId`).
  Future<Result<Uint8List>> getToolCallImage(
    String id,
    String blockId,
    String imageId,
  );

  /// Fetches slash commands for an existing chat
  /// (`GET /api/v1/chats/:id/commands`).
  Future<Result<List<ChatAvailableCommand>>> getCommands(String id);

  /// Fetches slash commands for a harness before a chat exists
  /// (`GET /api/v1/chats/commands`).
  Future<Result<List<ChatAvailableCommand>>> getHarnessCommands(
    HarnessId harnessId, {
    String? workspaceId,
  });

  /// Searches `@` mention candidates for an existing chat
  /// (`GET /api/v1/chats/:id/mentions`).
  Future<Result<ChatMentionsResponse>> searchMentions(
    String id, {
    String query = '',
  });

  /// Searches `@` mention candidates for a New Chat draft
  /// (`GET /api/v1/chats/mentions`).
  Future<Result<ChatMentionsResponse>> searchWorkspaceMentions({
    String? workspaceId,
    String? worktreeId,
    String query = '',
  });

  /// Lists MCP servers configured in chat [id]'s harness
  /// (`GET /api/v1/chats/:id/mcp/servers`).
  Future<Result<HarnessMcpServersResponse>> listMcpServers(String id);

  /// Enables or disables [serverName] in chat [id]'s harness configuration
  /// (`PUT /api/v1/chats/:id/mcp/servers/:name`).
  Future<Result<HarnessMcpServersResponse>> setMcpServerEnabled(
    String id,
    String serverName,
    SetMcpServerEnabledRequest request,
  );

  /// Fetches the review panel summary (`GET /api/v1/chats/:id/review`).
  Future<Result<ChatReviewSummary>> getReview(
    String id, {
    ChatReviewSource source = ChatReviewSource.uncommitted,
  });

  /// Fetches the diff for one file (`GET /api/v1/chats/:id/review/diff`).
  Future<Result<ChatReviewFileDiff>> getReviewFileDiff(
    String id, {
    required String path,
    String? oldPath,
    ChatReviewSource source = ChatReviewSource.uncommitted,
  });

  /// Fetches the full content of one file (`GET /api/v1/chats/:id/review/file`).
  Future<Result<ChatReviewFileContent>> getReviewFileContent(
    String id, {
    required String path,
  });

  /// Adds an unsent review comment
  /// (`POST /api/v1/chats/:id/review/comments`).
  Future<Result<ChatReviewComment>> addReviewComment(
    String id,
    CreateChatReviewCommentRequest request,
  );

  /// Deletes an unsent review comment
  /// (`DELETE /api/v1/chats/:id/review/comments/:commentId`).
  Future<Result<void>> deleteReviewComment(String id, String commentId);

  /// Discards one file's uncommitted changes
  /// (`POST /api/v1/chats/:id/review/discard`).
  Future<Result<ChatReviewDiscardResult>> discardReviewFile(
    String id,
    DiscardChatReviewFileRequest request,
  );

  /// Restores a discarded file (`POST /api/v1/chats/:id/review/undo`).
  Future<Result<ChatReviewUndoResult>> undoReviewDiscard(
    String id,
    UndoChatReviewDiscardRequest request,
  );

  /// Deletes a chat (`DELETE /api/v1/chats/:id`).
  Future<Result<void>> deleteChat(String id);
}

/// [ChatsRemoteDataSource] backed by [BackendClient].
final class HttpChatsRemoteDataSource implements ChatsRemoteDataSource {
  /// Creates an HTTP chats data source using [_client].
  const new(this._client);

  static const String _basePath = '/api/v1/chats';

  final BackendClient _client;

  @override
  Future<Result<List<Chat>>> listChats({String? workspaceId}) async {
    final queryParameters = <String, String>{
      if (workspaceId != null && workspaceId.isNotEmpty)
        'workspaceId': workspaceId,
    };
    final path = Uri(
      path: _basePath,
      queryParameters: queryParameters.isEmpty ? null : queryParameters,
    ).toString();
    final result = await _client.sendJsonRequest('GET', path);
    return _decode(result, (json) => ChatListResponse.fromJson(json).items);
  }

  @override
  Future<Result<ChatPreset>> getPreset({String? workspaceId}) async {
    final queryParameters = <String, String>{
      if (workspaceId != null && workspaceId.isNotEmpty)
        'workspaceId': workspaceId,
    };
    final path = Uri(
      path: '$_basePath/preset',
      queryParameters: queryParameters.isEmpty ? null : queryParameters,
    ).toString();
    final result = await _client.sendJsonRequest('GET', path);
    return _decode(result, ChatPreset.fromJson);
  }

  @override
  Future<Result<Chat>> createChat(CreateChatRequest request) async {
    final result = await _client.sendJsonRequest(
      'POST',
      _basePath,
      body: request.toJson(),
    );
    return _decode(result, Chat.fromJson);
  }

  @override
  Future<Result<ChatDetail>> getChat(String id) async {
    final encodedId = Uri.encodeComponent(id);
    final result = await _client.sendJsonRequest(
      'GET',
      '$_basePath/$encodedId',
    );
    return _decode(result, ChatDetail.fromJson);
  }

  @override
  Future<Result<Chat>> renameChat(String id, RenameChatRequest request) async {
    final encodedId = Uri.encodeComponent(id);
    final result = await _client.sendJsonRequest(
      'PATCH',
      '$_basePath/$encodedId',
      body: request.toJson(),
    );
    return _decode(result, Chat.fromJson);
  }

  @override
  Future<Result<Chat>> updateSettings(
    String id,
    UpdateChatSettingsRequest request,
  ) async {
    final encodedId = Uri.encodeComponent(id);
    final result = await _client.sendJsonRequest(
      'PUT',
      '$_basePath/$encodedId/settings',
      body: request.toJson(),
    );
    return _decode(result, Chat.fromJson);
  }

  @override
  Future<Result<ChatTurn>> sendMessage(
    String id,
    SendChatMessageRequest request,
  ) async {
    final encodedId = Uri.encodeComponent(id);
    final result = await _client.sendJsonRequest(
      'POST',
      '$_basePath/$encodedId/messages',
      body: request.toJson(),
    );
    return _decode(result, ChatTurn.fromJson);
  }

  @override
  Future<Result<ChatSteerResult>> steerMessage(
    String id,
    SendChatMessageRequest request,
  ) async {
    final encodedId = Uri.encodeComponent(id);
    final result = await _client.sendJsonRequest(
      'POST',
      '$_basePath/$encodedId/steer',
      body: request.toJson(),
    );
    return _decode(result, ChatSteerResult.fromJson);
  }

  @override
  Future<Result<ChatQueue>> queueMessage(
    String id,
    SendChatMessageRequest request,
  ) => _queueRequest('POST', id, body: request.toJson());

  @override
  Future<Result<ChatSteerResult>> steerQueuedMessage(
    String id,
    String messageId,
  ) async {
    final encodedId = Uri.encodeComponent(id);
    final encodedMessageId = Uri.encodeComponent(messageId);
    final result = await _client.sendJsonRequest(
      'POST',
      '$_basePath/$encodedId/queue/$encodedMessageId/steer',
    );
    return _decode(result, ChatSteerResult.fromJson);
  }

  @override
  Future<Result<ChatQueue>> editQueuedMessage(
    String id,
    String messageId,
    EditQueuedMessageRequest request,
  ) => _queueRequest(
    'PUT',
    id,
    path: '/${Uri.encodeComponent(messageId)}',
    body: request.toJson(),
  );

  @override
  Future<Result<ChatQueue>> removeQueuedMessage(String id, String messageId) =>
      _queueRequest('DELETE', id, path: '/${Uri.encodeComponent(messageId)}');

  @override
  Future<Result<ChatQueue>> reorderQueue(
    String id,
    ReorderChatQueueRequest request,
  ) => _queueRequest('PUT', id, body: request.toJson());

  @override
  Future<Result<ChatQueue>> resumeQueue(String id) =>
      _queueRequest('POST', id, path: '/resume');

  Future<Result<ChatQueue>> _queueRequest(
    String method,
    String id, {
    String path = '',
    JsonMap? body,
  }) async => _decode(
    await _client.sendJsonRequest(
      method,
      '$_basePath/${Uri.encodeComponent(id)}/queue$path',
      body: body,
    ),
    ChatQueue.fromJson,
  );

  @override
  Future<Result<ChatTurn>> stopTurn(String id) async {
    final encodedId = Uri.encodeComponent(id);
    final result = await _client.sendJsonRequest(
      'POST',
      '$_basePath/$encodedId/stop',
    );
    return _decode(result, ChatTurn.fromJson);
  }

  @override
  Future<Result<ChatBackgroundShell>> stopBackgroundShell(
    String id,
    String shellId,
  ) async {
    final encodedId = Uri.encodeComponent(id);
    final encodedShellId = Uri.encodeComponent(shellId);
    final result = await _client.sendJsonRequest(
      'POST',
      '$_basePath/$encodedId/background-shells/$encodedShellId/stop',
    );
    return _decode(result, ChatBackgroundShell.fromJson);
  }

  @override
  Future<Result<ChatTurn>> retryTurn(String id, String turnId) async {
    final encodedId = Uri.encodeComponent(id);
    final result = await _client.sendJsonRequest(
      'POST',
      '$_basePath/$encodedId/turns/${Uri.encodeComponent(turnId)}/retry',
    );
    return _decode(result, ChatTurn.fromJson);
  }

  @override
  Future<Result<void>> answerPermission(
    String id,
    String requestId,
    AnswerChatPermissionRequest request,
  ) async {
    final encodedId = Uri.encodeComponent(id);
    final encodedRequestId = Uri.encodeComponent(requestId);
    final result = await _client.sendJsonRequest(
      'POST',
      '$_basePath/$encodedId/permissions/$encodedRequestId/answer',
      body: request.toJson(),
    );
    return result.map((_) {});
  }

  @override
  Future<Result<void>> answerQuestion(
    String id,
    String questionId,
    AnswerChatQuestionRequest request,
  ) async {
    final encodedId = Uri.encodeComponent(id);
    final encodedQuestionId = Uri.encodeComponent(questionId);
    final result = await _client.sendJsonRequest(
      'POST',
      '$_basePath/$encodedId/questions/$encodedQuestionId/answer',
      body: request.toJson(),
    );
    return result.map((_) {});
  }

  @override
  Future<Result<void>> answerForm(
    String id,
    String formId,
    AnswerChatFormRequest request,
  ) async {
    final result = await _client.sendJsonRequest(
      'POST',
      '$_basePath/${Uri.encodeComponent(id)}'
          '/forms/${Uri.encodeComponent(formId)}/answer',
      body: request.toJson(),
    );
    return result.map((_) {});
  }

  @override
  Future<Result<Uint8List>> getAttachment(String id, String attachmentId) =>
      _client.getBytes(
        '$_basePath/${Uri.encodeComponent(id)}'
        '/attachments/${Uri.encodeComponent(attachmentId)}',
      );

  @override
  Future<Result<Uint8List>> getToolCallImage(
    String id,
    String blockId,
    String imageId,
  ) => _client.getBytes(
    '$_basePath/${Uri.encodeComponent(id)}'
    '/tool-calls/${Uri.encodeComponent(blockId)}'
    '/images/${Uri.encodeComponent(imageId)}',
  );

  @override
  Future<Result<List<ChatAvailableCommand>>> getCommands(String id) async {
    final encodedId = Uri.encodeComponent(id);
    final result = await _client.sendJsonRequest(
      'GET',
      '$_basePath/$encodedId/commands',
    );
    return _decode(
      result,
      (json) => ChatCommandsResponse.fromJson(json).commands,
    );
  }

  @override
  Future<Result<List<ChatAvailableCommand>>> getHarnessCommands(
    HarnessId harnessId, {
    String? workspaceId,
  }) async {
    final queryParameters = <String, String>{
      'harnessId': harnessId.wireName,
      if (workspaceId != null && workspaceId.isNotEmpty)
        'workspaceId': workspaceId,
    };
    final path = Uri(
      path: '$_basePath/commands',
      queryParameters: queryParameters,
    ).toString();
    final result = await _client.sendJsonRequest('GET', path);
    return _decode(
      result,
      (json) => ChatCommandsResponse.fromJson(json).commands,
    );
  }

  @override
  Future<Result<ChatMentionsResponse>> searchMentions(
    String id, {
    String query = '',
  }) async {
    final encodedId = Uri.encodeComponent(id);
    final queryParameters = <String, String>{if (query.isNotEmpty) 'q': query};
    final path = Uri(
      path: '$_basePath/$encodedId/mentions',
      queryParameters: queryParameters.isEmpty ? null : queryParameters,
    ).toString();
    final result = await _client.sendJsonRequest('GET', path);
    return _decode(result, ChatMentionsResponse.fromJson);
  }

  @override
  Future<Result<ChatMentionsResponse>> searchWorkspaceMentions({
    String? workspaceId,
    String? worktreeId,
    String query = '',
  }) async {
    final queryParameters = <String, String>{
      if (workspaceId != null && workspaceId.isNotEmpty)
        'workspaceId': workspaceId,
      if (worktreeId != null && worktreeId.isNotEmpty) 'worktreeId': worktreeId,
      if (query.isNotEmpty) 'q': query,
    };
    final path = Uri(
      path: '$_basePath/mentions',
      queryParameters: queryParameters.isEmpty ? null : queryParameters,
    ).toString();
    final result = await _client.sendJsonRequest('GET', path);
    return _decode(result, ChatMentionsResponse.fromJson);
  }

  @override
  Future<Result<HarnessMcpServersResponse>> listMcpServers(String id) async {
    final encodedId = Uri.encodeComponent(id);
    final result = await _client.sendJsonRequest(
      'GET',
      '$_basePath/$encodedId/mcp/servers',
    );
    return _decode(result, HarnessMcpServersResponse.fromJson);
  }

  @override
  Future<Result<HarnessMcpServersResponse>> setMcpServerEnabled(
    String id,
    String serverName,
    SetMcpServerEnabledRequest request,
  ) async {
    final encodedId = Uri.encodeComponent(id);
    final encodedName = Uri.encodeComponent(serverName);
    final result = await _client.sendJsonRequest(
      'PUT',
      '$_basePath/$encodedId/mcp/servers/$encodedName',
      body: request.toJson(),
    );
    return _decode(result, HarnessMcpServersResponse.fromJson);
  }

  @override
  Future<Result<ChatReviewSummary>> getReview(
    String id, {
    ChatReviewSource source = ChatReviewSource.uncommitted,
  }) async {
    final encodedId = Uri.encodeComponent(id);
    final path = Uri(
      path: '$_basePath/$encodedId/review',
      queryParameters: <String, String>{'source': source.name},
    ).toString();
    final result = await _client.sendJsonRequest('GET', path);
    return _decode(result, ChatReviewSummary.fromJson);
  }

  @override
  Future<Result<ChatReviewFileDiff>> getReviewFileDiff(
    String id, {
    required String path,
    String? oldPath,
    ChatReviewSource source = ChatReviewSource.uncommitted,
  }) async {
    final encodedId = Uri.encodeComponent(id);
    final requestPath = Uri(
      path: '$_basePath/$encodedId/review/diff',
      queryParameters: <String, String>{
        'source': source.name,
        'path': path,
        if (oldPath != null && oldPath.isNotEmpty) 'oldPath': oldPath,
      },
    ).toString();
    final result = await _client.sendJsonRequest('GET', requestPath);
    return _decode(result, ChatReviewFileDiff.fromJson);
  }

  @override
  Future<Result<ChatReviewFileContent>> getReviewFileContent(
    String id, {
    required String path,
  }) async {
    final encodedId = Uri.encodeComponent(id);
    final requestPath = Uri(
      path: '$_basePath/$encodedId/review/file',
      queryParameters: <String, String>{'path': path},
    ).toString();
    final result = await _client.sendJsonRequest('GET', requestPath);
    return _decode(result, ChatReviewFileContent.fromJson);
  }

  @override
  Future<Result<ChatReviewComment>> addReviewComment(
    String id,
    CreateChatReviewCommentRequest request,
  ) async {
    final encodedId = Uri.encodeComponent(id);
    final result = await _client.sendJsonRequest(
      'POST',
      '$_basePath/$encodedId/review/comments',
      body: request.toJson(),
    );
    return _decode(result, ChatReviewComment.fromJson);
  }

  @override
  Future<Result<void>> deleteReviewComment(String id, String commentId) async {
    final encodedId = Uri.encodeComponent(id);
    final encodedComment = Uri.encodeComponent(commentId);
    final result = await _client.sendJsonRequest(
      'DELETE',
      '$_basePath/$encodedId/review/comments/$encodedComment',
    );
    return result.map((_) {});
  }

  @override
  Future<Result<ChatReviewDiscardResult>> discardReviewFile(
    String id,
    DiscardChatReviewFileRequest request,
  ) async {
    final encodedId = Uri.encodeComponent(id);
    final result = await _client.sendJsonRequest(
      'POST',
      '$_basePath/$encodedId/review/discard',
      body: request.toJson(),
    );
    return _decode(result, ChatReviewDiscardResult.fromJson);
  }

  @override
  Future<Result<ChatReviewUndoResult>> undoReviewDiscard(
    String id,
    UndoChatReviewDiscardRequest request,
  ) async {
    final encodedId = Uri.encodeComponent(id);
    final result = await _client.sendJsonRequest(
      'POST',
      '$_basePath/$encodedId/review/undo',
      body: request.toJson(),
    );
    return _decode(result, ChatReviewUndoResult.fromJson);
  }

  @override
  Future<Result<void>> deleteChat(String id) async {
    final encodedId = Uri.encodeComponent(id);
    final result = await _client.sendJsonRequest(
      'DELETE',
      '$_basePath/$encodedId',
    );
    return result.map((_) {});
  }

  Result<T> _decode<T>(
    Result<JsonMap> result,
    T Function(JsonMap json) parser,
  ) {
    return result.flatMap((json) {
      try {
        return Success<T>(parser(json));
      } on FormatException catch (error) {
        return FailureResult<T>(
          BackendFailure('Invalid chat payload: ${error.message}'),
        );
      }
    });
  }
}
