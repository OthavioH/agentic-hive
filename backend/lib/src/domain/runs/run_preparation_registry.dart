import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Cancels runs whose worktree preparation this backend owns (ADR 0031).
final class RunPreparationRegistry {
  /// Creates an empty registry.
  new();

  final _cancels = <String, Future<Result<Run>> Function()>{};

  /// Registers [cancel] as the cancellation handler for [runId].
  void register(String runId, Future<Result<Run>> Function() cancel) =>
      _cancels[runId] = cancel;

  /// Removes any cancellation handler registered for [runId].
  void unregister(String runId) => _cancels.remove(runId);

  /// Cancels [runId] through its registered handler, or returns `null` when
  /// [runId] has no preparation owned here.
  Future<Result<Run>>? cancel(String runId) => _cancels[runId]?.call();
}
