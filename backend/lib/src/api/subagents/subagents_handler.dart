import 'dart:convert';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/subagents/subagent_owner.dart';
import 'package:agentic_hive_backend/src/domain/subagents/subagent_service.dart';
import 'package:agentic_hive_backend/src/http/failure_response.dart';
import 'package:agentic_hive_backend/src/http/json_response.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:shelf/shelf.dart';

/// HTTP handlers for hive subagents (public UI endpoints and internal
/// `hive-mcp` tool endpoints, ADR 0052).
final class SubagentsHandler {
  /// Creates a [SubagentsHandler].
  const new({required this._service});

  final SubagentService _service;

  /// `GET /api/v1/subagents/<id>`
  Future<Response> getDetail(Request request, String id) async {
    final result = await _service.getDetail(Uri.decodeComponent(id));
    return result.fold<Response>(
      onSuccess: (detail) => jsonResponse(200, detail.toJson()),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }

  /// `POST /api/v1/subagents/<id>/stop`
  Future<Response> stop(Request request, String id) async {
    final result = await _service.stopById(Uri.decodeComponent(id));
    return result.fold<Response>(
      onSuccess: (subagent) => jsonResponse(200, subagent.toJson()),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }

  /// `POST /api/v1/subagents/<id>/permissions/<requestId>/answer`
  Future<Response> answerPermission(
    Request request,
    String id,
    String requestId,
  ) async {
    final decoded = await _decodeJsonObject(request);
    if (decoded.error != null) return decoded.error!;
    final AnswerChatPermissionRequest req;
    try {
      req = AnswerChatPermissionRequest.fromJson(decoded.json!);
    } on FormatException catch (e) {
      return errorResponse(
        request,
        400,
        code: ApiErrorCode.badRequest,
        message: e.message,
      );
    }
    final result = _service.answerPermission(
      Uri.decodeComponent(id),
      Uri.decodeComponent(requestId),
      req.optionId,
    );
    return result.fold<Response>(
      onSuccess: (_) => jsonResponse(200, const <String, Object?>{'ok': true}),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }

  /// `GET /api/v1/runs/<runId>/subagents`
  Future<Response> listForRun(Request request, String runId) async {
    final nodeId = request.url.queryParameters['nodeId'];
    final attemptRaw = request.url.queryParameters['attempt'];
    int? attempt;
    if (attemptRaw != null && attemptRaw.isNotEmpty) {
      attempt = int.tryParse(attemptRaw);
      if (attempt == null || attempt < 1) {
        return errorResponse(
          request,
          400,
          code: ApiErrorCode.badRequest,
          message: 'attempt must be a positive integer.',
        );
      }
    }
    final result = await _service.listForRun(
      Uri.decodeComponent(runId),
      nodeId: nodeId == null || nodeId.isEmpty ? null : nodeId,
      attempt: attempt,
    );
    return result.fold<Response>(
      onSuccess: (items) =>
          jsonResponse(200, SubagentListResponse(items: items).toJson()),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }

  /// `POST /api/v1/internal/chats/<chatId>/subagents/tools/<toolName>`
  Future<Response> chatTool(Request request, String chatId, String toolName) =>
      _dispatchOwnerTool(
        request,
        ChatSubagentOwner(Uri.decodeComponent(chatId)),
        Uri.decodeComponent(toolName),
      );

  /// `POST /api/v1/internal/runs/<runId>/nodes/<nodeId>/attempts/<attempt>/subagents/tools/<toolName>`
  Future<Response> runNodeTool(
    Request request,
    String runId,
    String nodeId,
    String attemptRaw,
    String toolName,
  ) async {
    final attempt = int.tryParse(attemptRaw);
    if (attempt == null || attempt < 1) {
      return errorResponse(
        request,
        400,
        code: ApiErrorCode.badRequest,
        message: 'attempt must be a positive integer.',
      );
    }
    return await _dispatchOwnerTool(
      request,
      RunNodeSubagentOwner(
        runId: Uri.decodeComponent(runId),
        nodeId: Uri.decodeComponent(nodeId),
        attempt: attempt,
      ),
      Uri.decodeComponent(toolName),
    );
  }

  /// `POST /api/v1/internal/subagents/<subagentId>/tools/<toolName>`
  Future<Response> workerTool(
    Request request,
    String subagentId,
    String toolName,
  ) async {
    final decoded = await _decodeJsonObject(request, allowEmpty: true);
    if (decoded.error != null) return decoded.error!;
    final args = decoded.json!;
    final id = Uri.decodeComponent(subagentId);
    final tool = Uri.decodeComponent(toolName);

    final Result<String> result;
    switch (tool) {
      case 'message_parent':
        final message = args['message'];
        if (message is! String) {
          return errorResponse(
            request,
            400,
            code: ApiErrorCode.badRequest,
            message: '"message" must be a string.',
          );
        }
        final expectReply = args['expect_reply'];
        if (expectReply != null && expectReply is! bool) {
          return errorResponse(
            request,
            400,
            code: ApiErrorCode.badRequest,
            message: '"expect_reply" must be a boolean.',
          );
        }
        result = await _service.handleMessageParent(
          id,
          message: message,
          expectReply: (expectReply as bool?) ?? false,
        );
      case 'finish_subagent':
        final answer = args['answer'];
        if (answer is! String) {
          return errorResponse(
            request,
            400,
            code: ApiErrorCode.badRequest,
            message: '"answer" must be a string.',
          );
        }
        result = _service.handleFinish(id, answer: answer);
      default:
        result = const FailureResult(
          ValidationFailure(
            'A subagent cannot start or manage subagents. Use `message_parent` '
            'and `finish_subagent` instead.',
          ),
        );
    }

    return result.fold<Response>(
      onSuccess: (text) =>
          jsonResponse(200, McpToolCallResponse(text: text).toJson()),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }

  Future<Response> _dispatchOwnerTool(
    Request request,
    SubagentOwner owner,
    String toolName,
  ) async {
    final decoded = await _decodeJsonObject(request, allowEmpty: true);
    if (decoded.error != null) return decoded.error!;
    final args = decoded.json!;

    final Result<String> result;
    switch (toolName) {
      case 'list_subagent_options':
        result = await _service.listOptions(owner);
      case 'start_subagent':
        final name = args['name'];
        final task = args['task'];
        final harness = args['harness'];
        if (name is! String || task is! String || harness is! String) {
          return errorResponse(
            request,
            400,
            code: ApiErrorCode.badRequest,
            message: '"name", "task", and "harness" are required strings.',
          );
        }
        result = await _service.start(
          owner,
          StartSubagentInput(
            name: name,
            task: task,
            harness: harness,
            model: args['model'] as String?,
            effort: args['effort'] as String?,
            agent: args['agent'] as String?,
            folder: (args['folder'] as String?) ?? 'same',
            mode: (args['mode'] as String?) ?? 'wait',
          ),
        );
      case 'wait_subagents':
        List<String>? names;
        if (args['names'] != null) {
          final rawNames = args['names'];
          if (rawNames is! List || rawNames.any((e) => e is! String)) {
            return errorResponse(
              request,
              400,
              code: ApiErrorCode.badRequest,
              message: '"names" must be a list of subagent name strings.',
            );
          }
          names = rawNames.cast<String>();
        }
        final waitFor = (args['wait_for'] as String?) ?? 'all';
        result = await _service.wait(owner, names: names, waitFor: waitFor);
      case 'message_subagent':
        final name = args['name'];
        final message = args['message'];
        if (name is! String || message is! String) {
          return errorResponse(
            request,
            400,
            code: ApiErrorCode.badRequest,
            message: '"name" and "message" are required strings.',
          );
        }
        result = await _service.messageSubagent(
          owner,
          name: name,
          message: message,
        );
      case 'list_subagents':
        result = await _service.listFormatted(owner);
      case 'stop_subagent':
        final name = args['name'];
        if (name is! String) {
          return errorResponse(
            request,
            400,
            code: ApiErrorCode.badRequest,
            message: '"name" is a required string.',
          );
        }
        result = await _service.stopByName(owner, name);
      case 'remove_subagent_worktree':
        final name = args['name'];
        if (name is! String) {
          return errorResponse(
            request,
            400,
            code: ApiErrorCode.badRequest,
            message: '"name" is a required string.',
          );
        }
        result = await _service.removeWorktree(owner, name);
      default:
        result = FailureResult(
          NotFoundFailure('Unknown subagent tool "$toolName".'),
        );
    }

    return result.fold<Response>(
      onSuccess: (text) =>
          jsonResponse(200, McpToolCallResponse(text: text).toJson()),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }

  Future<({Map<String, Object?>? json, Response? error})> _decodeJsonObject(
    Request request, {
    bool allowEmpty = false,
  }) async {
    final body = await request.readAsString();
    if (body.trim().isEmpty) {
      if (allowEmpty) {
        return (json: const <String, Object?>{}, error: null);
      }
      return (
        json: null,
        error: errorResponse(
          request,
          400,
          code: ApiErrorCode.badRequest,
          message: 'Request body must be a JSON object.',
        ),
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException catch (e) {
      return (
        json: null,
        error: errorResponse(
          request,
          400,
          code: ApiErrorCode.badRequest,
          message: 'Invalid JSON body: ${e.message}',
        ),
      );
    }
    if (decoded is! Map<String, Object?>) {
      return (
        json: null,
        error: errorResponse(
          request,
          400,
          code: ApiErrorCode.badRequest,
          message: 'Request body must be a JSON object.',
        ),
      );
    }
    return (json: decoded, error: null);
  }
}
