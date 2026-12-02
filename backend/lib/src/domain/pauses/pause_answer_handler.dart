import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/engine/resume_input.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/domain/pauses/human_answer_format.dart';
import 'package:agentic_hive_backend/src/domain/pauses/pause_repository.dart';
import 'package:agentic_hive_backend/src/domain/result_contract/human_pause_gateway.dart';
import 'package:agentic_hive_backend/src/util/json_equality.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Callback used to resume a paused run (or supply an answer to a run that is
/// already resuming another paused branch) when no live `hive-mcp` waiter holds
/// the session open.
typedef ResumePausedRunCallback = Future<Result<Run>> Function(
  String runId, {
  required ResumeInput input,
});

/// Per-[PauseKind] strategy that validates an [AnswerPauseRequest], hands the
/// response off to the live `HumanPauseGateway` or `GraphEngine` resume path,
/// and marks the [Pause] answered in [PauseRepository] once the resume step is
/// accepted.
abstract base class PauseAnswerHandler {
  /// Creates a pause answer handler.
  const new();

  /// The [PauseKind] handled by this strategy.
  PauseKind get kind;

  /// Validates [request] against [pause], triggers the resume or live waiter
  /// delivery, and persists the answered [Pause].
  Future<Result<Pause>> answer({
    required Pause pause,
    required AnswerPauseRequest request,
    required DateTime answeredAt,
    required PauseRepository pauses,
    required HumanPauseGateway pauseGateway,
    required ResumePausedRunCallback resumePausedRun,
  });
}

/// Strategy for answering [PauseKind.humanApproval] pauses.
final class HumanApprovalPauseAnswerHandler extends PauseAnswerHandler {
  /// Creates a human-approval pause answer handler.
  const new();

  @override
  PauseKind get kind => PauseKind.humanApproval;

  @override
  Future<Result<Pause>> answer({
    required Pause pause,
    required AnswerPauseRequest request,
    required DateTime answeredAt,
    required PauseRepository pauses,
    required HumanPauseGateway pauseGateway,
    required ResumePausedRunCallback resumePausedRun,
  }) async {
    final rawDecision = request.decision?.trim();
    final HumanApprovalDecision decision;
    if (rawDecision == HumanApprovalDecision.approved.name) {
      decision = HumanApprovalDecision.approved;
    } else if (rawDecision == HumanApprovalDecision.rejected.name) {
      decision = HumanApprovalDecision.rejected;
    } else {
      return const FailureResult(
        ValidationFailure(
          'Field "decision" must be "approved" or "rejected" for an approval '
          'pause.',
        ),
      );
    }

    final trimmedFeedback = request.feedback?.trim();
    final feedback = (trimmedFeedback == null || trimmedFeedback.isEmpty)
        ? null
        : trimmedFeedback;
    if (!pause.allowFeedback && feedback != null) {
      return const FailureResult(
        ValidationFailure('Feedback is not allowed for this approval pause.'),
      );
    }

    final edit = request.proposal;
    if (edit != null && pause.proposal == null) {
      return const FailureResult(
        ValidationFailure('This approval has no proposal to edit.'),
      );
    }
    if (edit != null && decision == HumanApprovalDecision.rejected) {
      return const FailureResult(
        ValidationFailure('A rejection cannot carry an edited proposal.'),
      );
    }

    final original = pause.proposal;
    final finalValue = edit ?? original;
    final edited = edit != null && !jsonEquals(edit, original);

    if (decision == HumanApprovalDecision.approved &&
        finalValue != null &&
        pause.proposalSchema != null) {
      if (ProposalSchema.checkSchema(pause.proposalSchema!).isNotEmpty) {
        return const FailureResult(
          UnexpectedFailure('Stored proposal schema is invalid.'),
        );
      }
      final errors = ProposalSchema.validate(
        schemaText: pause.proposalSchema!,
        value: finalValue,
      );
      if (errors.isNotEmpty) {
        final shown = errors.take(5).join('; ');
        final suffix = errors.length > 5 ? '; …' : '';
        return FailureResult(
          ValidationFailure(
            'Proposal does not match the schema: $shown$suffix',
          ),
        );
      }
    }

    final resumed = await resumePausedRun(
      pause.runId,
      input: ApprovalDecisionInput(
        nodeId: pause.nodeId,
        decision: decision,
        feedback: feedback,
        proposal: decision == HumanApprovalDecision.rejected
            ? original
            : finalValue,
        edited: decision == HumanApprovalDecision.approved && edited,
      ),
    );
    if (resumed case FailureResult<Run>(:final failure)) {
      return FailureResult(failure);
    }

    return await pauses.markAnswered(
      pause.id,
      answeredAt: answeredAt,
      decision: decision.name,
      feedback: feedback,
      editedProposal: decision == HumanApprovalDecision.approved && edited
          ? edit
          : null,
    );
  }
}

