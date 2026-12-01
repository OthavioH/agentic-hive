import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/engine/resume_input.dart';
import 'package:agentic_hive_backend/src/domain/pauses/pause_answer_handler.dart';
import 'package:agentic_hive_backend/src/domain/pauses/pause_repository.dart';
import 'package:agentic_hive_backend/src/domain/result_contract/human_pause_gateway.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';

export 'package:agentic_hive_backend/src/domain/pauses/pause_answer_handler.dart'
    show
        AskHumanPauseAnswerHandler,
        HumanApprovalPauseAnswerHandler,
        PauseAnswerHandler,
        PermissionRequestPauseAnswerHandler,
        ResumePausedRunCallback;

/// Domain service coordinating listing, querying, and answering [Pause]s,
/// bridging live `ask_human` sessions and permission requests, and
/// post-restart checkpoint recovery (ADR 0019, ADR 0034).
final class PauseService {
  /// Creates a pause service.
  new({
    required this._pauses,
    required this._pauseGateway,
    required this._resumePausedRun,
    List<PauseAnswerHandler> handlers = const <PauseAnswerHandler>[
      HumanApprovalPauseAnswerHandler(),
      AskHumanPauseAnswerHandler(),
      PermissionRequestPauseAnswerHandler(),
    ],
    DateTime Function()? now,
  }) : _handlers = <PauseKind, PauseAnswerHandler>{
         for (final handler in handlers) handler.kind: handler,
       },
       _now = now ?? _utcNow;

  static DateTime _utcNow() => DateTime.now().toUtc();

  static final Logger _log = Logger('pauses');

  final PauseRepository _pauses;
  final HumanPauseGateway _pauseGateway;
  final ResumePausedRunCallback _resumePausedRun;
  final Map<PauseKind, PauseAnswerHandler> _handlers;
  final DateTime Function() _now;
  final Set<String> _answeringIds = <String>{};

  /// Lists pauses ordered by `createdAt ASC`, defaulting to
  /// [PauseStatus.pending].
  Future<Result<PausesListResponse>> listPauses({
    PauseStatus? status = PauseStatus.pending,
    String? runId,
    int limit = 50,
    int offset = 0,
  }) async {
    if (limit < 1 || limit > 200) {
      return const FailureResult(
        ValidationFailure('Query parameter "limit" must be between 1 and 200.'),
      );
    }
    if (offset < 0) {
      return const FailureResult(
        ValidationFailure('Query parameter "offset" must be >= 0.'),
      );
    }

    final result = await _pauses.list(
      status: status,
      runId: runId,
      limit: limit,
      offset: offset,
    );
    return result.map(
      (page) => PausesListResponse(items: page.items, total: page.total),
    );
  }

  /// Closes every pending permission request and retries the nodes that
  /// asked, for use at startup: a permission belongs to one live process
  /// (ADR 0034). Returns the number of runs resumed; a run that fails is
  /// logged and skipped.
  Future<Result<int>> expirePermissionRequests() async {
    const pageSize = 200;
    final nodesByRun = <String, Set<String>>{};
    var offset = 0;
    while (true) {
      final page = await _pauses.list(
        status: PauseStatus.pending,
        limit: pageSize,
        offset: offset,
      );
      if (page case FailureResult<({List<Pause> items, int total})>(
        :final failure,
      )) {
        return FailureResult(failure);
      }
      final items = page.valueOrNull!.items;
      for (final pause in items) {
        if (pause.kind != PauseKind.permissionRequest) continue;
        (nodesByRun[pause.runId] ??= <String>{}).add(pause.nodeId);
      }
      if (items.length < pageSize) break;
      offset += pageSize;
    }

    var resumed = 0;
    for (final MapEntry(key: runId, value: nodeIds) in nodesByRun.entries) {
      final failure = await _expireRun(runId, nodeIds);
      if (failure == null) {
        resumed++;
      } else {
        _log.warning(
          LogEvent(
            'pauses.permission_expiry_failed',
            fields: {'runId': runId, 'error': failure.message},
          ),
        );
      }
    }
    return Success(resumed);
  }

  Future<Failure?> _expireRun(String runId, Set<String> nodeIds) async {
    for (final nodeId in nodeIds) {
      final cancelled = await _pauses.cancelPendingForNode(
        runId,
        nodeId,
        cancelledAt: _now().toUtc(),
      );
      if (cancelled.isFailure) return cancelled.failureOrNull;
    }
    final run = await _resumePausedRun(
      runId,
      input: PermissionRequestsExpiredInput(nodeIds: nodeIds),
    );
    return run.failureOrNull;
  }

  /// Loads a single pause by [id], or returns `NotFoundFailure`.
  Future<Result<Pause>> getPause(String id) => _pauses.getById(id);

  /// Validates [request] via the registered [PauseAnswerHandler] for the
  /// pause's [PauseKind], hands off execution (unblocking a live
  /// `HumanPauseGateway` waiter if present, or preparing/queueing a checkpoint
  /// resume via `GraphEngine` otherwise), and marks the pause `answered` once
  /// the resume handoff is accepted.
  Future<Result<Pause>> answerPause(
    String id,
    AnswerPauseRequest request,
  ) async {
    if (!_answeringIds.add(id)) {
      return const FailureResult(
        ConflictFailure('This pause was already resolved or cancelled.'),
      );
    }
    try {
      final existingResult = await _pauses.getById(id);
      if (existingResult case FailureResult<Pause>(:final failure)) {
        return FailureResult(failure);
      }
      final pause = existingResult.valueOrNull!;
      if (pause.status != PauseStatus.pending) {
        return const FailureResult(
          ConflictFailure('This pause was already resolved or cancelled.'),
        );
      }

      final handler = _handlers[pause.kind];
      if (handler == null) {
        return FailureResult(
          UnexpectedFailure(
            'No PauseAnswerHandler registered for "${pause.kind.name}".',
          ),
        );
      }

      return await handler.answer(
        pause: pause,
        request: request,
        answeredAt: _now().toUtc(),
        pauses: _pauses,
        pauseGateway: _pauseGateway,
        resumePausedRun: _resumePausedRun,
      );
    } finally {
      _answeringIds.remove(id);
    }
  }
}
