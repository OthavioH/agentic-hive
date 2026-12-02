import 'package:agentic_hive_frontend/core/result/failure.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Which submission action is currently in flight for the selected pause.
enum PauseSubmittingAction {
  /// Approving a `humanApproval` pause.
  approve,

  /// Rejecting a `humanApproval` pause.
  reject,

  /// Submitting an `askHuman` answer.
  answer,

  /// Answering a `permissionRequest` pause with one offered option.
  permissionOption,
}

/// Live-region announcement kind for screen readers.
sealed class PauseAnnouncement {
  /// Creates a [PauseAnnouncement].
  const new();
}

/// Announces that a new pause arrived.
final class PauseArrivedAnnouncement extends PauseAnnouncement {
  /// Creates a [PauseArrivedAnnouncement].
  const new(this.nodeLabel);

  /// Label of the newly created pause's node.
  final String nodeLabel;
}

/// Announces that an existing pause was resolved or cancelled remotely.
final class PauseResolvedAnnouncement extends PauseAnnouncement {
  /// Creates a [PauseResolvedAnnouncement].
  const new(this.nodeLabel);

  /// Label of the resolved pause's node.
  final String nodeLabel;
}

/// Immutable view state for the Pauses inbox (`/pauses`).
final class PausesState {
  /// Creates a [PausesState].
  const new({
    this.pauses = const AsyncLoading<List<Pause>>(),
    this.selectedPauseId,
    this.submittingAction,
    this.submittingOptionId,
    this.submitFailure,
    this.hasConflict = false,
    this.remoteResolvedNodeLabel,
    this.lastAnnouncement,
    this.feedbackDrafts = const <String, String>{},
    this.answerDrafts = const <String, List<String>>{},
    this.answerRequiredPauseId,
    this.proposalDrafts = const <String, String>{},
    this.now,
  });

  /// Pending pauses list state.
  final AsyncValue<List<Pause>> pauses;

  /// Currently selected pause ID in the master list.
  final String? selectedPauseId;

  /// In-flight submission action, or `null` when idle.
  final PauseSubmittingAction? submittingAction;

  /// Id of the option being submitted, or `null` when idle.
  final String? submittingOptionId;

  /// Last non-conflict submission failure, if any.
  final Failure? submitFailure;

  /// Whether the last submission failed with HTTP 409 conflict.
  final bool hasConflict;

  /// Node label of the selected pause when it was resolved/cancelled remotely,
  /// shown as an explicit notice banner so drafts/context are not silently lost.
  final String? remoteResolvedNodeLabel;

  /// Latest live-region announcement for screen readers.
  final PauseAnnouncement? lastAnnouncement;

  /// Preserved optional feedback drafts keyed by pause ID.
  final Map<String, String> feedbackDrafts;

  /// Preserved answer drafts keyed by pause ID and indexed by question.
  final Map<String, List<String>> answerDrafts;

  /// Pause ID whose last `askHuman` submission was rejected as all-blank.
  final String? answerRequiredPauseId;

  /// Preserved edited proposal JSON drafts keyed by pause ID.
  ///
  /// Presence of a key indicates that the pause is currently in proposal
  /// editing mode.
  final Map<String, String> proposalDrafts;

  /// Reference timestamp updated periodically to refresh relative waiting
  /// times.
  final DateTime? now;

  /// Whether a response submission is currently in flight.
  bool get isSubmitting => submittingAction != null;

  /// Returns the preserved feedback draft for [pauseId].
  String feedbackDraftFor(String pauseId) => feedbackDrafts[pauseId] ?? '';

  /// Returns the preserved answer draft for [pauseId] at question [index].
  String answerDraftFor(String pauseId, int index) {
    final drafts = answerDrafts[pauseId];
    if (drafts == null || index < 0 || index >= drafts.length) return '';
    return drafts[index];
  }

  /// Whether [pauseId] should show the all-blank answer validation error.
  bool showsAnswerRequiredError(String pauseId) =>
      answerRequiredPauseId == pauseId;

  /// Whether [pauseId] is currently in proposal editing mode.
  bool isEditingProposal(String pauseId) => proposalDrafts.containsKey(pauseId);

  /// Returns the preserved proposal JSON draft for [pauseId], or `null` when
  /// not editing.
  String? proposalDraftFor(String pauseId) => proposalDrafts[pauseId];

  /// Returns the currently selected [Pause], or `null` if none is selected.
  Pause? get selectedPause {
    final items = pauses.asData?.value;
    if (items == null || items.isEmpty) return null;
    final id = selectedPauseId;
    if (id == null) return null;
    for (final item in items) {
      if (item.id == id) return item;
    }
    return null;
  }

  /// Returns a copy of this state with the given fields replaced.
  PausesState copyWith({
    AsyncValue<List<Pause>>? pauses,
    String? Function()? selectedPauseId,
    PauseSubmittingAction? Function()? submittingAction,
    String? Function()? submittingOptionId,
    Failure? Function()? submitFailure,
    bool? hasConflict,
    String? Function()? remoteResolvedNodeLabel,
    PauseAnnouncement? Function()? lastAnnouncement,
    Map<String, String>? feedbackDrafts,
    Map<String, List<String>>? answerDrafts,
    String? Function()? answerRequiredPauseId,
    Map<String, String>? proposalDrafts,
    DateTime? now,
  }) {
    return PausesState(
      pauses: pauses ?? this.pauses,
      selectedPauseId: selectedPauseId != null
          ? selectedPauseId()
          : this.selectedPauseId,
      submittingAction: submittingAction != null
          ? submittingAction()
          : this.submittingAction,
      submittingOptionId: submittingOptionId != null
          ? submittingOptionId()
          : this.submittingOptionId,
      submitFailure: submitFailure != null
          ? submitFailure()
          : this.submitFailure,
      hasConflict: hasConflict ?? this.hasConflict,
      remoteResolvedNodeLabel: remoteResolvedNodeLabel != null
          ? remoteResolvedNodeLabel()
          : this.remoteResolvedNodeLabel,
      lastAnnouncement: lastAnnouncement != null
          ? lastAnnouncement()
          : this.lastAnnouncement,
      feedbackDrafts: feedbackDrafts ?? this.feedbackDrafts,
      answerDrafts: answerDrafts ?? this.answerDrafts,
      answerRequiredPauseId: answerRequiredPauseId != null
          ? answerRequiredPauseId()
          : this.answerRequiredPauseId,
      proposalDrafts: proposalDrafts ?? this.proposalDrafts,
      now: now ?? this.now,
    );
  }
}
