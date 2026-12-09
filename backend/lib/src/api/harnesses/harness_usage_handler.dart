import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_service.dart';
import 'package:agentic_hive_backend/src/http/failure_response.dart';
import 'package:agentic_hive_backend/src/http/json_response.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:shelf/shelf.dart';

/// HTTP handlers for `/api/v1/harnesses/usage` endpoints.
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

  /// Handles `POST /api/v1/harnesses/<id>/usage/refresh`.
  Future<Response> refreshOne(Request request, String rawId) async {
    final id = HarnessId.tryParse(rawId);
    if (id == null) {
      return failureResponse(
        request,
        NotFoundFailure('Unknown harness "$rawId".'),
      );
    }
    final result = await _service.refreshHarness(id);
    return switch (result) {
      Success(:final value) => jsonResponse(200, value),
      FailureResult(:final failure) => failureResponse(request, failure),
    };
  }
}
