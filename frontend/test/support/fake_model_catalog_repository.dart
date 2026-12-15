import 'dart:async';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/harnesses/model_catalog_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// In-memory [ModelCatalogRepository] for widget and unit tests.
final class FakeModelCatalogRepository implements ModelCatalogRepository {
  /// Creates a [FakeModelCatalogRepository] with optional per-type responses,
  /// pending completers, or a [failure] to return.
  new({
    Map<String, ModelCatalogResponse>? responses,
    Map<String, Completer<ModelCatalogResponse>>? pendingCompleters,
    Map<(String, String), ModelEffortsResponse>? effortsResponses,
    Map<(String, String), Completer<ModelEffortsResponse>>? effortsCompleters,
    this.failure,
    this.effortsFailure,
  }) : responses = Map<String, ModelCatalogResponse>.of(
         responses ?? defaultResponses(),
       ),
       pendingCompleters = Map<String, Completer<ModelCatalogResponse>>.of(
         pendingCompleters ?? const <String, Completer<ModelCatalogResponse>>{},
       ),
       effortsResponses = Map<(String, String), ModelEffortsResponse>.of(
         effortsResponses ?? const <(String, String), ModelEffortsResponse>{},
       ),
       effortsCompleters =
           Map<(String, String), Completer<ModelEffortsResponse>>.of(
             effortsCompleters ??
                 const <(String, String), Completer<ModelEffortsResponse>>{},
           );

  /// Default fixture map covering Antigravity, Claude Code, and Codex.
  static Map<String, ModelCatalogResponse> defaultResponses() =>
      <String, ModelCatalogResponse>{
        NodeTypeId.antigravity: const ModelCatalogResponse.available(
          catalog: ModelCatalog(
            nodeType: NodeTypeId.antigravity,
            defaultModelId: 'gemini-4-neon',
            models: <CatalogModel>[
              CatalogModel(
                id: 'gemini-4-neon',
                label: 'Gemini 4 Neon',
                levels: <EffortLevel>[
                  EffortLevel(id: 'low', label: 'Low'),
                  EffortLevel(id: 'medium', label: 'Medium'),
                  EffortLevel(id: 'high', label: 'High'),
                ],
              ),
              CatalogModel(
                id: 'gemini-4-hydrogen',
                label: 'Gemini 4 Hydrogen',
                levels: <EffortLevel>[
                  EffortLevel(id: 'low', label: 'Low'),
                  EffortLevel(id: 'medium', label: 'Medium'),
                ],
              ),
              CatalogModel(id: 'agy-orchestrator', label: 'Agy Orchestrator'),
            ],
          ),
        ),
        NodeTypeId.claudeCode: const ModelCatalogResponse.available(
          catalog: ModelCatalog(
            nodeType: NodeTypeId.claudeCode,
            defaultModelId: 'claude-sonnet-4-6',
            models: <CatalogModel>[
              CatalogModel(
                id: 'claude-sonnet-4-6',
                label: 'Claude Sonnet 4.6',
                levels: <EffortLevel>[
                  EffortLevel(id: 'low', label: 'Low'),
                  EffortLevel(id: 'medium', label: 'Medium'),
                  EffortLevel(id: 'high', label: 'High'),
                  EffortLevel(id: 'xhigh', label: 'XHigh'),
                ],
              ),
            ],
          ),
        ),
        NodeTypeId.codex: const ModelCatalogResponse.unavailable(
          nodeType: NodeTypeId.codex,
          reason: ModelCatalogUnavailableReason.adapterMissing,
        ),
      };

  /// Per-nodeType responses returned when no completer or [failure] intercepts.
  final Map<String, ModelCatalogResponse> responses;

  /// Optional per-nodeType completers for testing loading/refreshing states.
  final Map<String, Completer<ModelCatalogResponse>> pendingCompleters;

  /// Per-(nodeType, modelId) effort responses returned when no completer or
  /// [effortsFailure] intercepts.
  final Map<(String, String), ModelEffortsResponse> effortsResponses;

  /// Optional per-(nodeType, modelId) completers for testing effort loading.
  final Map<(String, String), Completer<ModelEffortsResponse>>
  effortsCompleters;

  /// When non-null, every [read] returns this failure.
  Failure? failure;

  /// When non-null, every [readEfforts] returns this failure.
  Failure? effortsFailure;

  /// Recorded `(nodeType, refresh)` invocations in call order.
  final List<(String, bool)> calls = <(String, bool)>[];

  /// Recorded `(nodeType, modelId)` effort invocations in call order.
  final List<(String, String)> effortsCalls = <(String, String)>[];

  @override
  Future<Result<ModelCatalogResponse>> read(
    String nodeType, {
    required bool refresh,
  }) async {
    calls.add((nodeType, refresh));
    final activeFailure = failure;
    if (activeFailure != null) {
      return FailureResult<ModelCatalogResponse>(activeFailure);
    }
    final completer = pendingCompleters[nodeType];
    if (completer != null) {
      final response = await completer.future;
      return Success<ModelCatalogResponse>(response);
    }
    return Success<ModelCatalogResponse>(
      responses[nodeType] ??
          ModelCatalogResponse.unavailable(
            nodeType: nodeType,
            reason: ModelCatalogUnavailableReason.adapterMissing,
          ),
    );
  }

  @override
  Future<Result<ModelEffortsResponse>> readEfforts(
    String nodeType,
    String modelId,
  ) async {
    effortsCalls.add((nodeType, modelId));
    final activeFailure = effortsFailure;
    if (activeFailure != null) {
      return FailureResult<ModelEffortsResponse>(activeFailure);
    }
    final key = (nodeType, modelId);
    final completer = effortsCompleters[key];
    if (completer != null) {
      final response = await completer.future;
      return Success<ModelEffortsResponse>(response);
    }
    return Success<ModelEffortsResponse>(
      effortsResponses[key] ??
          ModelEffortsResponse.unavailable(
            nodeType: nodeType,
            modelId: modelId,
            reason: ModelCatalogUnavailableReason.probeFailed,
          ),
    );
  }
}
