import 'package:agentic_hive_frontend/core/backend/backend_client.dart';
import 'package:agentic_hive_frontend/core/backend/backend_client_provider.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/harnesses/model_catalog_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'model_catalog_repository_impl.g.dart';

/// [ModelCatalogRepository] backed by `GET /api/v1/model-catalog`.
final class ModelCatalogRepositoryImpl implements ModelCatalogRepository {
  /// Creates a [ModelCatalogRepositoryImpl].
  const new(this._client);

  static const int _probeTimeoutSeconds = 20;
  static const Duration _probeTimeout = Duration(seconds: _probeTimeoutSeconds);
  // Backend ACP effort fallback can take up to 60s.
  static const int _effortsTimeoutSeconds = 70;
  static const Duration _effortsTimeout = Duration(
    seconds: _effortsTimeoutSeconds,
  );

  final BackendClient _client;

  @override
  Future<Result<ModelCatalogResponse>> read(
    String nodeType, {
    required bool refresh,
  }) async {
    final encodedType = Uri.encodeQueryComponent(nodeType);
    final result = await _client.getJson(
      '/api/v1/model-catalog?nodeType=$encodedType&refresh=$refresh',
      timeout: _probeTimeout,
    );
    return switch (result) {
      FailureResult<JsonMap>(:final failure) =>
        FailureResult<ModelCatalogResponse>(failure),
      Success<JsonMap>(:final value) => _parseCatalog(value),
    };
  }

  @override
  Future<Result<ModelEffortsResponse>> readEfforts(
    String nodeType,
    String modelId,
  ) async {
    final encodedType = Uri.encodeQueryComponent(nodeType);
    final encodedModel = Uri.encodeQueryComponent(modelId);
    final result = await _client.getJson(
      '/api/v1/model-catalog/efforts?nodeType=$encodedType&model=$encodedModel',
      timeout: _effortsTimeout,
    );
    return switch (result) {
      FailureResult<JsonMap>(:final failure) =>
        FailureResult<ModelEffortsResponse>(failure),
      Success<JsonMap>(:final value) => _parseEfforts(value),
    };
  }

  Result<ModelCatalogResponse> _parseCatalog(JsonMap json) {
    try {
      return Success<ModelCatalogResponse>(ModelCatalogResponse.fromJson(json));
    } on FormatException catch (error) {
      return FailureResult<ModelCatalogResponse>(
        BackendFailure('Malformed model catalog payload: ${error.message}'),
      );
    }
  }

  Result<ModelEffortsResponse> _parseEfforts(JsonMap json) {
    try {
      return Success<ModelEffortsResponse>(ModelEffortsResponse.fromJson(json));
    } on FormatException catch (error) {
      return FailureResult<ModelEffortsResponse>(
        BackendFailure('Malformed model efforts payload: ${error.message}'),
      );
    }
  }
}

/// Provides the [ModelCatalogRepository] wired to [backendClientProvider].
@Riverpod(keepAlive: true)
ModelCatalogRepository modelCatalogRepository(Ref ref) =>
    ModelCatalogRepositoryImpl(ref.watch(backendClientProvider));
