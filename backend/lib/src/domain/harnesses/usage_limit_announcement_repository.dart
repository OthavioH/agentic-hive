import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Persistence contract for announced usage limit threshold crossings.
abstract interface class UsageLimitAnnouncementRepository {
  /// Records [threshold] for ([harnessId], [windowId], [cycleKey]) if no row
  /// exists or the stored threshold is lower, returning `true` when stored.
  Future<Result<bool>> recordIfHigher({
    required HarnessId harnessId,
    required String windowId,
    required String cycleKey,
    required int threshold,
    DateTime? resetsAt,
  });

  /// Deletes rows whose non-null `resetsAt` timestamp is earlier than [now].
  Future<Result<void>> pruneResetBefore(DateTime now);
}
