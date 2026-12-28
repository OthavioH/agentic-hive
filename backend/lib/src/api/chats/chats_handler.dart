import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_mention_search.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_review_discard_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_review_service.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_service.dart';
import 'package:agentic_hive_backend/src/http/failure_response.dart';
import 'package:agentic_hive_backend/src/http/json_response.dart';
import 'package:agentic_hive_backend/src/http/request_context.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

/// HTTP handler for the `/api/v1/chats` routes.
final class ChatsHandler {
  /// Creates a handler backed by [_service] and optional [_reviewService].
  new({
    required this._service,
    this._reviewService,
    this._discardService,
    Handler? notFound,
  }) {
    _router = (notFound == null ? Router() : Router(notFoundHandler: notFound))
      ..get('/', _list)
      ..get('/preset', _preset)
      ..get('/commands', _commandsForHarness)
      ..get('/mentions', _mentionsForWorkspace)
      ..post('/', _create)
      ..get('/<id>', _getById)
      ..get('/<id>/commands', _commandsForChat)
      ..get('/<id>/mentions', _mentionsForChat)
      ..get('/<id>/review', _getReview)
      ..get('/<id>/review/diff', _getReviewDiff)
      ..get('/<id>/review/file', _getReviewFile)
      ..post('/<id>/review/comments', _addReviewComment)
      ..patch('/<id>/review/comments/<commentId>', _updateReviewComment)
      ..delete('/<id>/review/comments/<commentId>', _deleteReviewComment)
      ..post('/<id>/review/discard', _discardReviewFile)
      ..post('/<id>/review/undo', _undoReviewDiscard)
      ..patch('/<id>', _rename)
      ..put('/<id>/settings', _updateSettings)
      ..post('/<id>/messages', _sendMessage)
      ..post('/<id>/steer', _steer)
      ..post('/<id>/queue', _enqueue)
      ..put('/<id>/queue', _reorderQueue)
      ..post('/<id>/queue/resume', _resumeQueue)
      ..put('/<id>/queue/<messageId>', _editQueued)
      ..post('/<id>/queue/<messageId>/steer', _steerQueued)
      ..delete('/<id>/queue/<messageId>', _removeQueued)
      ..post('/<id>/stop', _stop)
      ..post('/<id>/background-shells/<shellId>/stop', _stopBackgroundShell)
      ..post('/<id>/turns/<turnId>/retry', _retry)
      ..post('/<id>/permissions/<requestId>/answer', _answerPermission)
      ..post('/<id>/questions/<questionId>/answer', _answerQuestion)
      ..post('/<id>/forms/<formId>/answer', _answerForm)
      ..get('/<id>/attachments/<attachmentId>', _attachment)
      ..get('/<id>/tool-calls/<blockId>/images/<imageId>', _toolCallImage)
      ..get('/<id>/mcp/servers', _listMcpServers)
      ..put('/<id>/mcp/servers/<name>', _setMcpServerEnabled)
      ..get('/<id>/skills', _listSkills)
      ..put('/<id>/skills/<skillId>', _setSkillEnabled)
      ..post('/<id>/skills/<skillId>/open', _openSkill)
      ..delete('/<id>', _delete);
  }

  /// Maximum request body size for `POST /api/v1/chats/<id>/messages` and
  /// `POST /api/v1/chats/<id>/queue`: base64 of 25 MiB plus 1 MiB for message
  /// text and JSON overhead.
  static const int maxSendMessageBodyBytes =
      (ChatAttachmentLimits.maxTotalBytes + 2) ~/ 3 * 4 + 1024 * 1024;

  final ChatService _service;
  final ChatReviewService? _reviewService;
  final ChatReviewDiscardService? _discardService;
  late final Router _router;

  /// Dispatches one request under `/api/v1/chats`.
  Future<Response> call(Request request) => _router.call(request);

  Future<Response> _list(Request request) async {
    final result = await _service.list(
      workspaceId: _optionalQuery(request, 'workspaceId'),
    );
    return switch (result) {
      Success<List<Chat>>(:final value) => jsonResponse(
        200,
        ChatListResponse(items: value),
      ),
      FailureResult<List<Chat>>(:final failure) => failureResponse(
        request,
        failure,
      ),
    };
  }

  Future<Response> _preset(Request request) async => _mapResult(
    request,
    await _service.preset(workspaceId: _optionalQuery(request, 'workspaceId')),
    200,
  );

