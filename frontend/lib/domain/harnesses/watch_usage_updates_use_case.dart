import 'package:agentic_hive_frontend/domain/harnesses/usage_limits_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Subscribes to progressive usage limits report updates.
final class WatchUsageUpdatesUseCase {
  /// Creates a [WatchUsageUpdatesUseCase].
  const new(this._repository);

  final UsageLimitsRepository _repository;

  /// Returns a stream of [HarnessUsageReport] updates.
  Stream<HarnessUsageReport> call() => _repository.watchUsageUpdates();
}
