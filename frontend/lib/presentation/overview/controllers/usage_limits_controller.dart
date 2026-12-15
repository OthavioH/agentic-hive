import 'dart:async';

import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/harnesses/watch_usage_updates_use_case.dart';
import 'package:agentic_hive_frontend/presentation/overview/controllers/overview_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'usage_limits_controller.g.dart';

const int _usageAgeTickMinutes = 1;

/// Interval between relative age label updates on usage limit cards.
const Duration usageAgeTickInterval = Duration(minutes: _usageAgeTickMinutes);

/// Provides the current UTC timestamp for relative age labels on usage limit
/// cards, ticking once per minute while watched.
@riverpod
class UsageLimitsNow extends _$UsageLimitsNow {
  @override
  DateTime build() {
    final clock = ref.watch(overviewClockConfigProvider);
    final timer = clock.createPeriodicTimer(usageAgeTickInterval, (_) {
      if (!ref.mounted) return;
      state = clock.now();
    });
    ref.onDispose(timer.cancel);
    return clock.now();
  }
}

/// View state for the Overview harness usage limits section.
@immutable
final class UsageLimitsState {
  /// Creates a [UsageLimitsState].
  const new({required this.report});

  /// Current harness usage report.
  final AsyncValue<HarnessUsageReport> report;

  /// Returns a copy with updated fields.
  UsageLimitsState copyWith({AsyncValue<HarnessUsageReport>? report}) {
    return UsageLimitsState(report: report ?? this.report);
  }
}

/// Manages loading, live WebSocket updates, and refreshing [HarnessUsageReport]
/// for Overview.
@Riverpod(keepAlive: true)
class UsageLimitsController extends _$UsageLimitsController {
  static const int _staleAfterMinutes = 5;

  /// Maximum age before a window resume triggers a silent usage refresh.
  static const Duration staleAfter = Duration(minutes: _staleAfterMinutes);

  int _loadToken = 0;
  bool _loadedOnce = false;
  bool _focusReadInFlight = false;
  StreamSubscription<HarnessUsageReport>? _sub;

  @override
  UsageLimitsState build() {
    _loadToken = 0;
    _loadedOnce = false;
    _focusReadInFlight = false;
    unawaited(_sub?.cancel());
    _sub = null;

    ref.listen<WatchUsageUpdatesUseCase>(watchUsageUpdatesUseCaseProvider, (
      prev,
      next,
    ) {
      _subscribe(next);
      if (prev != null && _loadedOnce) {
        unawaited(_load(refresh: false));
      }
    }, fireImmediately: true);

    ref.onDispose(() {
      unawaited(_sub?.cancel());
      _sub = null;
    });

    unawaited(Future<void>.microtask(() => _load(refresh: false)));
    return const UsageLimitsState(report: AsyncLoading<HarnessUsageReport>());
  }

  /// Forces a live usage refresh (`refresh=true`) while preserving existing
  /// data.
  Future<void> refreshAll() => _load(refresh: true);

  /// Optimistically marks [id] as refreshing and posts a single-harness
  /// refresh request, clearing the flag quietly on failure.
  Future<void> refreshHarness(HarnessId id) async {
    _setHarnessRefreshing(id, isRefreshing: true);
    final result = await ref.read(refreshHarnessUsageUseCaseProvider)(id);
    if (!ref.mounted) return;

    switch (result) {
      case Success<HarnessUsageReport>(:final value):
        state = state.copyWith(report: AsyncData<HarnessUsageReport>(value));
      case FailureResult<HarnessUsageReport>(:final failure):
        debugPrint('Usage limits harness refresh failed: $failure');
        _setHarnessRefreshing(id, isRefreshing: false);
    }
  }

  /// Silently checks for fresh usage data when the window regains focus if
  /// existing data is missing, stale, or older than [staleAfter].
  Future<void> onWindowResumed() async {
    if (state.report is AsyncLoading<HarnessUsageReport> &&
        !state.report.hasValue) {
      return;
    }
    if (_focusReadInFlight) return;

    final current = state.report.asData?.value;
    final now = ref.read(overviewClockConfigProvider).now();
    final needsRefresh =
        current == null ||
        current.harnesses.any(
          (harness) =>
              harness.isStale || now.difference(harness.checkedAt) > staleAfter,
        );
    if (!needsRefresh) return;

    _focusReadInFlight = true;
    try {
      await _load(refresh: false);
    } finally {
      _focusReadInFlight = false;
    }
  }

  void _subscribe(WatchUsageUpdatesUseCase watchUsageUpdates) {
    unawaited(_sub?.cancel());
    _sub = watchUsageUpdates().listen((report) {
      if (!ref.mounted) return;
      state = state.copyWith(report: AsyncData<HarnessUsageReport>(report));
    });
  }

  void _setHarnessRefreshing(HarnessId id, {required bool isRefreshing}) {
    final current = state.report.asData?.value;
    if (current == null) return;
    final updated = current.copyWith(
      harnesses: current.harnesses
          .map(
            (harness) => harness.harnessId == id
                ? harness.copyWith(isRefreshing: isRefreshing)
                : harness,
          )
          .toList(),
    );
    state = state.copyWith(report: AsyncData<HarnessUsageReport>(updated));
  }

  Future<void> _load({required bool refresh}) async {
    final token = ++_loadToken;
    final result = await ref.read(getUsageLimitsUseCaseProvider)(
      refresh: refresh,
    );
    if (!ref.mounted) return;
    _loadedOnce = true;
    if (token != _loadToken) return;

    switch (result) {
      case Success<HarnessUsageReport>(:final value):
        state = state.copyWith(report: AsyncData<HarnessUsageReport>(value));
      case FailureResult<HarnessUsageReport>(:final failure):
        debugPrint('Usage limits load failed: $failure');
        if (!state.report.hasValue) {
          state = state.copyWith(
            report: AsyncError<HarnessUsageReport>(failure, StackTrace.current),
          );
        }
    }
  }
}
