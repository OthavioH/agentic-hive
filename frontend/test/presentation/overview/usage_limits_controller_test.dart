import 'dart:async';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/harnesses/usage_limits_repository_impl.dart';
import 'package:agentic_hive_frontend/presentation/overview/controllers/overview_controller.dart';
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

    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    final loaded = container.read(usageLimitsControllerProvider);
    expect(repo.refreshCalls, <bool>[false]);
    expect(loaded.report, AsyncData<HarnessUsageReport>(report));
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
  });

  test('refreshAll() calls read(refresh: true) and keeps existing data while '
      'pending', () async {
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
        .refreshAll();

    final pending = container.read(usageLimitsControllerProvider);
    expect(pending.report, AsyncData<HarnessUsageReport>(report));
    expect(repo.refreshCalls, <bool>[false, true]);

    const updated = HarnessUsageReport(harnesses: <HarnessUsage>[]);
    completer.complete(const Success<HarnessUsageReport>(updated));
    await refreshFuture;

    final done = container.read(usageLimitsControllerProvider);
    expect(done.report, const AsyncData<HarnessUsageReport>(updated));
  });

  test('refreshAll failure keeps existing data', () async {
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
    await container.read(usageLimitsControllerProvider.notifier).refreshAll();

    final state = container.read(usageLimitsControllerProvider);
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

  test('WS usage.updated frame replaces report', () async {
    final repo = FakeUsageLimitsRepository(
      nextResult: Success<HarnessUsageReport>(report),
    );
    final container = ProviderContainer.test(
      overrides: [usageLimitsRepositoryProvider.overrideWithValue(repo)],
    )..listen(usageLimitsControllerProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    const pushed = HarnessUsageReport(
      harnesses: <HarnessUsage>[],
      anyRefreshing: true,
    );
    repo.updates.add(pushed);
    await Future<void>.delayed(Duration.zero);

    expect(
      container.read(usageLimitsControllerProvider).report,
      const AsyncData<HarnessUsageReport>(pushed),
    );
  });

  test('WS usage.updated frame recovers from AsyncError', () async {
    final repo = FakeUsageLimitsRepository(
      nextResult: const FailureResult<HarnessUsageReport>(
        NetworkFailure('offline'),
      ),
    );
    final container = ProviderContainer.test(
      overrides: [usageLimitsRepositoryProvider.overrideWithValue(repo)],
    )..listen(usageLimitsControllerProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(
      container.read(usageLimitsControllerProvider).report,
      isA<AsyncError<HarnessUsageReport>>(),
    );

    repo.updates.add(report);
    await Future<void>.delayed(Duration.zero);

    expect(
      container.read(usageLimitsControllerProvider).report,
      AsyncData<HarnessUsageReport>(report),
    );
  });

  test('reconnect resubscribes to new stream and calls read(false) without '
      'passing through AsyncLoading', () async {
    final repo1 = FakeUsageLimitsRepository(
      nextResult: Success<HarnessUsageReport>(report),
    );
    final repo2 = FakeUsageLimitsRepository(
      nextResult: Success<HarnessUsageReport>(report),
    );
    var currentRepo = repo1;
    final container = ProviderContainer.test(
      overrides: [
        usageLimitsRepositoryProvider.overrideWith((ref) => currentRepo),
      ],
    );
    final seenStates = <AsyncValue<HarnessUsageReport>>[];
    container.listen(
      usageLimitsControllerProvider,
      (_, next) => seenStates.add(next.report),
    );

    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    seenStates.clear();

    currentRepo = repo2;
    container.invalidate(usageLimitsRepositoryProvider);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    expect(repo2.refreshCalls, <bool>[false]);
    expect(
      seenStates.any((s) => s is AsyncLoading<HarnessUsageReport>),
      isFalse,
    );

    const fromNewStream = HarnessUsageReport(
      harnesses: <HarnessUsage>[],
      anyRefreshing: true,
    );
    repo2.updates.add(fromNewStream);
    await Future<void>.delayed(Duration.zero);

    expect(
      container.read(usageLimitsControllerProvider).report,
      const AsyncData<HarnessUsageReport>(fromNewStream),
    );
  });

  test('controller is keepAlive after listener is removed', () async {
    final repo = FakeUsageLimitsRepository(
      nextResult: Success<HarnessUsageReport>(report),
    );
    final container = ProviderContainer.test(
      overrides: [usageLimitsRepositoryProvider.overrideWithValue(repo)],
    );
    final sub = container.listen(usageLimitsControllerProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    sub.close();
    await container.pump();

    expect(
      container.read(usageLimitsControllerProvider).report,
      AsyncData<HarnessUsageReport>(report),
    );
    expect(repo.refreshCalls, <bool>[false]);
  });

  test(
    'refreshHarness sets only target harness isRefreshing while pending, then '
    'applies response',
    () async {
      final twoHarnesses = HarnessUsageReport(
        harnesses: <HarnessUsage>[
          report.harnesses.first,
          HarnessUsage(
            harnessId: HarnessId.claudeCode,
            checkedAt: DateTime.utc(2026, 12, 4, 12),
            groups: const <UsageLimitGroup>[],
          ),
        ],
      );
      final repo = FakeUsageLimitsRepository(
        nextResult: Success<HarnessUsageReport>(twoHarnesses),
      );
      final container = ProviderContainer.test(
        overrides: [usageLimitsRepositoryProvider.overrideWithValue(repo)],
      )..listen(usageLimitsControllerProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      final completer = Completer<Result<HarnessUsageReport>>();
      repo.harnessCompleter = completer;

      final future = container
          .read(usageLimitsControllerProvider.notifier)
          .refreshHarness(HarnessId.codex);

      final pending = container
          .read(usageLimitsControllerProvider)
          .report
          .requireValue;
      expect(pending.harnesses[0].isRefreshing, isTrue);
      expect(pending.harnesses[1].isRefreshing, isFalse);
      expect(repo.harnessRefreshCalls, <HarnessId>[HarnessId.codex]);

      const updated = HarnessUsageReport(harnesses: <HarnessUsage>[]);
      completer.complete(const Success<HarnessUsageReport>(updated));
      await future;

      expect(
        container.read(usageLimitsControllerProvider).report,
        const AsyncData<HarnessUsageReport>(updated),
      );
    },
  );

  test(
    'refreshHarness failure clears isRefreshing and keeps existing data',
    () async {
      final repo = FakeUsageLimitsRepository(
        nextResult: Success<HarnessUsageReport>(report),
      );
      final container = ProviderContainer.test(
        overrides: [usageLimitsRepositoryProvider.overrideWithValue(repo)],
      )..listen(usageLimitsControllerProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      repo.nextHarnessResult = const FailureResult<HarnessUsageReport>(
        BackendFailure('409'),
      );
      await container
          .read(usageLimitsControllerProvider.notifier)
          .refreshHarness(HarnessId.codex);

      final current = container
          .read(usageLimitsControllerProvider)
          .report
          .requireValue;
      expect(current.harnesses.first.isRefreshing, isFalse);
      expect(current, report);
    },
  );

  group('onWindowResumed', () {
    test('does nothing when data is fresh (2m old)', () async {
      final now = DateTime.utc(2026, 12, 4, 12, 2);
      final repo = FakeUsageLimitsRepository(
        nextResult: Success<HarnessUsageReport>(report),
      );
      final container = ProviderContainer.test(
        overrides: [
          usageLimitsRepositoryProvider.overrideWithValue(repo),
          overviewClockConfigProvider.overrideWithValue(
            OverviewClockConfig(now: () => now),
          ),
        ],
      )..listen(usageLimitsControllerProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      await container
          .read(usageLimitsControllerProvider.notifier)
          .onWindowResumed();

      expect(repo.refreshCalls, <bool>[false]);
    });

    test('calls read(false) when data is > 5m old (6m)', () async {
      final now = DateTime.utc(2026, 12, 4, 12, 6);
      final repo = FakeUsageLimitsRepository(
        nextResult: Success<HarnessUsageReport>(report),
      );
      final container = ProviderContainer.test(
        overrides: [
          usageLimitsRepositoryProvider.overrideWithValue(repo),
          overviewClockConfigProvider.overrideWithValue(
            OverviewClockConfig(now: () => now),
          ),
        ],
      )..listen(usageLimitsControllerProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      await container
          .read(usageLimitsControllerProvider.notifier)
          .onWindowResumed();

      expect(repo.refreshCalls, <bool>[false, false]);
    });

    test('calls read(false) when any harness isStale', () async {
      final now = DateTime.utc(2026, 12, 4, 12, 1);
      final staleReport = HarnessUsageReport(
        harnesses: <HarnessUsage>[
          report.harnesses.first.copyWith(isStale: true),
        ],
      );
      final repo = FakeUsageLimitsRepository(
        nextResult: Success<HarnessUsageReport>(staleReport),
      );
      final container = ProviderContainer.test(
        overrides: [
          usageLimitsRepositoryProvider.overrideWithValue(repo),
          overviewClockConfigProvider.overrideWithValue(
            OverviewClockConfig(now: () => now),
          ),
        ],
      )..listen(usageLimitsControllerProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      await container
          .read(usageLimitsControllerProvider.notifier)
          .onWindowResumed();

      expect(repo.refreshCalls, <bool>[false, false]);
    });

    test('calls read(false) when report is AsyncError', () async {
      final now = DateTime.utc(2026, 12, 4, 12, 1);
      final repo = FakeUsageLimitsRepository(
        nextResult: const FailureResult<HarnessUsageReport>(
          NetworkFailure('offline'),
        ),
      );
      final container = ProviderContainer.test(
        overrides: [
          usageLimitsRepositoryProvider.overrideWithValue(repo),
          overviewClockConfigProvider.overrideWithValue(
            OverviewClockConfig(now: () => now),
          ),
        ],
      )..listen(usageLimitsControllerProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      await container
          .read(usageLimitsControllerProvider.notifier)
          .onWindowResumed();

      expect(repo.refreshCalls, <bool>[false, false]);
    });

    test('skips when still in initial AsyncLoading', () async {
      final completer = Completer<Result<HarnessUsageReport>>();
      final repo = FakeUsageLimitsRepository(pendingCompleter: completer);
      final container = ProviderContainer.test(
        overrides: [usageLimitsRepositoryProvider.overrideWithValue(repo)],
      )..listen(usageLimitsControllerProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);

      await container
          .read(usageLimitsControllerProvider.notifier)
          .onWindowResumed();

      expect(repo.refreshCalls, <bool>[false]);
    });

    test(
      'coalesces concurrent onWindowResumed calls while in flight',
      () async {
        final now = DateTime.utc(2026, 12, 4, 12, 6);
        final repo = FakeUsageLimitsRepository(
          nextResult: Success<HarnessUsageReport>(report),
        );
        final container = ProviderContainer.test(
          overrides: [
            usageLimitsRepositoryProvider.overrideWithValue(repo),
            overviewClockConfigProvider.overrideWithValue(
              OverviewClockConfig(now: () => now),
            ),
          ],
        )..listen(usageLimitsControllerProvider, (_, _) {});
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        final completer = Completer<Result<HarnessUsageReport>>();
        repo.pendingCompleter = completer;

        final notifier = container.read(usageLimitsControllerProvider.notifier);
        final f1 = notifier.onWindowResumed();
        final f2 = notifier.onWindowResumed();

        expect(repo.refreshCalls, <bool>[false, false]);
        completer.complete(Success<HarnessUsageReport>(report));
        await Future.wait(<Future<void>>[f1, f2]);
        expect(repo.refreshCalls, <bool>[false, false]);
      },
    );
  });
}
