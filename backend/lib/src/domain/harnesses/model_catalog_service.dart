import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/executable_locator.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_events.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_repository.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_trace.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_registry.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';

/// Reads and caches the [ModelCatalogResponse] offered by each harness node
/// type (ADR 0036, ADR 0045).
abstract interface class ModelCatalogService {
  /// Returns the saved catalog for [nodeType], or lists it from the harness
  /// when absent, stale, or when [refresh] is true.
  Future<Result<ModelCatalogResponse>> read(
    String nodeType, {
    bool refresh = false,
  });

  /// Probes the supported [EffortLevel]s for [modelId] on [nodeType],
  /// merges them into any saved catalog row, and broadcasts the update.
  Future<Result<ModelEffortsResponse>> readEfforts(
    String nodeType,
    String modelId,
  );
}

/// Persistent, background-refreshing [ModelCatalogService] (ADR 0045).
final class DefaultModelCatalogService implements ModelCatalogService {
  /// Creates a model catalog service over [_registry], [_repository],
  /// [_events], and [_executableLocator].
  new({
    required this._registry,
    required this._repository,
    required this._events,
    required this._executableLocator,
    DateTime Function()? now,
    this._freshFor = const Duration(hours: 6),
    this._failureMemory = const Duration(seconds: 30),
    this._firstListingWait = const Duration(seconds: 15),
  }) : _now = now ?? (() => DateTime.now().toUtc());

  static final Logger _log = Logger('model_catalog');

  final NodeRegistry _registry;
  final ModelCatalogRepository _repository;
  final ModelCatalogEvents _events;
  final ExecutableLocator _executableLocator;
  final DateTime Function() _now;
  final Duration _freshFor;
  final Duration _failureMemory;
  final Duration _firstListingWait;

  final Map<String, Future<ModelCatalogResponse>> _inFlight = {};
  final Map<(String, String), Future<ModelEffortsResponse>> _inFlightEfforts =
      {};
  final Map<String, Future<void>> _mergeLocks = {};
  final Map<String, ({ModelCatalogResponse response, DateTime at})> _failures =
      {};

  Failure? _validateHarnessNodeType(String nodeType) {
    final descriptor = _registry.descriptorFor(nodeType);
    if (descriptor == null) {
      return NotFoundFailure('Unknown node type "$nodeType".');
    }
    if (descriptor.category != NodeCategory.harnesses) {
      return ValidationFailure('Node type "$nodeType" has no Model catalog.');
    }
    return null;
  }

  @override
  Future<Result<ModelCatalogResponse>> read(
    String nodeType, {
    bool refresh = false,
  }) async {
    final validationError = _validateHarnessNodeType(nodeType);
    if (validationError != null) return FailureResult(validationError);

    final savedResult = await _repository.find(nodeType);
    final SavedModelCatalog? saved;
    switch (savedResult) {
      case Success(:final value):
        saved = value;
      case FailureResult(:final failure):
        _log.warning(
          'nodeType=$nodeType saved_read_failed error=${failure.message}',
        );
        saved = null;
    }

    if (saved != null) {
      final invalidation = await _invalidationReason(saved, refresh: refresh);
      if (invalidation != null) {
        _log.info('nodeType=$nodeType invalidated reason=$invalidation');
        if (!refresh) {
          _log.info('nodeType=$nodeType served_stale reason=$invalidation');
        }
        unawaited(
          _startListing(nodeType, trigger: refresh ? 'refresh' : 'stale'),
        );
      }
      return Success(
        ModelCatalogResponse.available(
          catalog: saved.catalog,
          stale: invalidation == 'ttl' || invalidation == 'executable_changed',
          refreshing: _inFlight.containsKey(nodeType),
        ),
      );
    }

    final remembered = _failures[nodeType];
    if (remembered != null) {
      if (!refresh && _now().difference(remembered.at) < _failureMemory) {
        return Success(remembered.response);
      }
      _failures.remove(nodeType);
    }

    final future = _startListing(
      nodeType,
      trigger: refresh ? 'refresh' : 'read',
    );
    final response = await future.timeout(
      _firstListingWait,
      onTimeout: () => ModelCatalogResponse.listing(nodeType: nodeType),
    );
    return Success(response);
  }

