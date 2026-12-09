import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_service.dart';
import 'package:agentic_hive_backend/src/http/failure_response.dart';
import 'package:agentic_hive_backend/src/http/json_response.dart';
import 'package:shelf/shelf.dart';

/// HTTP handler for `GET /api/v1/model-catalog`.
final class ModelCatalogHandler {
  /// Creates a model catalog HTTP handler.
  const new({required this._service});

  final ModelCatalogService _service;

  /// `GET /api/v1/model-catalog?nodeType=<type>&refresh=true|false`
  Future<Response> get(Request request) async {
    final rawNodeType = request.url.queryParameters['nodeType'];
    if (rawNodeType == null || rawNodeType.trim().isEmpty) {
      return failureResponse(
        request,
        const ValidationFailure(
          'nodeType is required.',
          details: {'nodeType': 'Expected a non-blank node type id.'},
        ),
      );
    }

    final rawRefresh = request.url.queryParameters['refresh'];
    final bool refresh;
    switch (rawRefresh) {
      case null:
        refresh = false;
      case 'true':
        refresh = true;
      case 'false':
        refresh = false;
      default:
        return failureResponse(
          request,
          const ValidationFailure(
            'refresh must be true or false.',
            details: {'refresh': 'Expected true or false.'},
          ),
        );
    }

    final result = await _service.read(rawNodeType.trim(), refresh: refresh);
    return result.fold<Response>(
      onSuccess: (response) => jsonResponse(200, response),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }

  /// `GET /api/v1/model-catalog/efforts?nodeType=<type>&model=<id>`
  Future<Response> getEfforts(Request request) async {
    final rawNodeType = request.url.queryParameters['nodeType'];
    if (rawNodeType == null || rawNodeType.trim().isEmpty) {
      return failureResponse(
        request,
        const ValidationFailure(
          'nodeType is required.',
          details: {'nodeType': 'Expected a non-blank node type id.'},
        ),
      );
    }

    final rawModel = request.url.queryParameters['model'];
    if (rawModel == null || rawModel.trim().isEmpty) {
      return failureResponse(
        request,
        const ValidationFailure(
          'model is required.',
          details: {'model': 'Expected a non-blank model id.'},
        ),
      );
    }

    final result = await _service.readEfforts(
      rawNodeType.trim(),
      rawModel.trim(),
    );
    return result.fold<Response>(
      onSuccess: (response) => jsonResponse(200, response),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }
}
