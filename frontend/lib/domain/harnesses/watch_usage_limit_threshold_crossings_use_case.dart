import 'package:agentic_hive_frontend/domain/harnesses/usage_limits_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Subscribes to live usage limit threshold crossing events.
final class WatchUsageLimitThresholdCrossingsUseCase {
  /// Creates a [WatchUsageLimitThresholdCrossingsUseCase].
  const new(this._repository);

  final UsageLimitsRepository _repository;

  /// Returns a stream of [UsageLimitThresholdCrossed] events.
  Stream<UsageLimitThresholdCrossed> call() =>
      _repository.watchThresholdCrossings();
}
