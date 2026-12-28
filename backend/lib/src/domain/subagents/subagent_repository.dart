import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Persistence port for hive subagents and their read-only session blocks
/// (ADR 0052).
abstract interface class SubagentRepository {
  /// Inserts a new [subagent].
  Future<Result<Subagent>> create(Subagent subagent);

  /// Updates an existing [subagent].
  Future<Result<Subagent>> update(Subagent subagent);

  /// Returns the subagent with [id], or `NotFoundFailure`.
  Future<Result<Subagent>> getById(String id);

  /// Returns the subagent with [id] and all of its persisted transcript blocks.
  Future<Result<SubagentDetail>> getDetail(String id);

  /// Lists subagents belonging to chat [chatId], ordered by `createdAt` asc.
  Future<Result<List<Subagent>>> listForChat(String chatId);

  /// Lists subagents belonging to run [runId], optionally filtered by [nodeId]
  /// and [attempt], ordered by `createdAt` asc.
  Future<Result<List<Subagent>>> listForRun(
    String runId, {
    String? nodeId,
    int? attempt,
  });

  /// Lists every subagent currently in `running` status (for startup recovery).
  Future<Result<List<Subagent>>> listRunning();

  /// Inserts or updates a transcript [block] for [subagentId].
  Future<Result<void>> upsertBlock(
    String subagentId,
    ChatBlock block, {
    required DateTime now,
  });
}
