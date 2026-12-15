import 'package:agentic_hive_backend/src/domain/nodes/node_registry.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Normalizes stored [Workflow]s on load using each node's `normalizeConfig`
/// hook (ADR 0036).
final class WorkflowNormalizer {
  /// Creates a workflow normalizer backed by [_registry].
  const new(this._registry);

  final NodeRegistry _registry;

  /// Returns a copy of [workflow] with node configs and fallback entries
  /// normalized in memory.
  Workflow normalize(Workflow workflow) => workflow.copyWith(
    nodes: <WorkflowNode>[
      for (final node in workflow.nodes) _normalizeNode(node),
    ],
  );

  WorkflowNode _normalizeNode(WorkflowNode node) {
    var config =
        _registry.createOrNull(node.type)?.normalizeConfig(node.config) ??
        node.config;
    final rawFallback = config['fallback'];
    if (rawFallback is List) {
      config = <String, Object?>{
        ...config,
        'fallback': <Object?>[
          for (final entry in rawFallback) _normalizeFallbackEntry(entry),
        ],
      };
    }
    return node.copyWith(config: config);
  }

  Object? _normalizeFallbackEntry(Object? entry) {
    if (entry is! JsonMap) return entry;
    final harness = entry['harness'];
    if (harness is! String) return entry;
    final node = _registry.createOrNull(harness);
    if (node == null) return entry;
    return node.normalizeConfig(JsonMap.of(entry));
  }
}
