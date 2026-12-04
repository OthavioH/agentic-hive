import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_service.dart';
import 'package:agentic_hive_backend/src/http/failure_response.dart';
import 'package:agentic_hive_backend/src/http/json_response.dart';
import 'package:shelf/shelf.dart';

/// HTTP handler for `GET /api/v1/harnesses/usage`.
final class HarnessUsageHandler {
  /// Creates a harness usage handler backed by [_service].
  const new({required this._service});

  final HarnessUsageService _service;

  /// Handles `GET /api/v1/harnesses/usage`.
  Future<Response> call(Request request) async {
    final refresh = request.url.queryParameters['refresh'] == 'true';
    final result = await _service.read(refresh: refresh);
    return switch (result) {
      Success(:final value) => jsonResponse(200, value),
      FailureResult(:final failure) => failureResponse(request, failure),
    };
  }
}
