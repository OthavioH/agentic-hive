import 'dart:async';

import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'usage_limits_controller.g.dart';

/// View state for the Overview harness usage limits section.
@immutable
final class UsageLimitsState {
  /// Creates a [UsageLimitsState].
  const new({required this.report, this.isRefreshing = false});

  /// Current harness usage report.
  final AsyncValue<HarnessUsageReport> report;

  /// Whether a manual refresh is in flight while keeping existing data.
  final bool isRefreshing;

  /// Returns a copy with updated fields.
  UsageLimitsState copyWith({
    AsyncValue<HarnessUsageReport>? report,
    bool? isRefreshing,
  }) {
    return UsageLimitsState(
      report: report ?? this.report,
      isRefreshing: isRefreshing ?? this.isRefreshing,
    );
  }
}

/// Manages loading and refreshing [HarnessUsageReport] for Overview.
@riverpod
class UsageLimitsController extends _$UsageLimitsController {
  int _loadToken = 0;

  @override
  UsageLimitsState build() {
    _loadToken = 0;
    unawaited(Future.microtask(() => _load(refresh: false)));
    return const UsageLimitsState(report: AsyncLoading<HarnessUsageReport>());
  }

  /// Forces a live usage refresh (`refresh=true`) while preserving existing
  /// data.
  Future<void> refresh() async {
    if (state.report.hasValue) {
      state = state.copyWith(isRefreshing: true);
    }
    await _load(refresh: true);
  }

  Future<void> _load({required bool refresh}) async {
    final token = ++_loadToken;
    final result = await ref.read(getUsageLimitsUseCaseProvider)(
      refresh: refresh,
    );
    if (!ref.mounted || token != _loadToken) return;

    switch (result) {
      case Success<HarnessUsageReport>(:final value):
        state = state.copyWith(
          report: AsyncData<HarnessUsageReport>(value),
          isRefreshing: false,
        );
      case FailureResult<HarnessUsageReport>(:final failure):
        debugPrint('Usage limits load failed: $failure');
        if (state.report.hasValue) {
          state = state.copyWith(isRefreshing: false);
        } else {
          state = state.copyWith(
            report: AsyncError<HarnessUsageReport>(failure, StackTrace.current),
            isRefreshing: false,
          );
        }
    }
  }
}
