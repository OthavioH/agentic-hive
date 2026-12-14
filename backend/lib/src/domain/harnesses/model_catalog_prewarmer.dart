import 'dart:async';

import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';

/// Prewarms saved [ModelCatalog]s for installed harnesses after backend startup
/// (ADR 0045).
abstract interface class ModelCatalogPrewarmer {
  /// Starts the background prewarm; returns at once. Idempotent.
  void start();

  /// Stops before the next harness; does not wait for a listing in flight.
  Future<void> dispose();
}

/// Default sequential [ModelCatalogPrewarmer].
final class DefaultModelCatalogPrewarmer implements ModelCatalogPrewarmer {
  /// Creates a prewarmer over [_harnesses] and [_catalogs].
  new({required this._harnesses, required this._catalogs});

  static final Logger _log = Logger('model_catalog');

  final HarnessService _harnesses;
  final ModelCatalogService _catalogs;

  bool _started = false;
  bool _stopped = false;

  @override
  void start() {
    if (_started || _stopped) return;
    _started = true;
    unawaited(_run());
  }

  @override
  Future<void> dispose() async {
    _stopped = true;
  }

  Future<void> _run() async {
    try {
      final result = await _harnesses.listHarnesses();
      for (final info in result.valueOrNull ?? const <HarnessInfo>[]) {
        if (_stopped) return;
        if (info.status == HarnessStatus.notInstalled) continue;
        await _catalogs.prewarm(_nodeTypeOf(info.id));
      }
    } on Object catch (e, st) {
      _log.severe('model_catalog_prewarm_failed', e, st);
    }
  }

  static String _nodeTypeOf(HarnessId id) => switch (id) {
    HarnessId.claudeCode => NodeTypeId.claudeCode,
    HarnessId.codex => NodeTypeId.codex,
    HarnessId.geminiCli => NodeTypeId.geminiCli,
    HarnessId.antigravity => NodeTypeId.antigravity,
  };
}
