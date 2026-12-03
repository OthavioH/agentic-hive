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
    this.failure,
  }) : responses = Map<String, ModelCatalogResponse>.of(
         responses ?? defaultResponses(),
       ),
       pendingCompleters = Map<String, Completer<ModelCatalogResponse>>.of(
         pendingCompleters ?? const <String, Completer<ModelCatalogResponse>>{},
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

  /// When non-null, every [read] returns this failure.
  Failure? failure;

  /// Recorded `(nodeType, refresh)` invocations in call order.
  final List<(String, bool)> calls = <(String, bool)>[];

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
}