  Future<Response> _commandsForHarness(Request request) async {
    final rawHarness = _optionalQuery(request, 'harnessId');
    final harnessId = rawHarness == null
        ? null
        : HarnessId.tryParse(rawHarness);
    if (harnessId == null) {
      return errorResponse(
        request,
        400,
        code: ApiErrorCode.badRequest,
        message: 'Query parameter "harnessId" is missing or invalid.',
      );
    }
    return _mapResult(
      request,
      await _service.listHarnessCommands(
        harnessId: harnessId,
        workspaceId: _optionalQuery(request, 'workspaceId'),
      ),
      200,
    );
  }

  Future<Response> _commandsForChat(Request request, String id) async =>
      _mapResult(request, await _service.listCommands(id), 200);

  Future<Response> _mentionsForWorkspace(Request request) async {
    final limit = _parseMentionLimit(request);
    if (limit.error != null) return limit.error!;
    return _mapResult(
      request,
      await _service.searchWorkspaceMentions(
        workspaceId: _optionalQuery(request, 'workspaceId'),
        worktreeId: _optionalQuery(request, 'worktreeId'),
        query: _optionalQuery(request, 'q') ?? '',
        limit: limit.value!,
      ),
      200,
    );
  }

  Future<Response> _mentionsForChat(Request request, String id) async {
    final limit = _parseMentionLimit(request);
    if (limit.error != null) return limit.error!;
    return _mapResult(
      request,
      await _service.searchMentions(
        id,
        query: _optionalQuery(request, 'q') ?? '',
        limit: limit.value!,
      ),
      200,
    );
  }

  ({int? value, Response? error}) _parseMentionLimit(Request request) {
    final raw = _optionalQuery(request, 'limit');
    if (raw == null) {
      return (value: ChatMentionSearch.defaultLimit, error: null);
    }
    final parsed = int.tryParse(raw);
    if (parsed == null || parsed <= 0) {
      return (
        value: null,
        error: errorResponse(
          request,
          400,
          code: ApiErrorCode.badRequest,
          message: 'Query parameter "limit" must be a positive integer.',
        ),
      );
    }
    return (value: parsed.clamp(1, ChatMentionSearch.maxLimit), error: null);
  }

  Future<Response> _getReview(Request request, String id) async {
    final reviewService = _reviewService;
    if (reviewService == null) {
      return errorResponse(
        request,
        404,
        code: ApiErrorCode.notFound,
        message: 'Review panel is not enabled.',
      );
    }
    final source = _parseReviewSource(request);
    if (source.error != null) return source.error!;
    return _mapResult(
      request,
      await reviewService.getSummary(id, source: source.value!),
      200,
    );
  }

  Future<Response> _getReviewDiff(Request request, String id) async {
    final reviewService = _reviewService;
    if (reviewService == null) {
      return errorResponse(
        request,
        404,
        code: ApiErrorCode.notFound,
        message: 'Review panel is not enabled.',
      );
    }
    final source = _parseReviewSource(request);
    if (source.error != null) return source.error!;
    final path = _optionalQuery(request, 'path');
    if (path == null) {
      return errorResponse(
        request,
        400,
        code: ApiErrorCode.badRequest,
        message: 'Query parameter "path" is required.',
      );
    }
    return _mapResult(
      request,
      await reviewService.getFileDiff(
        id,
        path: path,
        oldPath: _optionalQuery(request, 'oldPath'),
        source: source.value!,
      ),
      200,
    );
  }

  Future<Response> _getReviewFile(Request request, String id) async {
    final reviewService = _reviewService;
    if (reviewService == null) {
      return errorResponse(
        request,
        404,
        code: ApiErrorCode.notFound,
        message: 'Review panel is not enabled.',
      );
    }
    final path = _optionalQuery(request, 'path');
    if (path == null) {
      return errorResponse(
        request,
        400,
        code: ApiErrorCode.badRequest,
        message: 'Query parameter "path" is required.',
      );
    }
    return _mapResult(
      request,
      await reviewService.getFileContent(id, path: path),
      200,
    );
  }

  Future<Response> _discardReviewFile(Request request, String id) async {
    final service = _discardService;
    if (service == null) {
      return errorResponse(
        request,
        404,
        code: ApiErrorCode.notFound,
        message: 'Review panel is not enabled.',
      );
    }
    final parsed = await _readBody(
      request,
      DiscardChatReviewFileRequest.fromJson,
    );
    if (parsed.error != null) return parsed.error!;
    return _mapResult(request, await service.discard(id, parsed.value!), 200);
  }