/// Strategy for answering [PauseKind.permissionRequest] pauses (ADR 0034).
/// The choice reaches only the process that asked, so there is no resume path.
final class PermissionRequestPauseAnswerHandler extends PauseAnswerHandler {
  /// Creates a permission request pause answer handler.
  const new();

  @override
  PauseKind get kind => PauseKind.permissionRequest;

  @override
  Future<Result<Pause>> answer({
    required Pause pause,
    required AnswerPauseRequest request,
    required DateTime answeredAt,
    required PauseRepository pauses,
    required HumanPauseGateway pauseGateway,
    required ResumePausedRunCallback resumePausedRun,
  }) async {
    final optionId = request.optionId;
    final offered =
        pause.permissionRequest?.options ?? const <PermissionOption>[];
    if (optionId == null ||
        optionId.trim().isEmpty ||
        !offered.any((option) => option.id == optionId)) {
      return const FailureResult(
        ValidationFailure(
          'Field "optionId" must be one of the offered options for a '
          'permission request pause.',
        ),
      );
    }

    final delivered = pauseGateway.submitAnswer(
      pauseId: pause.id,
      answer: optionId,
      runId: pause.runId,
      nodeId: pause.nodeId,
    );
    if (delivered.isFailure) {
      return const FailureResult(
        ConflictFailure(
          'This permission request is no longer pending: its harness process '
          'has ended.',
        ),
      );
    }
    return await pauses.markAnswered(
      pause.id,
      answeredAt: answeredAt,
      answer: optionId,
    );
  }
}

/// Strategy for answering [PauseKind.askHuman] pauses (ADR 0019).
final class AskHumanPauseAnswerHandler extends PauseAnswerHandler {
  /// Creates an `ask_human` pause answer handler.
  const new();

  @override
  PauseKind get kind => PauseKind.askHuman;

  @override
  Future<Result<Pause>> answer({
    required Pause pause,
    required AnswerPauseRequest request,
    required DateTime answeredAt,
    required PauseRepository pauses,
    required HumanPauseGateway pauseGateway,
    required ResumePausedRunCallback resumePausedRun,
  }) async {
    final answers = request.answers;
    if (answers == null || answers.length != pause.questions.length) {
      return FailureResult(
        ValidationFailure(
          'Field "answers" must have one entry per question '
          '(${pause.questions.length}) for an ask_human pause.',
        ),
      );
    }

    final trimmed = [for (final a in answers) a.trim()];
    if (trimmed.every((a) => a.isEmpty)) {
      return const FailureResult(
        ValidationFailure(
          'At least one answer in "answers" must be non-blank.',
        ),
      );
    }

    final formatted = formatHumanAnswer(
      questions: pause.questions,
      answers: trimmed,
    );

    // Live-waiter path (ADR 0019): unblock the active hive-mcp HTTP request
    // when the harness is still running in this backend process, verifying
    // (runId, nodeId) so an answer can never be delivered across runs.
    final liveResult = pauseGateway.submitAnswer(
      pauseId: pause.id,
      answer: formatted,
      runId: pause.runId,
      nodeId: pause.nodeId,
    );
    if (liveResult.isSuccess) {
      return await pauses.markAnswered(
        pause.id,
        answeredAt: answeredAt,
        answers: trimmed,
      );
    }

    // Post-restart fallback (ADR 0019): no live waiter exists, so prepare the
    // checkpoint resume (including pre-node snapshot rollback) first and only
    // mark the pause answered once the resume handoff succeeds.
    final resumed = await resumePausedRun(
      pause.runId,
      input: HumanAnswerInput(nodeId: pause.nodeId, answer: formatted),
    );
    if (resumed case FailureResult<Run>(:final failure)) {
      return FailureResult(failure);
    }

    return await pauses.markAnswered(
      pause.id,
      answeredAt: answeredAt,
      answers: trimmed,
    );
  }
}
