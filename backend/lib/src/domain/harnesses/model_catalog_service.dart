import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_registry.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';

/// Reads and caches the [ModelCatalogResponse] offered by each harness node
/// type (ADR 0036).
abstract interface class ModelCatalogService {
  /// Returns the cached catalog for [nodeType], or probes the harness when
  /// uncached or when [refresh] is true.
  Future<Result<ModelCatalogResponse>> read(
    String nodeType, {
    bool refresh = false,
  });
}

/// In-memory caching [ModelCatalogService] backed by [NodeRegistry].
final class DefaultModelCatalogService implements ModelCatalogService {
  /// Creates a model catalog service over [_registry].
  new({required this._registry});

  static final Logger _log = Logger('model_catalog');

  final NodeRegistry _registry;
  final Map<String, ModelCatalogResponse> _cache = {};
  final Map<String, Future<ModelCatalogResponse>> _inFlight = {};

  @override
  Future<Result<ModelCatalogResponse>> read(
    String nodeType, {
    bool refresh = false,
  }) async {
    final descriptor = _registry.descriptorFor(nodeType);
    if (descriptor == null) {
      return FailureResult(NotFoundFailure('Unknown node type "$nodeType".'));
    }
    if (descriptor.category != NodeCategory.harnesses) {
      return FailureResult(
        ValidationFailure('Node type "$nodeType" has no Model catalog.'),
      );
    }
    final cached = _cache[nodeType];
    if (!refresh && cached != null) return Success(cached);
    final probe = _inFlight[nodeType] ??= _probe(nodeType).whenComplete(() {
      unawaited(_inFlight.remove(nodeType));
    });
    return Success(await probe);
  }

  Future<ModelCatalogResponse> _probe(String nodeType) async {
    final node = _registry.createOrNull(nodeType)!;
    final dir = Directory.systemTemp.createTempSync('hive-model-catalog-');
    final watch = Stopwatch()..start();
    _log.info('nodeType=$nodeType status=probing');
    try {
      final response = await node.readModelCatalog(workingDirectory: dir.path);
      _cache[nodeType] = response;
      final outcome = switch (response) {
        ModelCatalogAvailable(:final catalog) =>
          'status=available models=${catalog.models.length}',
        ModelCatalogUnavailable(:final reason) =>
          'status=unavailable reason=${reason.name}',
      };
      _log.info(
        'nodeType=$nodeType $outcome durationMs=${watch.elapsedMilliseconds}',
      );
      return response;
    } finally {
      try {
        await dir.delete(recursive: true);
      } on FileSystemException {
        // shortcut: Windows can hold the temp dir briefly after a process tree
        // kill; OS temp cleanup handles leftovers.
      }
    }
  }
}
