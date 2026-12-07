import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_service.dart';
import 'package:agentic_hive_backend/src/http/failure_response.dart';
import 'package:agentic_hive_backend/src/http/json_response.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

/// HTTP handler for the `/api/v1/chats` routes.
final class ChatsHandler {
  /// Creates a handler backed by [_service].
  new({required this._service, Handler? notFound}) {
    _router = (notFound == null ? Router() : Router(notFoundHandler: notFound))
      ..get('/', _list)
      ..get('/preset', _preset)
      ..post('/', _create)
      ..get('/<id>', _getById)
      ..patch('/<id>', _rename)
      ..put('/<id>/settings', _updateSettings)
      ..post('/<id>/messages', _sendMessage)
      ..post('/<id>/stop', _stop)
      ..post('/<id>/retry', _retry)
      ..get('/<id>/attachments/<attachmentId>', _attachment)
      ..delete('/<id>', _delete);
  }

  final ChatService _service;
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
    final parsed = await _readBody(request, SendChatMessageRequest.fromJson);
    if (parsed.error != null) return parsed.error!;
    return _mapResult(
      request,
      await _service.sendMessage(id, parsed.value!),
      202,
    );
  }

  Future<Response> _stop(Request request, String id) async =>
      _mapResult(request, await _service.stop(id), 200);

  Future<Response> _retry(Request request, String id) async =>
      _mapResult(request, await _service.retry(id), 202);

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
    T Function(JsonMap) fromJson,
  ) async {
    final raw = await request.readAsString();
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
