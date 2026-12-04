import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Reads the current usage limits report across harnesses.
abstract interface class UsageLimitsRepository {
  /// Fetches usage limits, forcing a live refresh when [refresh] is true.
  Future<Result<HarnessUsageReport>> read({required bool refresh});

  /// Stream of [UsageLimitThresholdCrossed] events from the backend.
  Stream<UsageLimitThresholdCrossed> watchThresholdCrossings();
}
