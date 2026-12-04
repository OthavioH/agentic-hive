import 'dart:async';

import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_probe.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/usage_threshold_detector.dart';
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
    required this._thresholdDetector,
    DateTime Function()? now,
    this._ttl = const Duration(minutes: 5),
    this._backgroundInterval = const Duration(minutes: 15),
  }) : _now = now ?? DateTime.now;

  static final _log = Logger('harness_usage');

  final HarnessService _harnessService;
  final SettingsService _settingsService;
  final HarnessUsageProbeRegistry _probes;
  final UsageThresholdDetector _thresholdDetector;
  final DateTime Function() _now;
  final Duration _ttl;
  final Duration _backgroundInterval;

  final Map<HarnessId, ({HarnessUsage? usage, DateTime probedAt})> _cache = {};
  final Map<HarnessId, Future<HarnessUsage?>> _inFlight = {};
  Timer? _timer;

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

    final overridesResult = await _readOverrides();
    final Map<HarnessId, String> overrides;
    switch (overridesResult) {
      case Success(:final value):
        overrides = value;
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

  /// Starts the periodic background refresh timer for previously successful
  /// harnesses. Calling this more than once has no effect.
  void startBackgroundRefresh() {
    if (_timer != null) return;
    _timer = Timer.periodic(
      _backgroundInterval,
      (_) => unawaited(_refreshSucceeded()),
    );
  }

  /// Stops the background refresh timer.
  void dispose() {
    _timer?.cancel();
    _timer = null;
  }

  Future<Result<Map<HarnessId, String>>> _readOverrides() async {
    final settingsResult = await _settingsService.getSettings();
    return switch (settingsResult) {
      Success(:final value) => Success(value.harnessOverrides),
      FailureResult(:final failure) => FailureResult(failure),
    };
  }

  Future<void> _refreshSucceeded() async {
    final ids = [
      for (final entry in _cache.entries)
        if (entry.value.usage != null) entry.key,
    ];
    if (ids.isEmpty) return;

    final overridesResult = await _readOverrides();
    final Map<HarnessId, String> overrides;
    switch (overridesResult) {
      case Success(:final value):
        overrides = value;
      case FailureResult(:final failure):
        _log.warning(
          LogEvent(
            'harness_usage.background_refresh_failed',
            fields: {'reason': failure.message},
          ),
        );
        return;
    }

    await Future.wait([
      for (final id in ids) _usageFor(id, overrides[id], refresh: true),
    ]);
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
      switch (result) {
        case Success(:final value):
          final usage = HarnessUsage(
            harnessId: id,
            checkedAt: _now(),
            groups: value,
          );
          await _thresholdDetector.check(usage);
          return usage;
        case FailureResult(:final failure):
          return _logFailure(id, failure.message);
      }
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
