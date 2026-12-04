import 'dart:async';

import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_probe.dart';
import 'package:agentic_hive_backend/src/domain/settings/settings_service.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';

/// Reads local usage limits for ready harnesses using registered probes,
/// caching results for [_ttl] and deduplicating concurrent probes.
final class HarnessUsageService {
  /// Creates a harness usage service.
  new({
    required this._harnessService,
    required this._settingsService,
    required this._probes,
    DateTime Function()? now,
    this._ttl = const Duration(minutes: 5),
  }) : _now = now ?? DateTime.now;

  static final _log = Logger('harness_usage');

  final HarnessService _harnessService;
  final SettingsService _settingsService;
  final HarnessUsageProbeRegistry _probes;
  final DateTime Function() _now;
  final Duration _ttl;

  final Map<HarnessId, ({HarnessUsage? usage, DateTime probedAt})> _cache = {};
  final Map<HarnessId, Future<HarnessUsage?>> _inFlight = {};

  /// Returns a [HarnessUsageReport] for all ready harnesses with a registered
  /// probe, in `HarnessService.listHarnesses()` order.
  ///
  /// When [refresh] is `true`, fresh cache entries are bypassed and all
  /// eligible probes run in parallel (still deduplicated with any in-flight
  /// probe).
  Future<Result<HarnessUsageReport>> read({bool refresh = false}) async {
    final harnessesResult = await _harnessService.listHarnesses();
    final List<HarnessInfo> harnesses;
    switch (harnessesResult) {
      case Success(:final value):
        harnesses = value;
      case FailureResult(:final failure):
        return FailureResult(failure);
    }

    final settingsResult = await _settingsService.getSettings();
    final Map<HarnessId, String> overrides;
    switch (settingsResult) {
      case Success(:final value):
        overrides = value.harnessOverrides;
      case FailureResult(:final failure):
        return FailureResult(failure);
    }

    final eligible = harnesses.where(
      (info) => info.status == HarnessStatus.ready && _probes[info.id] != null,
    );

    final usages = await Future.wait(
      eligible.map(
        (info) => _usageFor(info.id, overrides[info.id], refresh: refresh),
      ),
    );

    return Success(HarnessUsageReport(harnesses: usages.nonNulls.toList()));
  }

  Future<HarnessUsage?> _usageFor(
    HarnessId id,
    String? executableOverride, {
    required bool refresh,
  }) {
    final existing = _inFlight[id];
    if (existing != null) return existing;

    if (!refresh) {
      final cached = _cache[id];
      if (cached != null && _now().difference(cached.probedAt) < _ttl) {
        return Future.value(cached.usage);
      }
    }

    final future = _runProbe(id, executableOverride)
        .then((usage) {
          _cache[id] = (usage: usage, probedAt: _now());
          return usage;
        })
        .whenComplete(() {
          unawaited(_inFlight.remove(id));
        });
    _inFlight[id] = future;
    return future;
  }

  Future<HarnessUsage?> _runProbe(
    HarnessId id,
    String? executableOverride,
  ) async {
    final probe = _probes[id];
    if (probe == null) return null;

    try {
      final result = await probe.probe(executableOverride: executableOverride);
      return switch (result) {
        Success(:final value) => HarnessUsage(
          harnessId: id,
          checkedAt: _now(),
          groups: value,
        ),
        FailureResult(:final failure) => _logFailure(id, failure.message),
      };
    } on Object catch (error, stackTrace) {
      _log.warning(
        LogEvent(
          'harness_usage.probe_failed',
          fields: {'harnessId': id.wireName, 'reason': error.toString()},
        ),
        error,
        stackTrace,
      );
      return null;
    }
  }

  HarnessUsage? _logFailure(HarnessId id, String reason) {
    _log.warning(
      LogEvent(
        'harness_usage.probe_failed',
        fields: {'harnessId': id.wireName, 'reason': reason},
      ),
    );
    return null;
  }
}