  Future<Response> _undoReviewDiscard(Request request, String id) async {
    final service = _discardService;
    if (service == null) {
      return errorResponse(
        request,
        404,
        code: ApiErrorCode.notFound,
        message: 'Review panel is not enabled.',
      );
    }
    final parsed = await _readBody(
      request,
      UndoChatReviewDiscardRequest.fromJson,
    );
    if (parsed.error != null) return parsed.error!;
    return _mapResult(request, await service.undo(id, parsed.value!), 200);
  }

  ({ChatReviewSource? value, Response? error}) _parseReviewSource(
    Request request,
  ) {
    final raw = _optionalQuery(request, 'source');
    if (raw == null) {
      return (value: ChatReviewSource.uncommitted, error: null);
    }
    for (final value in ChatReviewSource.values) {
      if (value.name == raw) return (value: value, error: null);
    }
    return (
      value: null,
      error: errorResponse(
        request,
        400,
        code: ApiErrorCode.badRequest,
        message: 'Query parameter "source" is invalid.',
      ),
    );
  }

  Future<Response> _addReviewComment(Request request, String id) async {
    final parsed = await _readBody(
      request,
      CreateChatReviewCommentRequest.fromJson,
    );
    if (parsed.error != null) return parsed.error!;
    return _mapResult(
      request,
      await _service.addReviewComment(id, parsed.value!),
      201,
    );
  }

  Future<Response> _updateReviewComment(
    Request request,
    String id,
    String commentId,
  ) async {
    final parsed = await _readBody(
      request,
      UpdateChatReviewCommentRequest.fromJson,
    );
    if (parsed.error != null) return parsed.error!;
    return _mapResult(
      request,
      await _service.updateReviewComment(id, commentId, parsed.value!),
      200,
    );
  }

  Future<Response> _deleteReviewComment(
    Request request,
    String id,
    String commentId,
  ) async => switch (await _service.deleteReviewComment(id, commentId)) {
    Success<void>() => jsonResponse(200, {'id': commentId, 'deleted': true}),
    FailureResult<void>(:final failure) => failureResponse(request, failure),
  };

  Future<Response> _create(Request request) async {
    final parsed = await _readBody(request, CreateChatRequest.fromJson);
    if (parsed.error != null) return parsed.error!;
    return _mapResult(request, await _service.create(parsed.value!), 201);
  }

  Future<Response> _getById(Request request, String id) async =>
      _mapResult(request, await _service.get(id), 200);

  Future<Response> _rename(Request request, String id) async {
    final parsed = await _readBody(request, RenameChatRequest.fromJson);
    if (parsed.error != null) return parsed.error!;
    return _mapResult(request, await _service.rename(id, parsed.value!), 200);
  }

  Future<Response> _updateSettings(Request request, String id) async {
    final parsed = await _readBody(request, UpdateChatSettingsRequest.fromJson);
    if (parsed.error != null) return parsed.error!;
    return _mapResult(
      request,
      await _service.updateSettings(id, parsed.value!),
      200,
    );
  }

  Future<Response> _sendMessage(Request request, String id) async {
    final parsed = await _readBody(
      request,
      SendChatMessageRequest.fromJson,
      maxBytes: maxSendMessageBodyBytes,
    );
    if (parsed.error != null) return parsed.error!;
    return _mapResult(
      request,
      await _service.sendMessage(id, parsed.value!),
      202,
    );
  }

  Future<Response> _steer(Request request, String id) async {
    final parsed = await _readBody(
      request,
      SendChatMessageRequest.fromJson,
      maxBytes: maxSendMessageBodyBytes,
    );
    if (parsed.error != null) return parsed.error!;
    return _mapResult(request, await _service.steer(id, parsed.value!), 202);
  }

  Future<Response> _enqueue(Request request, String id) async {
    final parsed = await _readBody(
      request,
      SendChatMessageRequest.fromJson,
      maxBytes: maxSendMessageBodyBytes,
    );
    if (parsed.error != null) return parsed.error!;
    return _mapResult(
      request,
      await _service.queue.add(id, parsed.value!),
      202,
    );
  }

  Future<Response> _reorderQueue(Request request, String id) async {
    final parsed = await _readBody(request, ReorderChatQueueRequest.fromJson);
    if (parsed.error != null) return parsed.error!;
    return _mapResult(
      request,
      await _service.queue.reorder(id, parsed.value!),
      200,
    );
  }

