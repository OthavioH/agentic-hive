import 'dart:async';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_probe.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/usage_snapshot_repository.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/usage_threshold_detector.dart';
import 'package:agentic_hive_backend/src/domain/settings/settings_service.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';

final class _Lane {
  HarnessUsage? lastValid;
  bool isStale = false;
  int failureStreak = 0;
  DateTime? nextRetryAt;
  DateTime? lastPassivePublishAt;
  Future<void>? inFlight;
}

/// Manages per-harness usage limit lanes, SQLite snapshot hydration,
/// background refresh with exponential backoff, and progressive updates.
final class HarnessUsageService {
  /// Creates a harness usage service.
  new({
    required this._harnessService,
    required this._settingsService,
    required this._probes,
    required this._thresholdDetector,
    required this._snapshots,
    DateTime Function()? now,
    this._freshnessTtl = const Duration(minutes: 5),
    this._backgroundInterval = const Duration(minutes: 15),
    this._staleRetention = const Duration(minutes: 30),
    this._backoffBase = const Duration(seconds: 30),
    this._schedulerTick = const Duration(seconds: 30),
    this._passiveThrottle = const Duration(seconds: 30),
  }) : _now = now ?? DateTime.now;

  static final _log = Logger('harness_usage');

  final HarnessService _harnessService;
  final SettingsService _settingsService;
  final HarnessUsageProbeRegistry _probes;
  final UsageThresholdDetector _thresholdDetector;
  final UsageSnapshotRepository _snapshots;
  final DateTime Function() _now;
  final Duration _freshnessTtl;
  final Duration _backgroundInterval;
  final Duration _staleRetention;
  final Duration _backoffBase;
  final Duration _schedulerTick;
  final Duration _passiveThrottle;

  final Map<HarnessId, _Lane> _lanes = {};
  final StreamController<HarnessUsageReport> _updatesController =
      StreamController<HarnessUsageReport>.broadcast();

  Timer? _timer;
  StreamSubscription<HarnessInfo>? _statusSub;
  bool _started = false;
  bool _disposed = false;

  /// Broadcast stream of progressive [HarnessUsageReport] snapshots.
  Stream<HarnessUsageReport> get updates => _updatesController.stream;