  @override
  Future<Result<ModelEffortsResponse>> readEfforts(
    String nodeType,
    String modelId,
  ) async {
    final validationError = _validateHarnessNodeType(nodeType);
    if (validationError != null) return FailureResult(validationError);

    final trimmedModelId = modelId.trim();
    if (trimmedModelId.isEmpty) {
      return const FailureResult(ValidationFailure('model is required.'));
    }

    final key = (nodeType, trimmedModelId);
    final future = _inFlightEfforts[key] ??= _probeEfforts(
      nodeType,
      trimmedModelId,
    ).whenComplete(() => unawaited(_inFlightEfforts.remove(key)));
    return Success(await future);
  }

  Future<ModelEffortsResponse> _probeEfforts(
    String nodeType,
    String modelId,
  ) async {
    final node = _registry.createOrNull(nodeType)!;
    final dir = Directory.systemTemp.createTempSync('hive-model-efforts-');
    final watch = Stopwatch()..start();
    final trace = ModelCatalogTrace();
    try {
      ModelEffortsResponse response;
      try {
        response = await node.readModelEfforts(
          modelId: modelId,
          workingDirectory: dir.path,
          trace: trace,
        );
      } on Object catch (e, st) {
        _log.severe(
          'nodeType=$nodeType efforts probe threw unexpectedly',
          e,
          st,
        );
        response = ModelEffortsResponse.unavailable(
          nodeType: nodeType,
          modelId: modelId,
          reason: ModelCatalogUnavailableReason.probeFailed,
        );
      }

      if (response case ModelEffortsAvailable(:final levels)) {
        await _withMergeLock(
          nodeType,
          () => _mergeLevels(nodeType, modelId, levels),
        );
      }

      final outcome = switch (response) {
        ModelEffortsAvailable(:final levels) =>
          'outcome=available levels=${levels.length}',
        ModelEffortsUnavailable(:final reason) =>
          'outcome=unavailable reason=${_reasonWire(reason)}',
      };
      _logProbe(
        nodeType: nodeType,
        trigger: 'efforts',
        trace: trace,
        outcome: outcome,
        durationMs: watch.elapsedMilliseconds,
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

  Future<void> _withMergeLock(String nodeType, Future<void> Function() action) {
    final previous = _mergeLocks[nodeType] ?? Future<void>.value();
    final next = previous.then((_) => action());
    _mergeLocks[nodeType] = next.catchError((Object _) {});
    return next;
  }

  Future<void> _mergeLevels(
    String nodeType,
    String modelId,
    List<EffortLevel> levels,
  ) async {
    final savedResult = await _repository.find(nodeType);
    if (savedResult case FailureResult(:final failure)) {
      _log.warning(
        'nodeType=$nodeType merge_read_failed error=${failure.message}',
      );
      return;
    }
    final saved = (savedResult as Success<SavedModelCatalog?>).value;
    if (saved == null || !saved.catalog.offersModel(modelId)) return;

    final updatedCatalog = saved.catalog.copyWith(
      models: [
        for (final m in saved.catalog.models)
          if (m.id == modelId)
            m.copyWith(levels: levels, levelsKnown: true)
          else
            m,
      ],
    );
    final saveResult = await _repository.save(
      SavedModelCatalog(
        catalog: updatedCatalog,
        source: saved.source,
        listedAt: saved.listedAt,
        fingerprint: saved.fingerprint,
      ),
    );
    if (saveResult case FailureResult(:final failure)) {
      _log.warning(
        'nodeType=$nodeType merge_save_failed error=${failure.message}',
      );
      return;
    }

    final invalidation = await _invalidationReason(saved, refresh: false);
    _events.catalogChanged(
      ModelCatalogResponse.available(
        catalog: updatedCatalog,
        stale: invalidation == 'ttl' || invalidation == 'executable_changed',
        refreshing: _inFlight.containsKey(nodeType),
      ),
    );
  }

  Future<String?> _invalidationReason(
    SavedModelCatalog saved, {
    required bool refresh,
  }) async {
    if (refresh) return 'manual';
    if (_now().difference(saved.listedAt) > _freshFor) return 'ttl';
    if (await _fingerprintChanged(saved)) return 'executable_changed';
    return null;
  }

  Future<bool> _fingerprintChanged(SavedModelCatalog saved) async {
    final fp = saved.fingerprint;
    if (fp == null) return false;
    final current = await ExecutableFingerprint.stat(fp.path);
    if (current == null) return true;
    return current.key != fp.key;
  }

  Future<ModelCatalogResponse> _startListing(
    String nodeType, {
    required String trigger,
  }) => _inFlight[nodeType] ??= _list(nodeType, trigger: trigger).whenComplete(
    () {
      unawaited(_inFlight.remove(nodeType));
    },
  );

  Future<ModelCatalogResponse> _list(
    String nodeType, {
    required String trigger,
  }) async {
    final node = _registry.createOrNull(nodeType)!;
    final dir = Directory.systemTemp.createTempSync('hive-model-catalog-');
    final watch = Stopwatch()..start();
    final trace = ModelCatalogTrace();
    try {
      ModelCatalogResponse response;
      try {
        response = await node.readModelCatalog(
          workingDirectory: dir.path,
          trace: trace,
        );
      } on Object catch (e, st) {
        _log.severe('nodeType=$nodeType listing threw unexpectedly', e, st);
        response = ModelCatalogResponse.unavailable(
          nodeType: nodeType,
          reason: ModelCatalogUnavailableReason.probeFailed,
        );
      }

      if (response case ModelCatalogAvailable(:final catalog)) {
        final fingerprint = await _captureFingerprint(node);
        final saveResult = await _repository.save(
          SavedModelCatalog(
            catalog: catalog,
            source: trace.source,
            listedAt: _now(),
            fingerprint: fingerprint,
          ),
        );
        if (saveResult case FailureResult(:final failure)) {
          _log.warning(
            'nodeType=$nodeType save_failed error=${failure.message}',
          );
        }
        _failures.remove(nodeType);
        _events.catalogChanged(response);
      } else {
        final existing = await _repository.find(nodeType);
        final hasSaved =
            existing is Success<SavedModelCatalog?> && existing.value != null;
        if (!hasSaved) {
          _failures[nodeType] = (response: response, at: _now());
          _events.catalogChanged(response);
        }
      }

      _logListing(
        nodeType: nodeType,
        trigger: trigger,
        trace: trace,
        response: response,
        durationMs: watch.elapsedMilliseconds,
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

  Future<ExecutableFingerprint?> _captureFingerprint(Node node) async {
    final exeName = node.modelCatalogExecutable;
    if (exeName == null) return null;
    final path = await _executableLocator.locate(exeName);
    if (path == null) return null;
    return await ExecutableFingerprint.stat(path);
  }

  void _logListing({
    required String nodeType,
    required String trigger,
    required ModelCatalogTrace trace,
    required ModelCatalogResponse response,
    required int durationMs,
  }) {
    final outcome = switch (response) {
      ModelCatalogAvailable(:final catalog) =>
        'outcome=available models=${catalog.models.length}',
      ModelCatalogUnavailable(:final reason) =>
        'outcome=unavailable reason=${_reasonWire(reason)}',
      ModelCatalogListing() => 'outcome=listing',
    };
    _logProbe(
      nodeType: nodeType,
      trigger: trigger,
      trace: trace,
      outcome: outcome,
      durationMs: durationMs,
    );
  }

  void _logProbe({
    required String nodeType,
    required String trigger,
    required ModelCatalogTrace trace,
    required String outcome,
    required int durationMs,
  }) {
    final phases = [
      for (final entry in trace.phasesMs.entries)
        ' ${entry.key}=${entry.value}',
    ].join();
    _log.info(
      'nodeType=$nodeType source=${trace.source.name} trigger=$trigger '
      '$outcome durationMs=$durationMs$phases',
    );
  }

  static String _reasonWire(ModelCatalogUnavailableReason reason) =>
      switch (reason) {
        ModelCatalogUnavailableReason.adapterMissing => 'adapter_missing',
        ModelCatalogUnavailableReason.notSignedIn => 'not_signed_in',
        ModelCatalogUnavailableReason.probeFailed => 'probe_failed',
        ModelCatalogUnavailableReason.empty => 'empty',
      };
}