  Future<Response> _resumeQueue(Request request, String id) async =>
      _mapResult(request, await _service.queue.resume(id), 200);

  Future<Response> _editQueued(
    Request request,
    String id,
    String messageId,
  ) async {
    final parsed = await _readBody(request, EditQueuedMessageRequest.fromJson);
    if (parsed.error != null) return parsed.error!;
    return _mapResult(
      request,
      await _service.queue.edit(id, messageId, parsed.value!),
      200,
    );
  }

  Future<Response> _removeQueued(
    Request request,
    String id,
    String messageId,
  ) async =>
      _mapResult(request, await _service.queue.remove(id, messageId), 200);

  Future<Response> _steerQueued(
    Request request,
    String id,
    String messageId,
  ) async =>
      _mapResult(request, await _service.queue.steer(id, messageId), 202);

  Future<Response> _stop(Request request, String id) async =>
      _mapResult(request, await _service.stop(id), 200);

  Future<Response> _stopBackgroundShell(
    Request request,
    String id,
    String shellId,
  ) async {
    final decodedShellId = decodePathSegment(shellId);
    if (decodedShellId == null) {
      return errorResponse(
        request,
        400,
        code: ApiErrorCode.badRequest,
        message: 'Invalid background shell id encoding.',
      );
    }
    return _mapResult(
      request,
      await _service.stopBackgroundShell(id, decodedShellId),
      200,
    );
  }

  Future<Response> _retry(Request request, String id, String turnId) async =>
      _mapResult(request, await _service.retry(id, turnId), 202);

  Future<Response> _answerPermission(
    Request request,
    String id,
    String requestId,
  ) async {
    final parsed = await _readBody(
      request,
      AnswerChatPermissionRequest.fromJson,
    );
    if (parsed.error != null) return parsed.error!;
    final result = await _service.answerPermission(
      id,
      requestId,
      parsed.value!,
    );
    return switch (result) {
      Success<void>() => jsonResponse(200, {'resolved': true}),
      FailureResult<void>(:final failure) => failureResponse(request, failure),
    };
  }

  Future<Response> _answerQuestion(
    Request request,
    String id,
    String questionId,
  ) async {
    final parsed = await _readBody(request, AnswerChatQuestionRequest.fromJson);
    if (parsed.error != null) return parsed.error!;
    final result = await _service.answerQuestion(id, questionId, parsed.value!);
    return switch (result) {
      Success<void>() => jsonResponse(200, {'resolved': true}),
      FailureResult<void>(:final failure) => failureResponse(request, failure),
    };
  }

  Future<Response> _answerForm(
    Request request,
    String id,
    String formId,
  ) async {
    final parsed = await _readBody(request, AnswerChatFormRequest.fromJson);
    if (parsed.error != null) return parsed.error!;
    final result = await _service.answerForm(id, formId, parsed.value!);
    return switch (result) {
      Success<void>() => jsonResponse(200, {'resolved': true}),
      FailureResult<void>(:final failure) => failureResponse(request, failure),
    };
  }

  /// Handles `POST /api/v1/internal/chats/<chatId>/ask-human`.
  Future<Response> askHuman(Request request, String chatId) async {
    final parsed = await _readBody(request, (json) => json);
    if (parsed.error != null) return parsed.error!;
    final result = await _service.askHuman(chatId, parsed.value!);
    return switch (result) {
      Success<String>(:final value) => jsonResponse(200, {'answer': value}),
      FailureResult<String>(:final failure) => failureResponse(
        request,
        failure,
      ),
    };
  }

  Future<Response> _attachment(
    Request request,
    String id,
    String attachmentId,
  ) async {
    final result = await _service.attachmentFile(id, attachmentId);
    return switch (result) {
      Success<({ChatAttachment attachment, String path})>(:final value) =>
        Response.ok(
          File(value.path).openRead(),
          headers: {
            'content-type': value.attachment.mimeType,
            'content-length': '${value.attachment.sizeBytes}',
          },
        ),
      FailureResult<({ChatAttachment attachment, String path})>(
        :final failure,
      ) =>
        failureResponse(request, failure),
    };
  }

