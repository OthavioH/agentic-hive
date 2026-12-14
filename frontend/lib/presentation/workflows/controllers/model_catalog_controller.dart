import 'dart:async';

import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'model_catalog_controller.g.dart';

/// UI-facing model catalog state retaining any saved catalog across refreshes
/// and tracking background refresh failures separately.
@immutable
final class ModelCatalogState {
  /// Creates a [ModelCatalogState].
  const new({required this.response, this.refreshFailure});

  /// Latest [ModelCatalogResponse] (either available, listing, or unavailable).
  final ModelCatalogResponse response;

  /// Non-null when a background or manual refresh failed while a saved catalog
  /// remained available.
  final ModelCatalogUnavailable? refreshFailure;

  /// The available [ModelCatalog], or `null` when unavailable or listing.
  ModelCatalog? get catalog => switch (response) {
    ModelCatalogAvailable(:final catalog) => catalog,
    _ => null,
  };

  /// True when an available catalog is stale or actively refreshing.
  bool get updating => switch (response) {
    ModelCatalogAvailable(:final stale, :final refreshing) =>
      stale || refreshing,
    _ => false,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ModelCatalogState &&
          response == other.response &&
          refreshFailure == other.refreshFailure;

  @override
  int get hashCode => Object.hash(response, refreshFailure);
}

/// Loads, retains, and updates the [ModelCatalogState] for a harness
/// `nodeType`.
@Riverpod(keepAlive: true)
class ModelCatalogController extends _$ModelCatalogController {
  // Native listing 15 s + ACP fallback 60 s + margin.
  static const int _watchdogTimeoutSeconds = 90;
  static const Duration _watchdogTimeout = Duration(
    seconds: _watchdogTimeoutSeconds,
  );

  bool _forceRefresh = false;
  Timer? _watchdog;

  @override
  Future<ModelCatalogState> build(String nodeType) async {
    _watchdog?.cancel();
    _watchdog = null;
    ref.onDispose(() {
      _watchdog?.cancel();
      _watchdog = null;
    });
    listenSelf((_, next) {
      if (next case AsyncData(:final value)) {
        _armWatchdog(nodeType, value);
      }
    });

    final previous = state.value;
    final refresh = _forceRefresh;
    _forceRefresh = false;
    final getModelCatalog = ref.read(getModelCatalogUseCaseProvider);
    final result = await getModelCatalog(nodeType, refresh: refresh);

    final previousCatalog = previous?.catalog;
    final hasPreviousModels =
        previousCatalog != null && previousCatalog.models.isNotEmpty;

    switch (result) {
      case FailureResult<ModelCatalogResponse>():
        final failureResponse = ModelCatalogUnavailable(
          nodeType: nodeType,
          reason: ModelCatalogUnavailableReason.probeFailed,
        );
        if (hasPreviousModels) {
          return ModelCatalogState(
            response: ModelCatalogAvailable(catalog: previousCatalog),
            refreshFailure: failureResponse,
          );
        }
        return ModelCatalogState(response: failureResponse);
      case Success<ModelCatalogResponse>(:final value):
        switch (value) {
          case ModelCatalogAvailable():
            return ModelCatalogState(response: value);
          case ModelCatalogUnavailable():
            if (hasPreviousModels) {
              return ModelCatalogState(
                response: ModelCatalogAvailable(catalog: previousCatalog),
                refreshFailure: value,
              );
            }
            return ModelCatalogState(response: value);
          case ModelCatalogListing():
            if (hasPreviousModels) {
              return ModelCatalogState(
                response: previous!.response,
                refreshFailure: previous.refreshFailure,
              );
            }
            return ModelCatalogState(response: value);
        }
    }
  }

  /// Re-probes the harness catalog with `refresh=true`, ignoring calls while a
  /// fetch is already in flight.
  Future<void> refresh() async {
    if (state.isLoading) return;
    _forceRefresh = true;
    ref.invalidateSelf();
    await future;
  }

  /// Applies a live [ModelCatalogResponse] pushed over WebSocket, never
  /// replacing a catalog that already has models with an error or listing.
  void applyChange(ModelCatalogResponse response) {
    final current = state.value;
    final currentCatalog = current?.catalog;
    final hasModels =
        currentCatalog != null && currentCatalog.models.isNotEmpty;
    switch (response) {
      case ModelCatalogAvailable():
        state = AsyncData(ModelCatalogState(response: response));
      case ModelCatalogUnavailable():
        if (hasModels) {
          state = AsyncData(
            ModelCatalogState(
              response: ModelCatalogAvailable(catalog: currentCatalog),
              refreshFailure: response,
            ),
          );
        } else {
          state = AsyncData(ModelCatalogState(response: response));
        }
      case ModelCatalogListing():
        if (hasModels) return;
        state = AsyncData(ModelCatalogState(response: response));
    }
  }

