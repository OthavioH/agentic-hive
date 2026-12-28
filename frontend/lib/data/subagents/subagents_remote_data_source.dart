import 'package:agentic_hive_frontend/core/backend/backend_client.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Remote data source for hive subagents over the backend REST API.
abstract interface class SubagentsRemoteDataSource {
  /// `GET /api/v1/subagents/:id`
  Future<Result<SubagentDetail>> getSubagent(String id);

  /// `GET /api/v1/runs/:runId/subagents`
  Future<Result<List<Subagent>>> listRunSubagents(
    String runId, {
    String? nodeId,
    int? attempt,
  });

  /// `POST /api/v1/subagents/:id/stop`
  Future<Result<Subagent>> stopSubagent(String id);

  /// `POST /api/v1/subagents/:id/permissions/:requestId/answer`
  Future<Result<void>> answerPermission(
    String id,
    String requestId,
    AnswerChatPermissionRequest request,
  );
}

/// HTTP implementation of [SubagentsRemoteDataSource].
final class HttpSubagentsRemoteDataSource implements SubagentsRemoteDataSource {
  /// Creates an [HttpSubagentsRemoteDataSource].
  const new(this._client);

  final BackendClient _client;

  @override
  Future<Result<SubagentDetail>> getSubagent(String id) async {
    final res = await _client.getJson(
      '/api/v1/subagents/${Uri.encodeComponent(id)}',
    );
    return res.flatMap((json) {
      try {
        return Success(SubagentDetail.fromJson(json));
      } on FormatException catch (e) {
        return FailureResult(
          UnexpectedFailure('Invalid subagent response: ${e.message}'),
        );
      }
    });
  }

  @override
  Future<Result<List<Subagent>>> listRunSubagents(
    String runId, {
    String? nodeId,
    int? attempt,
  }) async {
    final query = <String, String>{
      if (nodeId != null && nodeId.isNotEmpty) 'nodeId': nodeId,
      if (attempt != null) 'attempt': attempt.toString(),
    };
    final path = Uri(
      path: '/api/v1/runs/${Uri.encodeComponent(runId)}/subagents',
      queryParameters: query.isEmpty ? null : query,
    ).toString();
    final res = await _client.getJson(path);
    return res.flatMap((json) {
      try {
        return Success(SubagentListResponse.fromJson(json).items);
      } on FormatException catch (e) {
        return FailureResult(
          UnexpectedFailure('Invalid subagents list response: ${e.message}'),
        );
      }
    });
  }

  @override
  Future<Result<Subagent>> stopSubagent(String id) async {
    final res = await _client.postJson(
      '/api/v1/subagents/${Uri.encodeComponent(id)}/stop',
    );
    return res.flatMap((json) {
      try {
        return Success(Subagent.fromJson(json));
      } on FormatException catch (e) {
        return FailureResult(
          UnexpectedFailure('Invalid stop subagent response: ${e.message}'),
        );
      }
    });
  }

  @override
  Future<Result<void>> answerPermission(
    String id,
    String requestId,
    AnswerChatPermissionRequest request,
  ) async {
    final res = await _client.postJson(
      '/api/v1/subagents/${Uri.encodeComponent(id)}'
      '/permissions/${Uri.encodeComponent(requestId)}/answer',
      body: request.toJson(),
    );
    return res.map((_) {});
  }
}
