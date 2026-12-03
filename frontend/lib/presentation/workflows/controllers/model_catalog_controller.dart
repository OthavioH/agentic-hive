import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'model_catalog_controller.g.dart';

/// Loads and refreshes the [ModelCatalogResponse] for a harness `nodeType`.
@riverpod
class ModelCatalogController extends _$ModelCatalogController {
  bool _forceRefresh = false;

  @override
  Future<ModelCatalogResponse> build(String nodeType) async {
    final refresh = _forceRefresh;
    _forceRefresh = false;
    final getModelCatalog = ref.watch(getModelCatalogUseCaseProvider);
    final result = await getModelCatalog(nodeType, refresh: refresh);
    return switch (result) {
      Success<ModelCatalogResponse>(:final value) => value,
      FailureResult<ModelCatalogResponse>(:final failure) =>
        ModelCatalogResponse.unavailable(
          nodeType: nodeType,
          reason: ModelCatalogUnavailableReason.probeFailed,
          message: failure.message,
        ),
    };
  }

  /// Re-probes the harness catalog with `refresh=true`, ignoring calls while a
  /// fetch is already in flight.
  Future<void> refresh() async {
    if (state.isLoading) return;
    _forceRefresh = true;
    ref.invalidateSelf();
    await future;
  }
}
