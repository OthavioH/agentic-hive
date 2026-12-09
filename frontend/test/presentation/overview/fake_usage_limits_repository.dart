import 'dart:async';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/harnesses/usage_limits_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

final class FakeUsageLimitsRepository implements UsageLimitsRepository {
  new({
    Result<HarnessUsageReport>? nextResult,
    this.pendingCompleter,
    this.nextHarnessResult,
    this.harnessCompleter,
  }) : nextResult =
           nextResult ??
           const Success<HarnessUsageReport>(
             HarnessUsageReport(harnesses: <HarnessUsage>[]),
           );

  Result<HarnessUsageReport> nextResult;
  Result<HarnessUsageReport>? nextHarnessResult;

  Completer<Result<HarnessUsageReport>>? pendingCompleter;
  Completer<Result<HarnessUsageReport>>? harnessCompleter;
  final List<bool> refreshCalls = <bool>[];
  final List<HarnessId> harnessRefreshCalls = <HarnessId>[];
  final StreamController<UsageLimitThresholdCrossed> crossings =
      StreamController<UsageLimitThresholdCrossed>.broadcast();
  final StreamController<HarnessUsageReport> updates =
      StreamController<HarnessUsageReport>.broadcast();

  @override
  Stream<UsageLimitThresholdCrossed> watchThresholdCrossings() =>
      crossings.stream;

  @override
  Stream<HarnessUsageReport> watchUsageUpdates() => updates.stream;

  @override
  Future<Result<HarnessUsageReport>> read({required bool refresh}) {
    refreshCalls.add(refresh);
    final completer = pendingCompleter;
    if (completer != null) {
      return completer.future;
    }
    return Future<Result<HarnessUsageReport>>.value(nextResult);
  }

  @override
  Future<Result<HarnessUsageReport>> refreshHarness(HarnessId id) {
    harnessRefreshCalls.add(id);
    final completer = harnessCompleter;
    if (completer != null) {
      return completer.future;
    }
    return Future<Result<HarnessUsageReport>>.value(
      nextHarnessResult ?? nextResult,
    );
  }
}