  /// Hydrates persisted snapshots, subscribes to harness status updates, starts
  /// the background scheduler tick, and kicks off a parallel warm-up.
  ///
  /// Calling this more than once has no effect.
  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    await _hydrate();
    if (_disposed) return;
    _statusSub = _harnessService.statusUpdates.listen(_onStatus);
    _timer = Timer.periodic(_schedulerTick, (_) => unawaited(_tick()));
    unawaited(warmUp());
  }

  /// Starts probes in parallel for every ready harness that has a registered
  /// probe.
  Future<void> warmUp() async {
    if (_disposed) return;
    final result = await _harnessService.listHarnesses();
    switch (result) {
      case Success(:final value):
        for (final info in value) {
          if (info.status == HarnessStatus.ready && _probes[info.id] != null) {
            _startLane(info.id);
          }
        }
      case FailureResult(:final failure):
        _log.warning(
          LogEvent(
            'harness_usage.warmup_failed',
            fields: {'reason': failure.message},
          ),
        );
    }
  }

  /// Returns the current [HarnessUsageReport] immediately without awaiting any
  /// probe, starting due (or all, when [refresh] is `true`) ready lanes in the
  /// background.
  Future<Result<HarnessUsageReport>> read({bool refresh = false}) async {
    final harnessesResult = await _harnessService.listHarnesses();
    final List<HarnessInfo> harnesses;
    switch (harnessesResult) {
      case Success(:final value):
        harnesses = value;
      case FailureResult(:final failure):
        return FailureResult(failure);
    }

    final now = _now();
    for (final info in harnesses) {
      if (info.status == HarnessStatus.ready && _probes[info.id] != null) {
        final lane = _laneFor(info.id);
        if (refresh || _isDue(lane, now)) {
          _startLane(info.id);
        }
      }
    }

    return Success(_buildReport(harnesses));
  }

  /// Triggers an immediate single-flight refresh for [id], bypassing TTL and
  /// backoff, and returns the current [HarnessUsageReport].
  Future<Result<HarnessUsageReport>> refreshHarness(HarnessId id) async {
    if (_probes[id] == null) {
      return FailureResult(
        ConflictFailure('${id.displayName} does not support usage limits.'),
      );
    }

    final harnessesResult = await _harnessService.listHarnesses();
    final List<HarnessInfo> harnesses;
    switch (harnessesResult) {
      case Success(:final value):
        harnesses = value;
      case FailureResult(:final failure):
        return FailureResult(failure);
    }

    final info = harnesses.where((h) => h.id == id).firstOrNull;
    if (info == null || info.status != HarnessStatus.ready) {
      return FailureResult(ConflictFailure('${id.displayName} is not ready.'));
    }

    _startLane(id);
    return Success(_buildReport(harnesses));
  }

  /// Merges passively observed [windows] (for example from a headless CLI
  /// `rate_limit_event`) into the lane for [id], clearing stale/backoff state
  /// and publishing/persisting immediately on significant changes or at most
  /// once per passive throttle interval.
  Future<void> ingestPassiveUsage(
    HarnessId id,
    List<UsageLimitWindow> windows,
  ) async {
    if (_disposed || windows.isEmpty) return;

    final now = _now();
    final lane = _laneFor(id);
    final previous = lane.lastValid == null
        ? null
        : _prune(lane.lastValid!, now);

    final incomingById = <String, UsageLimitWindow>{
      for (final w in windows) w.id: w,
    };
    final prevUnnamed = previous?.groups
        .where((g) => g.name == null)
        .firstOrNull;
    final prevById = <String, UsageLimitWindow>{
      if (prevUnnamed != null)
        for (final w in prevUnnamed.windows) w.id: w,
    };

    final List<UsageLimitGroup> merged;
    if (previous == null || prevUnnamed == null) {
      merged = <UsageLimitGroup>[
        UsageLimitGroup(windows: windows),
        if (previous != null) ...previous.groups,
      ];
    } else {
      final matched = <String>{};
      final mergedUnnamed = <UsageLimitWindow>[];
      for (final w in prevUnnamed.windows) {
        final replacement = incomingById[w.id];
        if (replacement != null) {
          matched.add(w.id);
          mergedUnnamed.add(replacement);
        } else {
          mergedUnnamed.add(w);
        }
      }
      for (final w in windows) {
        if (!matched.contains(w.id)) mergedUnnamed.add(w);
      }
      merged = <UsageLimitGroup>[
        for (final g in previous.groups)
          if (identical(g, prevUnnamed))
            g.copyWith(windows: mergedUnnamed)
          else
            g,
      ];
    }

    final significant = windows.any((w) {
      final prev = prevById[w.id];
      if (prev == null) return true;
      return (prev.usedFraction * 100).round() !=
              (w.usedFraction * 100).round() ||
          UsageThresholdDetector.thresholdFor(prev.usedFraction) !=
              UsageThresholdDetector.thresholdFor(w.usedFraction);
    });

    final usage = HarnessUsage(harnessId: id, checkedAt: now, groups: merged);
    lane
      ..lastValid = usage
      ..isStale = false
      ..failureStreak = 0
      ..nextRetryAt = null;

    for (final w in windows) {
      final prev = prevById[w.id];
      final resetsAt = w.resetsAt;
      if (prev == null || prev.resetsAt != null || resetsAt == null) continue;
      final prevBand = UsageThresholdDetector.thresholdFor(prev.usedFraction);
      final newBand = UsageThresholdDetector.thresholdFor(w.usedFraction);
      if (prevBand != null && newBand != null && newBand <= prevBand) {
        await _thresholdDetector.recordWithoutEmitting(
          harnessId: id,
          windowId: w.id,
          resetsAt: resetsAt,
          threshold: prevBand,
        );
        if (_disposed) return;
      }
    }

    if (significant) {
      await _thresholdDetector.check(usage);
      if (_disposed) return;
    } else if (lane.lastPassivePublishAt != null &&
        now.difference(lane.lastPassivePublishAt!) < _passiveThrottle) {
      return;
    }

    lane.lastPassivePublishAt = now;
    await _saveSnapshot(id, usage);
    await _publish();
  }

  /// Cancels timers and subscriptions and closes [updates].
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    await _statusSub?.cancel();
    _statusSub = null;
    await _updatesController.close();
  }

  _Lane _laneFor(HarnessId id) => _lanes.putIfAbsent(id, _Lane.new);

  bool _isDue(_Lane lane, DateTime now) {
    final retryAt = lane.nextRetryAt;
    if (retryAt != null) {
      return !retryAt.isAfter(now);
    }
    final last = lane.lastValid;
    return last == null || now.difference(last.checkedAt) >= _freshnessTtl;
  }

  void _startLane(HarnessId id) {
    if (_disposed) return;
    final lane = _laneFor(id);
    if (lane.inFlight != null) return;
    lane.inFlight = _probe(id).whenComplete(() {
      lane.inFlight = null;
      unawaited(_publish());
    });
    unawaited(_publish());
  }

  Future<void> _probe(HarnessId id) async {
    final probe = _probes[id];
    if (probe == null) return;

    String? override;
    final settingsResult = await _settingsService.getSettings();
    switch (settingsResult) {
      case Success(:final value):
        override = value.harnessOverrides[id];
      case FailureResult(:final failure):
        _log.warning(
          LogEvent(
            'harness_usage.settings_read_failed',
            fields: {'harnessId': id.wireName, 'reason': failure.message},
          ),
        );
    }

    Result<List<UsageLimitGroup>> result;
    try {
      result = await probe.probe(
        executableOverride: override,
        executablePath: _harnessService.cachedInfo(id)?.executablePath,
      );
    } on Object catch (error, stackTrace) {
      _log.warning(
        LogEvent(
          'harness_usage.probe_failed',
          fields: {'harnessId': id.wireName, 'reason': error.toString()},
        ),
        error,
        stackTrace,
      );
      result = FailureResult(HarnessUsageProbeFailure(error.toString()));
    }

    if (_disposed ||
        _harnessService.cachedInfo(id)?.status != HarnessStatus.ready) {
      return;
    }

    final lane = _laneFor(id);
    switch (result) {
      case Success(:final value):
        final now = _now();
        final previous = lane.lastValid == null
            ? null
            : _prune(lane.lastValid!, now);
        final usage = HarnessUsage(
          harnessId: id,
          checkedAt: now,
          groups: _carryResetsAt(value, previous),
        );
        lane
          ..lastValid = usage
          ..isStale = false
          ..failureStreak = 0
          ..nextRetryAt = null;
        await _thresholdDetector.check(usage);
        if (_disposed) return;
        await _saveSnapshot(id, usage);
      case FailureResult(:final failure):
        _log.warning(
          LogEvent(
            'harness_usage.probe_failed',
            fields: {'harnessId': id.wireName, 'reason': failure.message},
          ),
        );
        lane
          ..failureStreak += 1
          ..nextRetryAt = _now().add(_backoff(lane.failureStreak))
          ..isStale = lane.lastValid != null;
    }
  }

  List<UsageLimitGroup> _carryResetsAt(
    List<UsageLimitGroup> groups,
    HarnessUsage? previous,
  ) {
    if (previous == null) return groups;
    final prevResetsById = <String, DateTime>{
      for (final g in previous.groups)
        for (final w in g.windows)
          if (w.resetsAt != null) w.id: w.resetsAt!,
    };
    if (prevResetsById.isEmpty) return groups;
    return [
      for (final g in groups)
        g.copyWith(
          windows: [
            for (final w in g.windows)
              if (w.resetsAt == null && prevResetsById[w.id] != null)
                w.copyWith(resetsAt: prevResetsById[w.id])
              else
                w,
          ],
        ),
    ];
  }

  Future<void> _saveSnapshot(HarnessId id, HarnessUsage usage) async {
    final saveResult = await _snapshots.save(usage);
    if (saveResult case FailureResult(:final failure)) {
      _log.warning(
        LogEvent(
          'harness_usage.snapshot_save_failed',
          fields: {'harnessId': id.wireName, 'reason': failure.message},
        ),
      );
    }
  }

  // Exponential backoff: 30s, 60s, 120s, 240s, 480s, 900s (15m cap).
  Duration _backoff(int failureStreak) {
    final shift = (failureStreak - 1).clamp(0, 10);
    final candidate = _backoffBase * (1 << shift);
    return candidate > _backgroundInterval ? _backgroundInterval : candidate;
  }

  HarnessUsage? _prune(HarnessUsage usage, DateTime now) {
    if (now.difference(usage.checkedAt) > _staleRetention) return null;
    final groups = <UsageLimitGroup>[];
    for (final group in usage.groups) {
      final windows = [
        for (final window in group.windows)
          if (window.resetsAt == null || window.resetsAt!.isAfter(now)) window,
      ];
      if (windows.isNotEmpty) {
        groups.add(group.copyWith(windows: windows));
      }
    }
    if (groups.isEmpty) return null;
    return usage.copyWith(groups: groups);
  }

  bool _pruneLanes(DateTime now) {
    var changed = false;
    for (final entry in _lanes.entries) {
      final lane = entry.value;
      final last = lane.lastValid;
      if (last == null) continue;
      final pruned = _prune(last, now);
      if (pruned == null) {
        lane
          ..lastValid = null
          ..isStale = false;
        if (!_disposed) {
          unawaited(_snapshots.delete(entry.key));
        }
        changed = true;
      } else if (pruned != last) {
        lane.lastValid = pruned;
        changed = true;
      }
    }
    return changed;
  }

  HarnessUsageReport _buildReport(List<HarnessInfo> harnesses) {
    _pruneLanes(_now());
    final items = <HarnessUsage>[];
    var anyRefreshing = false;
    for (final info in harnesses) {
      if (info.status != HarnessStatus.ready || _probes[info.id] == null) {
        continue;
      }
      final lane = _lanes[info.id];
      if (lane == null) continue;
      final refreshing = lane.inFlight != null;
      if (refreshing) anyRefreshing = true;
      final last = lane.lastValid;
      if (last != null) {
        items.add(
          last.copyWith(isRefreshing: refreshing, isStale: lane.isStale),
        );
      }
    }
    return HarnessUsageReport(harnesses: items, anyRefreshing: anyRefreshing);
  }

  Future<void> _publish() async {
    if (_disposed) return;
    final result = await _harnessService.listHarnesses();
    if (_disposed || _updatesController.isClosed) return;
    if (result case Success(:final value)) {
      _updatesController.add(_buildReport(value));
    }
  }

  Future<void> _hydrate() async {
    final result = await _snapshots.loadAll();
    switch (result) {
      case FailureResult(:final failure):
        _log.warning(
          LogEvent(
            'harness_usage.hydrate_failed',
            fields: {'reason': failure.message},
          ),
        );
      case Success(:final value):
        final now = _now();
        for (final snapshot in value) {
          final pruned = _prune(snapshot, now);
          if (pruned == null) {
            unawaited(_snapshots.delete(snapshot.harnessId));
          } else {
            _laneFor(snapshot.harnessId)
              ..lastValid = pruned
              ..isStale = true;
          }
        }
    }
  }

  void _onStatus(HarnessInfo info) {
    if (_disposed || _probes[info.id] == null) return;
    final lane = _laneFor(info.id);
    if (info.status == HarnessStatus.ready) {
      final now = _now();
      final last = lane.lastValid;
      if (last == null ||
          lane.isStale ||
          now.difference(last.checkedAt) >= _freshnessTtl) {
        _startLane(info.id);
      }
    } else if (lane.lastValid != null || lane.isStale) {
      lane
        ..lastValid = null
        ..isStale = false
        ..failureStreak = 0
        ..nextRetryAt = null;
      unawaited(_snapshots.delete(info.id));
      unawaited(_publish());
    }
  }

  Future<void> _tick() async {
    if (_disposed) return;
    final now = _now();
    if (_pruneLanes(now)) {
      unawaited(_publish());
    }
    for (final id in _probes.harnessIds) {
      if (_harnessService.cachedInfo(id)?.status != HarnessStatus.ready) {
        continue;
      }
      final lane = _laneFor(id);
      final retryAt = lane.nextRetryAt;
      final due = retryAt != null
          ? !retryAt.isAfter(now)
          : (lane.lastValid == null ||
                now.difference(lane.lastValid!.checkedAt) >=
                    _backgroundInterval);
      if (due) {
        _startLane(id);
      }
    }
  }
}
