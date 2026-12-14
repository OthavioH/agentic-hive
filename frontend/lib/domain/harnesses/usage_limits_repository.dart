import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Reads the current usage limits report across harnesses.
abstract interface class UsageLimitsRepository {
  /// Fetches usage limits, forcing a live refresh when [refresh] is true.
  Future<Result<HarnessUsageReport>> read({required bool refresh});

  /// Requests a live refresh for [id] and returns the updated report.
  Future<Result<HarnessUsageReport>> refreshHarness(HarnessId id);

  /// Stream of [UsageLimitThresholdCrossed] events from the backend.
  Stream<UsageLimitThresholdCrossed> watchThresholdCrossings();

  /// Stream of progressive [HarnessUsageReport] updates from the backend.
  Stream<HarnessUsageReport> watchUsageUpdates();
}