  Future<Response> _toolCallImage(
    Request request,
    String id,
    String blockId,
    String imageId,
  ) async {
    final result = await _service.toolCallImage(id, blockId, imageId);
    return switch (result) {
      Success<({Uint8List bytes, String mimeType})>(:final value) =>
        Response.ok(
          value.bytes,
          headers: {
            'content-type': value.mimeType,
            'content-length': '${value.bytes.length}',
            'x-content-type-options': 'nosniff',
          },
        ),
      FailureResult<({Uint8List bytes, String mimeType})>(:final failure) =>
        failureResponse(request, failure),
    };
  }

  Future<Response> _listMcpServers(Request request, String id) async =>
      _mapResult(request, await _service.listMcpServers(id), 200);

  Future<Response> _setMcpServerEnabled(
    Request request,
    String id,
    String name,
  ) async {
    final decodedName = decodePathSegment(name);
    if (decodedName == null) {
      return errorResponse(
        request,
        400,
        code: ApiErrorCode.badRequest,
        message: 'Invalid MCP server name encoding.',
      );
    }
    final parsed = await _readBody(
      request,
      SetMcpServerEnabledRequest.fromJson,
    );
    if (parsed.error != null) return parsed.error!;
    return _mapResult(
      request,
      await _service.setMcpServerEnabled(id, decodedName, parsed.value!),
      200,
    );
  }

  Future<Response> _listSkills(Request request, String id) async =>
      _mapResult(request, await _service.listSkills(id), 200);

  Future<Response> _setSkillEnabled(
    Request request,
    String id,
    String skillId,
  ) async {
    final parsed = await _readBody(request, SetSkillEnabledRequest.fromJson);
    if (parsed.error != null) return parsed.error!;
    return _mapResult(
      request,
      await _service.setSkillEnabled(id, skillId, parsed.value!),
      200,
    );
  }

  Future<Response> _openSkill(
    Request request,
    String id,
    String skillId,
  ) async {
    final parsed = await _readBody(request, OpenSkillRequest.fromJson);
    if (parsed.error != null) return parsed.error!;
    return switch (await _service.openSkill(id, skillId, parsed.value!)) {
      Success<void>() => jsonResponse(200, {'opened': true}),
      FailureResult<void>(:final failure) => failureResponse(request, failure),
    };
  }

  Future<Response> _delete(Request request, String id) async {
    final result = await _service.delete(id);
    return switch (result) {
      Success<void>() => jsonResponse(200, {'id': id, 'deleted': true}),
      FailureResult<void>(:final failure) => failureResponse(request, failure),
    };
  }

  String? _optionalQuery(Request request, String name) {
    final value = request.url.queryParameters[name];
    return (value == null || value.isEmpty) ? null : value;
  }

  Response _mapResult<T>(Request request, Result<T> result, int okStatus) =>
      switch (result) {
        Success<T>(:final value) => jsonResponse(okStatus, value),
        FailureResult<T>(:final failure) => failureResponse(request, failure),
      };

  Future<({T? value, Response? error})> _readBody<T>(
    Request request,
    T Function(JsonMap) fromJson, {
    int? maxBytes,
  }) async {
    final String raw;
    if (maxBytes == null) {
      raw = await request.readAsString();
    } else {
      final contentLength = request.contentLength;
      if (contentLength != null && contentLength > maxBytes) {
        return (
          value: null,
          error: errorResponse(
            request,
            400,
            code: ApiErrorCode.badRequest,
            message: 'Request body exceeds $maxBytes bytes.',
          ),
        );
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in request.read()) {
        if (builder.length + chunk.length > maxBytes) {
          return (
            value: null,
            error: errorResponse(
              request,
              400,
              code: ApiErrorCode.badRequest,
              message: 'Request body exceeds $maxBytes bytes.',
            ),
          );
        }
        builder.add(chunk);
      }
      try {
        raw = utf8.decode(builder.takeBytes());
      } on FormatException catch (e) {
        return (
          value: null,
          error: errorResponse(
            request,
            400,
            code: ApiErrorCode.badRequest,
            message: e.message,
          ),
        );
      }
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) {
        return (
          value: null,
          error: errorResponse(
            request,
            400,
            code: ApiErrorCode.badRequest,
            message: 'Request body must be a JSON object.',
          ),
        );
      }
      return (value: fromJson(decoded), error: null);
    } on FormatException catch (e) {
      return (
        value: null,
        error: errorResponse(
          request,
          400,
          code: ApiErrorCode.badRequest,
          message: e.message,
        ),
      );
    }
  }
}
