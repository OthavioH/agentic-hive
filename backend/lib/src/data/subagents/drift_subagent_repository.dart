import 'dart:convert';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/domain/subagents/subagent_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:drift/drift.dart';

/// Drift-backed implementation of [SubagentRepository].
final class DriftSubagentRepository implements SubagentRepository {
  /// Creates a repository backed by [_db].
  const new(this._db);

  final AppDatabase _db;

  @override
  Future<Result<Subagent>> create(Subagent subagent) async {
    try {
      await _db.into(_db.subagents).insert(_toCompanion(subagent));
      return Success(subagent);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to create subagent "${subagent.name}": $error',
        ),
      );
    }
  }

  @override
  Future<Result<Subagent>> update(Subagent subagent) async {
    try {
      final updated = await (_db.update(
        _db.subagents,
      )..where((t) => t.id.equals(subagent.id))).write(_toCompanion(subagent));
      if (updated == 0) {
        return FailureResult(
          NotFoundFailure('Subagent "${subagent.id}" was not found.'),
        );
      }
      return Success(subagent);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to update subagent "${subagent.id}": $error',
        ),
      );
    }
  }

  @override
  Future<Result<Subagent>> getById(String id) async {
    try {
      final row = await (_db.select(
        _db.subagents,
      )..where((t) => t.id.equals(id))).getSingleOrNull();
      if (row == null) {
        return FailureResult(NotFoundFailure('Subagent "$id" was not found.'));
      }
      return Success(_fromRow(row));
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure('Failed to load subagent "$id": $error'),
      );
    }
  }

  @override
  Future<Result<SubagentDetail>> getDetail(String id) async {
    try {
      final row = await (_db.select(
        _db.subagents,
      )..where((t) => t.id.equals(id))).getSingleOrNull();
      if (row == null) {
        return FailureResult(NotFoundFailure('Subagent "$id" was not found.'));
      }
      final blockRows =
          await (_db.select(_db.subagentBlocks)
                ..where((t) => t.subagentId.equals(id))
                ..orderBy([(t) => OrderingTerm.asc(t.sequence)]))
              .get();
      final blocks = <ChatBlock>[
        for (final blockRow in blockRows)
          ChatBlock.fromJson(
            jsonDecode(blockRow.payloadJson) as Map<String, Object?>,
          ),
      ];
      return Success(SubagentDetail(subagent: _fromRow(row), blocks: blocks));
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure('Failed to load subagent "$id" detail: $error'),
      );
    }
  }

  @override
  Future<Result<List<Subagent>>> listForChat(String chatId) async {
    try {
      final rows =
          await (_db.select(_db.subagents)
                ..where((t) => t.chatId.equals(chatId))
                ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
              .get();
      return Success([for (final row in rows) _fromRow(row)]);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to list subagents for chat "$chatId": $error',
        ),
      );
    }
  }

  @override
  Future<Result<List<Subagent>>> listForRun(
    String runId, {
    String? nodeId,
    int? attempt,
  }) async {
    try {
      final query = _db.select(_db.subagents)
        ..where((t) => t.runId.equals(runId));
      if (nodeId != null) {
        query.where((t) => t.nodeId.equals(nodeId));
      }
      if (attempt != null) {
        query.where((t) => t.attempt.equals(attempt));
      }
      query.orderBy([(t) => OrderingTerm.asc(t.createdAt)]);
      final rows = await query.get();
      return Success([for (final row in rows) _fromRow(row)]);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure('Failed to list subagents for run "$runId": $error'),
      );
    }
  }

  @override
  Future<Result<List<Subagent>>> listRunning() async {
    try {
      final rows =
          await (_db.select(_db.subagents)
                ..where((t) => t.status.equals(SubagentStatus.running.wireName))
                ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
              .get();
      return Success([for (final row in rows) _fromRow(row)]);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure('Failed to list running subagents: $error'),
      );
    }
  }

  @override
  Future<Result<void>> upsertBlock(
    String subagentId,
    ChatBlock block, {
    required DateTime now,
  }) async {
    try {
      final json = block.toJson();
      final type = json['type'] as String? ?? 'unknown';
      await _db
          .into(_db.subagentBlocks)
          .insertOnConflictUpdate(
            SubagentBlocksCompanion.insert(
              id: block.id,
              subagentId: subagentId,
              sequence: block.sequence,
              type: type,
              payloadJson: jsonEncode(json),
              createdAt: block.createdAt.toUtc().toIso8601String(),
              updatedAt: now.toUtc().toIso8601String(),
            ),
          );
      return const Success<void>(null);
    } on Object catch (error) {
      return FailureResult(
        PersistenceFailure(
          'Failed to save block "${block.id}" for subagent "$subagentId" '
          '(${error.runtimeType}).',
          cause: error,
        ),
      );
    }
  }

  SubagentsCompanion _toCompanion(Subagent s) => SubagentsCompanion.insert(
    id: s.id,
    ownerKind: s.ownerKind.wireName,
    chatId: Value(s.chatId),
    runId: Value(s.runId),
    nodeId: Value(s.nodeId),
    attempt: Value(s.attempt),
    name: s.name,
    task: s.task,
    harnessId: s.harnessId.wireName,
    model: Value(s.model),
    effort: Value(s.effort),
    agentId: Value(s.agentId),
    fullPermissions: Value(s.fullPermissions),
    targetPath: s.targetPath,
    worktreePath: Value(s.worktreePath),
    worktreeBranch: Value(s.worktreeBranch),
    worktreeRemoved: Value(s.worktreeRemoved),
    status: s.status.wireName,
    finalAnswer: Value(s.finalAnswer),
    errorMessage: Value(s.errorMessage),
    createdAt: s.createdAt.toUtc().toIso8601String(),
    updatedAt: s.updatedAt.toUtc().toIso8601String(),
    finishedAt: Value(s.finishedAt?.toUtc().toIso8601String()),
  );

  Subagent _fromRow(SubagentRow row) => Subagent(
    id: row.id,
    ownerKind: SubagentOwnerKind.fromWireName(row.ownerKind),
    chatId: row.chatId,
    runId: row.runId,
    nodeId: row.nodeId,
    attempt: row.attempt,
    name: row.name,
    task: row.task,
    harnessId:
        HarnessId.tryParse(row.harnessId) ??
        (throw FormatException('Unknown HarnessId "${row.harnessId}".')),
    model: row.model,
    effort: row.effort,
    agentId: row.agentId,
    fullPermissions: row.fullPermissions,
    targetPath: row.targetPath,
    worktreePath: row.worktreePath,
    worktreeBranch: row.worktreeBranch,
    worktreeRemoved: row.worktreeRemoved,
    status: SubagentStatus.fromWireName(row.status),
    finalAnswer: row.finalAnswer,
    errorMessage: row.errorMessage,
    createdAt: DateTime.parse(row.createdAt).toUtc(),
    updatedAt: DateTime.parse(row.updatedAt).toUtc(),
    finishedAt: row.finishedAt == null
        ? null
        : DateTime.parse(row.finishedAt!).toUtc(),
  );
}
