import 'dart:convert';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/domain/result_contract/human_pause_gateway.dart';
import 'package:agentic_hive_backend/src/domain/result_contract/result_contract_coordinator.dart';
import 'package:agentic_hive_backend/src/http/failure_response.dart';
import 'package:agentic_hive_backend/src/http/json_response.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:shelf/shelf.dart';

/// Internal HTTP handlers for `hive-mcp` tool forwarding over the Unix domain
/// socket.
final class ResultContractHandler {
  /// Creates a handler backed by a coordinator and a human pause gateway.
  const new({required this._coordinator, required this._humanPauseGateway});

  final ResultContractCoordinator _coordinator;
  final HumanPauseGateway _humanPauseGateway;

  /// `POST /api/v1/internal/runs/<runId>/nodes/<nodeId>/attempts/<attempt>/report-result`
  Future<Response> reportResult(
    Request request,
    String runId,
    String nodeId,
    String attemptRaw,
  ) async {
    final parsed = _parseAttemptContext(request, runId, nodeId, attemptRaw);
    if (parsed.error != null) return parsed.error!;
    final ctx = parsed.context!;

    final decoded = await _decodeJsonObject(request);
    if (decoded.error != null) return decoded.error!;

    final result = _coordinator.submitMcpReport(
      runId: ctx.runId,
      nodeId: ctx.nodeId,
      attempt: ctx.attempt,
      payload: decoded.json!,
    );
    return result.fold<Response>(
      onSuccess: (report) => jsonResponse(200, <String, Object?>{
        'accepted': true,
        'status': report.status.name,
      }),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }

  /// `POST /api/v1/internal/runs/<runId>/nodes/<nodeId>/attempts/<attempt>/ask-human`
  Future<Response> askHuman(
    Request request,
    String runId,
    String nodeId,
    String attemptRaw,
  ) async {
    final parsed = _parseAttemptContext(request, runId, nodeId, attemptRaw);
    if (parsed.error != null) return parsed.error!;
    final ctx = parsed.context!;

    if (!_coordinator.isAttemptRegistered(
      runId: ctx.runId,
      nodeId: ctx.nodeId,
      attempt: ctx.attempt,
    )) {
      return failureResponse(
        request,
        NotFoundFailure(
          'No active node attempt for run "${ctx.runId}", '
          'node "${ctx.nodeId}", attempt ${ctx.attempt}.',
        ),
      );
    }

    final decoded = await _decodeJsonObject(request);
    if (decoded.error != null) return decoded.error!;

    final parsedQuestions = _parseQuestions(decoded.json!);
    if (parsedQuestions.error != null) {
      return errorResponse(
        request,
        400,
        code: ApiErrorCode.badRequest,
        message: parsedQuestions.error!,
      );
    }

    final result = await _humanPauseGateway.requestHumanAnswer(
      runId: ctx.runId,
      nodeId: ctx.nodeId,
      attempt: ctx.attempt,
      questions: parsedQuestions.questions!,
    );
    return result.fold<Response>(
      onSuccess: (answer) =>
          jsonResponse(200, <String, Object?>{'answer': answer}),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }

  static ({List<Question>? questions, String? error}) _parseQuestions(
    Map<String, Object?> json,
  ) {
    final hasNew = json['questions'] != null;
    final hasLegacy = json['question'] != null || json['options'] != null;
    if (hasNew && hasLegacy) {
      return (
        questions: null,
        error:
            'Send either "questions" or the legacy "question"/"options", '
            'not both.',
      );
    }
    if (!hasNew && !hasLegacy) {
      return (
        questions: null,
        error:
            '"questions" is required: a list of 1 to 10 '
            '{question, suggestions?} objects (or the legacy "question" '
            'string).',
      );
    }

    if (hasNew) {
      final rawQuestions = json['questions'];
      if (rawQuestions is! List) {
        return (
          questions: null,
          error:
              '"questions" must be a list of 1 to 10 '
              '{question, suggestions?} objects.',
        );
      }
      if (rawQuestions.isEmpty || rawQuestions.length > 10) {
        return (
          questions: null,
          error:
              '"questions" must contain 1 to 10 items '
              '(got ${rawQuestions.length}).',
        );
      }

      final questions = <Question>[];
      for (var i = 0; i < rawQuestions.length; i++) {
        final item = rawQuestions[i];
        final prefix = 'questions[${i + 1}]';
        if (item is! Map) {
          return (
            questions: null,
            error: '$prefix must be an object with a "question" string.',
          );
        }
        final q = item['question'];
        if (q is! String || q.trim().isEmpty) {
          return (
            questions: null,
            error: '$prefix.question must be a non-blank string.',
          );
        }
        final suggestions = _parseStringList(
          item['suggestions'],
          '$prefix.suggestions',
        );
        if (suggestions.error != null) {
          return (questions: null, error: suggestions.error);
        }
        questions.add(Question(question: q, suggestions: suggestions.items!));
      }
      return (questions: questions, error: null);
    }

    final question = json['question'];
    if (question is! String || question.trim().isEmpty) {
      return (
        questions: null,
        error: 'question is required and must be a non-blank string.',
      );
    }
    final options = _parseStringList(json['options'], 'options');
    if (options.error != null) {
      return (questions: null, error: options.error);
    }
    return (
      questions: <Question>[
        Question(question: question, suggestions: options.items!),
      ],
      error: null,
    );
  }

  static ({List<String>? items, String? error}) _parseStringList(
    Object? raw,
    String fieldName,
  ) {
    if (raw == null) {
      return (items: const <String>[], error: null);
    }
    if (raw is! List) {
      return (
        items: null,
        error: '$fieldName must be a list of up to 10 strings.',
      );
    }
    if (raw.length > 10) {
      return (
        items: null,
        error: '$fieldName must have at most 10 items (got ${raw.length}).',
      );
    }
    final items = <String>[];
    for (var j = 0; j < raw.length; j++) {
      final entry = raw[j];
      if (entry is! String || entry.trim().isEmpty) {
        return (
          items: null,
          error: '$fieldName[${j + 1}] must be a non-blank string.',
        );
      }
      items.add(entry);
    }
    return (items: items, error: null);
  }

  ({({String runId, String nodeId, int attempt})? context, Response? error})
  _parseAttemptContext(
    Request request,
    String runIdRaw,
    String nodeIdRaw,
    String attemptRaw,
  ) {
    final runId = _tryDecodeComponent(runIdRaw);
    final nodeId = _tryDecodeComponent(nodeIdRaw);
    if (runId == null || nodeId == null) {
      return (
        context: null,
        error: errorResponse(
          request,
          400,
          code: ApiErrorCode.badRequest,
          message: 'Invalid URL-encoded runId or nodeId.',
        ),
      );
    }

    if (runId.trim().isEmpty || nodeId.trim().isEmpty) {
      return (
        context: null,
        error: errorResponse(
          request,
          400,
          code: ApiErrorCode.badRequest,
          message: 'runId and nodeId must not be empty.',
        ),
      );
    }

    final attempt = int.tryParse(attemptRaw);
    if (attempt == null || attempt < 1) {
      return (
        context: null,
        error: errorResponse(
          request,
          400,
          code: ApiErrorCode.badRequest,
          message: 'attempt must be a positive integer.',
        ),
      );
    }

    return (
      context: (runId: runId, nodeId: nodeId, attempt: attempt),
      error: null,
    );
  }

  static String? _tryDecodeComponent(String raw) {
    if (RegExp('%(?![0-9a-fA-F]{2})').hasMatch(raw)) {
      return null;
    }
    return Uri.decodeComponent(raw);
  }

  Future<({Map<String, Object?>? json, Response? error})> _decodeJsonObject(
    Request request,
  ) async {
    final body = await request.readAsString();
    if (body.trim().isEmpty) {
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