  /// Merges on-demand [levels] for [modelId] into the current catalog.
  void applyLevels(String modelId, List<EffortLevel> levels) {
    final current = state.value;
    if (current == null) return;
    final available = current.response;
    if (available is! ModelCatalogAvailable) return;
    final catalog = available.catalog;
    final index = catalog.models.indexWhere((m) => m.id == modelId);
    if (index == -1) return;
    final updatedModels = List<CatalogModel>.of(catalog.models);
    updatedModels[index] = updatedModels[index].copyWith(
      levels: levels,
      levelsKnown: true,
    );
    state = AsyncData(
      ModelCatalogState(
        response: available.copyWith(
          catalog: catalog.copyWith(models: updatedModels),
        ),
        refreshFailure: current.refreshFailure,
      ),
    );
  }

  void _armWatchdog(String nodeType, ModelCatalogState current) {
    _watchdog?.cancel();
    _watchdog = null;
    if (!current.updating && current.response is! ModelCatalogListing) return;
    _watchdog = Timer(_watchdogTimeout, () {
      final latest = state.value;
      if (latest == null) return;
      switch (latest.response) {
        case ModelCatalogAvailable(
              :final catalog,
              :final stale,
              :final refreshing,
            )
            when stale || refreshing:
          state = AsyncData(
            ModelCatalogState(
              response: ModelCatalogAvailable(catalog: catalog),
              refreshFailure: ModelCatalogUnavailable(
                nodeType: nodeType,
                reason: ModelCatalogUnavailableReason.probeFailed,
              ),
            ),
          );
        case ModelCatalogListing():
          state = AsyncData(
            ModelCatalogState(
              response: ModelCatalogUnavailable(
                nodeType: nodeType,
                reason: ModelCatalogUnavailableReason.probeFailed,
              ),
            ),
          );
        default:
          break;
      }
    });
  }
}

/// Fetches effort levels for [modelId] on [nodeType] and merges them into
/// [modelCatalogControllerProvider] on success.
@riverpod
Future<ModelEffortsResponse> modelEfforts(
  Ref ref,
  String nodeType,
  String modelId,
) async {
  final getEfforts = ref.watch(getModelEffortsUseCaseProvider);
  final result = await getEfforts(nodeType, modelId);
  switch (result) {
    case FailureResult<ModelEffortsResponse>():
      return ModelEffortsResponse.unavailable(
        nodeType: nodeType,
        modelId: modelId,
        reason: ModelCatalogUnavailableReason.probeFailed,
      );
    case Success<ModelEffortsResponse>(:final value):
      if (value is ModelEffortsAvailable && ref.mounted) {
        final provider = modelCatalogControllerProvider(nodeType);
        if (ref.read(provider.exists)) {
          ref.read(provider.notifier).applyLevels(modelId, value.levels);
        }
      }
      return value;
  }
}

/// Preloads ready harness catalogs on backend connection and forwards live
/// `modelCatalog.changed` updates to active [ModelCatalogController] instances.
@Riverpod(keepAlive: true)
void modelCatalogSync(Ref ref) {
  final watchChanges = ref.read(watchModelCatalogChangesProvider);
  final sub = watchChanges().listen((payload) {
    final provider = modelCatalogControllerProvider(payload.nodeType);
    if (ref.read(provider.exists)) {
      ref.read(provider.notifier).applyChange(payload.response);
    }
  });
  ref.onDispose(() => unawaited(sub.cancel()));

  if (ref.read(backendConnectionProvider).sessionOrNull != null) {
    unawaited(_preloadModelCatalogs(ref));
  }
  ref.listen(backendConnectionProvider, (prev, next) {
    final session = next.sessionOrNull;
    if (session != null && session != prev?.sessionOrNull) {
      unawaited(_preloadModelCatalogs(ref));
    }
  });
}

Future<void> _preloadModelCatalogs(Ref ref) async {
  final getHarnesses = ref.read(getHarnessesUseCaseProvider);
  final result = await getHarnesses();
  if (!ref.mounted) return;
  if (result is! Success<List<HarnessInfo>>) return;
  for (final harness in result.value) {
    if (harness.status != HarnessStatus.ready) continue;
    final provider = modelCatalogControllerProvider(
      'harness.${harness.id.wireName}',
    );
    if (ref.read(provider.exists)) {
      ref.invalidate(provider);
    }
    ref.read(provider);
  }
}
