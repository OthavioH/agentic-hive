import 'dart:async';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/harnesses/usage_limits_repository_impl.dart';
import 'package:agentic_hive_frontend/presentation/overview/controllers/usage_limits_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_usage_limits_repository.dart';

void main() {
  final report = HarnessUsageReport(
    harnesses: <HarnessUsage>[
      HarnessUsage(
        harnessId: HarnessId.codex,
        checkedAt: DateTime.utc(2026, 12, 4, 12),
        groups: const <UsageLimitGroup>[
          UsageLimitGroup(
            windows: <UsageLimitWindow>[
              UsageLimitWindow(
                id: '5h',
                durationMinutes: 300,
                usedFraction: 0.62,
              ),
            ],
          ),
        ],
      ),
    ],
  );

  test('initial load calls read(refresh: false) and sets AsyncData', () async {
    final repo = FakeUsageLimitsRepository(
      nextResult: Success<HarnessUsageReport>(report),
    );
    final container = ProviderContainer.test(
      overrides: [usageLimitsRepositoryProvider.overrideWithValue(repo)],
    )..listen(usageLimitsControllerProvider, (_, _) {});

    final initial = container.read(usageLimitsControllerProvider);
    expect(initial.report, isA<AsyncLoading<HarnessUsageReport>>());
    expect(initial.isRefreshing, isFalse);

    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    final loaded = container.read(usageLimitsControllerProvider);
    expect(repo.refreshCalls, <bool>[false]);
    expect(loaded.report, AsyncData<HarnessUsageReport>(report));
    expect(loaded.isRefreshing, isFalse);
  });

  test('initial failure with no data sets AsyncError', () async {
    const failure = NetworkFailure('offline');
    final repo = FakeUsageLimitsRepository(
      nextResult: const FailureResult<HarnessUsageReport>(failure),
    );
    final container = ProviderContainer.test(
      overrides: [usageLimitsRepositoryProvider.overrideWithValue(repo)],
    )..listen(usageLimitsControllerProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    final state = container.read(usageLimitsControllerProvider);
    expect(state.report, isA<AsyncError<HarnessUsageReport>>());
    expect(state.isRefreshing, isFalse);
  });

  test(
    'refresh() calls read(refresh: true), sets isRefreshing, keeps data, and '
    'clears flag',
    () async {
      final repo = FakeUsageLimitsRepository(
        nextResult: Success<HarnessUsageReport>(report),
      );
      final container = ProviderContainer.test(
        overrides: [usageLimitsRepositoryProvider.overrideWithValue(repo)],
      )..listen(usageLimitsControllerProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      final completer = Completer<Result<HarnessUsageReport>>();
      repo.pendingCompleter = completer;

      final refreshFuture = container
          .read(usageLimitsControllerProvider.notifier)
          .refresh();

      final pending = container.read(usageLimitsControllerProvider);
      expect(pending.isRefreshing, isTrue);
      expect(pending.report, AsyncData<HarnessUsageReport>(report));
      expect(repo.refreshCalls, <bool>[false, true]);

      const updated = HarnessUsageReport(harnesses: <HarnessUsage>[]);
      completer.complete(const Success<HarnessUsageReport>(updated));
      await refreshFuture;

      final done = container.read(usageLimitsControllerProvider);
      expect(done.isRefreshing, isFalse);
      expect(done.report, const AsyncData<HarnessUsageReport>(updated));
    },
  );

  test('refresh failure keeps existing data and clears isRefreshing', () async {
    final repo = FakeUsageLimitsRepository(
      nextResult: Success<HarnessUsageReport>(report),
    );
    final container = ProviderContainer.test(
      overrides: [usageLimitsRepositoryProvider.overrideWithValue(repo)],
    )..listen(usageLimitsControllerProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    repo.nextResult = const FailureResult<HarnessUsageReport>(
      BackendFailure('boom'),
    );
    await container.read(usageLimitsControllerProvider.notifier).refresh();

    final state = container.read(usageLimitsControllerProvider);
    expect(state.isRefreshing, isFalse);
    expect(state.report, AsyncData<HarnessUsageReport>(report));
  });

  test('disposed controller before response does not throw', () async {
    final completer = Completer<Result<HarnessUsageReport>>();
    final repo = FakeUsageLimitsRepository(pendingCompleter: completer);
    final container = ProviderContainer.test(
      overrides: [usageLimitsRepositoryProvider.overrideWithValue(repo)],
    )..listen(usageLimitsControllerProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    container.dispose();

    completer.complete(Success<HarnessUsageReport>(report));
    await Future<void>.delayed(Duration.zero);
  });
}
