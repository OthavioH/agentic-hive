import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/harnesses/usage_limits_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Requests a live usage limits refresh for a single harness.
final class RefreshHarnessUsageUseCase {
  /// Creates a [RefreshHarnessUsageUseCase].
  const new(this._repository);

  final UsageLimitsRepository _repository;

  /// Refreshes usage limits for [id] and returns the updated report.
  Future<Result<HarnessUsageReport>> call(HarnessId id) =>
      _repository.refreshHarness(id);
}
