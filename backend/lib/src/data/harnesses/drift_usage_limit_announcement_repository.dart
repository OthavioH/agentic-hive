import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/usage_limit_announcement_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:drift/drift.dart';

/// Drift/SQLite implementation of [UsageLimitAnnouncementRepository].
final class DriftUsageLimitAnnouncementRepository
    implements UsageLimitAnnouncementRepository {
  /// Creates a repository backed by [_db].
  new(this._db, {DateTime Function()? now})
    : _now = now ?? (() => DateTime.now().toUtc());

  final AppDatabase _db;
  final DateTime Function() _now;

  @override
  Future<Result<bool>> recordIfHigher({
    required HarnessId harnessId,
    required String windowId,
    required String cycleKey,
    required int threshold,
    DateTime? resetsAt,
  }) async {
    try {
      final recorded = await _db.transaction(() async {
        final existing =
            await (_db.select(_db.usageLimitAnnouncements)..where(
                  (row) =>
                      row.harnessId.equals(harnessId.wireName) &
                      row.windowId.equals(windowId) &
                      row.cycleKey.equals(cycleKey),
                ))
                .getSingleOrNull();
        if (existing != null && existing.threshold >= threshold) {
          return false;
        }
        await _db
            .into(_db.usageLimitAnnouncements)
            .insertOnConflictUpdate(
              UsageLimitAnnouncementsCompanion.insert(
                harnessId: harnessId.wireName,
                windowId: windowId,
                cycleKey: cycleKey,
                threshold: threshold,
                resetsAt: Value(resetsAt?.toUtc().toIso8601String()),
                announcedAt: _now().toUtc().toIso8601String(),
              ),
            );
        return true;
      });
      return Success(recorded);
    } on Object catch (e) {
      return FailureResult(
        PersistenceFailure(
          'Failed to record usage limit announcement.',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void>> pruneResetBefore(DateTime now) async {
    try {
      final cutoff = now.toUtc().toIso8601String();
      await (_db.delete(_db.usageLimitAnnouncements)..where(
            (row) =>
                row.resetsAt.isNotNull() &
                row.resetsAt.isSmallerThanValue(cutoff),
          ))
          .go();
      return const Success<void>(null);
    } on Object catch (e) {
      return FailureResult(
        PersistenceFailure(
          'Failed to prune expired usage limit announcements.',
          cause: e,
        ),
      );
    }
  }
}
