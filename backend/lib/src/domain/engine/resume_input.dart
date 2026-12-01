import 'package:agentic_hive_backend/src/domain/nodes/approval_outcome.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_outcome.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';

/// What a human supplies to resume a `paused` run.
sealed class ResumeInput {
  /// Creates a resume input, optionally targeting one paused [nodeId].
  const new({this.nodeId});

  /// The paused node this input answers. Optional when exactly one node is
  /// paused.
  final String? nodeId;
}

/// A decision for a paused `human_approval` node. The engine resolves the node
/// directly to `approved` or `rejected` without re-running it (ADR 0007).
final class ApprovalDecisionInput extends ResumeInput {
  /// Creates an approval decision.
  const new({
    required this.decision,
    this.feedback,
    this.proposal,
    this.edited = false,
    super.nodeId,
  });

  /// The human's decision.
  final HumanApprovalDecision decision;

  /// Optional free-form reviewer feedback.
  final String? feedback;

  /// Final proposal value to emit (original on reject, edited-or-original on
  /// approve, or `null` when the pause has no proposal).
  final Object? proposal;

  /// Whether the human edited [proposal] before approving.
  final bool edited;

  /// Builds the [NodeOutcome] for this approval decision.
  NodeOutcome toOutcome() => approvalOutcome(
    decision: decision,
    feedback: feedback,
    proposal: proposal,
    edited: edited,
  );
}

/// The backend restarted while [nodeIds] had pending permission requests. A
/// permission belongs to one live process, so the engine fails those attempts
/// as infrastructure failures and runs the nodes again (ADR 0034).
final class PermissionRequestsExpiredInput extends ResumeInput {
  /// Creates an expiry of the permission requests of [nodeIds].
  const new({required this.nodeIds});

  /// Nodes whose permission requests were closed.
  final Set<String> nodeIds;
}

/// An answer to an `ask_human` question. The engine re-runs the paused node
/// with the answer in `NodeExecutionContext.humanAnswer` (ADR 0019).
final class HumanAnswerInput extends ResumeInput {
  /// Creates a human answer.
  const new({required this.answer, super.nodeId});

  /// The human's answer.
  final String answer;
}
