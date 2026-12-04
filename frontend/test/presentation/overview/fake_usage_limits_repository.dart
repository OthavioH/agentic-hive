import 'dart:async';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/harnesses/usage_limits_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

final class FakeUsageLimitsRepository implements UsageLimitsRepository {
  new({Result<HarnessUsageReport>? nextResult, this.pendingCompleter})
    : nextResult =
          nextResult ??
          const Success<HarnessUsageReport>(
            HarnessUsageReport(harnesses: <HarnessUsage>[]),
          );

  Result<HarnessUsageReport> nextResult;
  Completer<Result<HarnessUsageReport>>? pendingCompleter;
  final List<bool> refreshCalls = <bool>[];
  final StreamController<UsageLimitThresholdCrossed> crossings =
      StreamController<UsageLimitThresholdCrossed>.broadcast();

  @override
  Stream<UsageLimitThresholdCrossed> watchThresholdCrossings() =>
      crossings.stream;

  @override
  Future<Result<HarnessUsageReport>> read({required bool refresh}) {
    refreshCalls.add(refresh);
    final completer = pendingCompleter;
    if (completer != null) {
      return completer.future;
    }
    return Future<Result<HarnessUsageReport>>.value(nextResult);
  }
}
