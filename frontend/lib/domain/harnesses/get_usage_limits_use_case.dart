import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/harnesses/usage_limits_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Fetches the usage limits report across harnesses.
final class GetUsageLimitsUseCase {
  /// Creates a [GetUsageLimitsUseCase].
  const new(this._repository);

  final UsageLimitsRepository _repository;

  /// Reads the usage limits report, forcing a live refresh when [refresh] is
  /// true.
  Future<Result<HarnessUsageReport>> call({bool refresh = false}) =>
      _repository.read(refresh: refresh);
}
