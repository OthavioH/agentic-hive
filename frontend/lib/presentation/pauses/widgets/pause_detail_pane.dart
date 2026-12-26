import 'package:agentic_hive_frontend/domain/pauses/use_cases/validate_proposal_draft.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/pauses/controllers/pauses_state.dart';
import 'package:agentic_hive_frontend/presentation/pauses/utils/pause_l10n.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Detail pane for reviewing and responding to a selected [Pause].
class PauseDetailPane extends StatefulWidget {
  /// Creates a [PauseDetailPane].
  const new({
    required this.pause,
    required this.state,
    required this.onOpenRun,
    required this.onApprove,
    required this.onReject,
    required this.onSubmitAnswer,
    required this.onSelectPermissionOption,
    required this.onFeedbackDraftChanged,
    required this.onAnswerDraftChanged,
    required this.onStartProposalEdit,
    required this.onProposalDraftChanged,
    required this.onDiscardProposalEdit,
    required this.onDismissNotice,
    this.proposalCheck,
    super.key,
  });

  /// Selected pause to display.
  final Pause pause;

  /// Current inbox controller state.
  final PausesState state;

  /// Validation result for the active proposal draft, if editing.
  final ProposalDraftCheck? proposalCheck;

  /// Called when the user clicks the run link in the detail header.
  final ValueChanged<String> onOpenRun;

  /// Called when approving a `humanApproval` pause with optional feedback and
  /// edited proposal.
  final void Function(String? feedback, Object? proposal) onApprove;

  /// Called when rejecting a `humanApproval` pause with optional feedback.
  final ValueChanged<String?> onReject;

  /// Called when submitting `askHuman` answers.
  final VoidCallback onSubmitAnswer;

  /// Called when selecting an offered option on a `permissionRequest` pause.
  final ValueChanged<String> onSelectPermissionOption;

  /// Called when the user edits the optional feedback draft for the selected
  /// pause.
  final ValueChanged<String> onFeedbackDraftChanged;

  /// Called when the user edits an answer draft for the selected pause.
  final void Function(int index, String text) onAnswerDraftChanged;

  /// Called when entering proposal edit mode with the seeded JSON text.
  final ValueChanged<String> onStartProposalEdit;

  /// Called when the user edits the proposal JSON draft.
  final ValueChanged<String> onProposalDraftChanged;

  /// Called when the user discards proposal edits.
  final VoidCallback onDiscardProposalEdit;

  /// Called to dismiss a conflict or error banner.
  final VoidCallback onDismissNotice;

  @override
  State<PauseDetailPane> createState() => _PauseDetailPaneState();
}

class _PauseDetailPaneState extends State<PauseDetailPane> {
  late final TextEditingController _feedbackController;
  late List<TextEditingController> _answerControllers;
  late final TextEditingController _proposalController;

  List<TextEditingController> _buildAnswerControllers() {
    return List<TextEditingController>.generate(
      widget.pause.questions.length,
      (i) => TextEditingController(
        text: widget.state.answerDraftFor(widget.pause.id, i),
      ),
    );
  }

  void _disposeAnswerControllers() {
    for (final controller in _answerControllers) {
      controller.dispose();
    }
  }

  @override
  void initState() {
    super.initState();
    _feedbackController = TextEditingController(
      text: widget.state.feedbackDraftFor(widget.pause.id),
    );
    _answerControllers = _buildAnswerControllers();
    _proposalController = TextEditingController(
      text: widget.state.proposalDraftFor(widget.pause.id) ?? '',
    );
  }

  @override
  void didUpdateWidget(PauseDetailPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pause.id != widget.pause.id) {
      final nextFeedback = widget.state.feedbackDraftFor(widget.pause.id);
      final nextProposal = widget.state.proposalDraftFor(widget.pause.id) ?? '';
      _feedbackController
        ..text = nextFeedback
        ..selection = TextSelection.collapsed(offset: nextFeedback.length);
      _disposeAnswerControllers();
      _answerControllers = _buildAnswerControllers();
      _proposalController
        ..text = nextProposal
        ..selection = TextSelection.collapsed(offset: nextProposal.length);
    }
  }

  @override
  void dispose() {
    _feedbackController.dispose();
    _disposeAnswerControllers();
    _proposalController.dispose();
    super.dispose();
  }

  void _selectSuggestion(int index, String text) {
    _answerControllers[index]
      ..text = text
      ..selection = TextSelection.collapsed(offset: text.length);
    widget.onAnswerDraftChanged(index, text);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final pause = widget.pause;
    final kindText = pause.kind.label(l10n);
    final waitingText = PauseL10n.formatWaitingTime(
      l10n,
      pause.createdAt,
      now: widget.state.now,
    );

    return SingleChildScrollView(
      padding: EdgeInsets.all(spacing.space3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (widget.state.hasConflict) ...<Widget>[
            HiveBanner(
              key: const Key('pauses_conflict_banner'),
              tone: HiveFeedbackTone.warning,
              liveRegion: true,
              title: l10n.pausesConflictMessage,
              onDismiss: widget.onDismissNotice,
              dismissSemanticLabel: l10n.pausesDismissNoticeSemantic,
            ),
            SizedBox(height: spacing.space2),
          ] else if (widget.state.submitFailure != null) ...<Widget>[
            HiveBanner(
              key: const Key('pauses_submit_error_banner'),
              tone: HiveFeedbackTone.danger,
              liveRegion: true,
              title: l10n.pausesSubmitErrorTitle,
              message: PauseL10n.localizeError(
                l10n,
                widget.state.submitFailure,
              ),
              onDismiss: widget.onDismissNotice,
              dismissSemanticLabel: l10n.pausesDismissNoticeSemantic,
            ),
            SizedBox(height: spacing.space2),
          ],
          HiveCard(
            surface: HiveCardSurface.surface2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Wrap(
                        spacing: spacing.space1,
                        runSpacing: spacing.spaceHalf,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          HiveStatusDot(
                            status: HiveNodeStatus.paused,
                            semanticLabel: l10n.pausesStatusPending,
                          ),
                          HiveBadge(
                            label: kindText,
                            tone: pause.kind.badgeTone,
                          ),
                          Text(
                            waitingText,
                            style: typography.label.copyWith(
                              color: colors.onSurfaceMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: spacing.space2),
                    HiveButton(
                      key: const Key('pauses_open_run_button'),
                      label: l10n.pausesOpenRunAction,
                      semanticLabel: l10n.pausesOpenRunSemantic(pause.runId),
                      variant: HiveButtonVariant.ghost,
                      size: HiveButtonSize.small,
                      icon: HiveIcons.runs,
                      onPressed: () => widget.onOpenRun(pause.runId),
                    ),
                    if (pause.parentRunId != null) ...<Widget>[
                      SizedBox(width: spacing.space1),
                      HiveButton(
                        key: const Key('pauses_open_parent_run_button'),
                        label: l10n.pausesOpenParentRunAction,
                        semanticLabel: l10n.pausesOpenParentRunSemantic(
                          pause.parentRunId!,
                        ),
                        variant: HiveButtonVariant.ghost,
                        size: HiveButtonSize.small,
                        icon: HiveIcons.runs,
                        onPressed: () => widget.onOpenRun(pause.parentRunId!),
                      ),
                    ],
                  ],
                ),
                SizedBox(height: spacing.space2),
                Text(
                  pause.workflowName,
                  style: typography.titleSmall.copyWith(
                    color: colors.onSurface,
                  ),
                ),
                SizedBox(height: spacing.spaceHalf),
                Text(
                  pause.nodeLabel,
                  style: typography.body.copyWith(color: colors.onSurfaceMuted),
                ),
                SizedBox(height: spacing.space3),
                switch (pause.kind) {
                  PauseKind.humanApproval => _buildApprovalSection(
                    context,
                    l10n,
                    pause,
                  ),
                  PauseKind.askHuman => _buildQuestionSection(
                    context,
                    l10n,
                    pause,
                  ),
                  PauseKind.permissionRequest => _buildPermissionSection(
                    context,
                    l10n,
                    pause,
                  ),
                },
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildApprovalSection(
    BuildContext context,
    AppLocalizations l10n,
    Pause pause,
  ) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final isBusy = widget.state.isSubmitting;
    final submittingAction = widget.state.submittingAction;
    final title = pause.title;
    final instructions = pause.instructions;
    final hasProposal = pause.proposal != null;
    final isEditingProposal =
        hasProposal && widget.state.isEditingProposal(pause.id);

    Object? approvedProposal;
    var canApprove = !isBusy;
    if (isEditingProposal) {
      if (widget.proposalCheck case ProposalDraftValid(:final value)) {
        approvedProposal = value;
      } else {
        canApprove = false;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (title != null && title.trim().isNotEmpty) ...<Widget>[
          Text(
            title,
            style: typography.labelLarge.copyWith(color: colors.onSurface),
          ),
          SizedBox(height: spacing.space1),
        ],
        if (instructions != null && instructions.trim().isNotEmpty) ...<Widget>[
          Text(
            instructions,
            style: typography.body.copyWith(color: colors.onSurface),
          ),
          SizedBox(height: spacing.space3),
        ],
        if (hasProposal) ...<Widget>[
          _buildProposalSection(
            context,
            l10n,
            pause,
            isBusy: isBusy,
            isEditing: isEditingProposal,
          ),
          SizedBox(height: spacing.space3),
        ],
        if (pause.allowFeedback) ...<Widget>[
          HiveTextField(
            key: const Key('pauses_feedback_field'),
            label: l10n.pausesFeedbackLabel,
            hintText: l10n.pausesFeedbackHint,
            controller: _feedbackController,
            multiline: true,
            enabled: !isBusy,
            onChanged: widget.onFeedbackDraftChanged,
          ),
          SizedBox(height: spacing.space3),
        ],
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: <Widget>[
            HiveButton(
              key: const Key('pauses_reject_button'),
              label: submittingAction == PauseSubmittingAction.reject
                  ? l10n.pausesSubmittingLabel
                  : l10n.pausesRejectAction,
              variant: HiveButtonVariant.secondary,
              loading: submittingAction == PauseSubmittingAction.reject,
              onPressed: isBusy
                  ? null
                  : () => widget.onReject(_feedbackController.text),
            ),
            SizedBox(width: spacing.space2),
            HiveButton(
              key: const Key('pauses_approve_button'),
              label: submittingAction == PauseSubmittingAction.approve
                  ? l10n.pausesSubmittingLabel
                  : (isEditingProposal
                        ? l10n.pausesApproveEditedAction
                        : l10n.pausesApproveAction),
              loading: submittingAction == PauseSubmittingAction.approve,
              onPressed: canApprove
                  ? () => widget.onApprove(
                      _feedbackController.text,
                      approvedProposal,
                    )
                  : null,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildProposalSection(
    BuildContext context,
    AppLocalizations l10n,
    Pause pause, {
    required bool isBusy,
    required bool isEditing,
  }) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final source = pause.proposalSource;
    final headingText = source == null
        ? l10n.pausesProposalHeadingGeneric
        : l10n.pausesProposalHeading(source);

    final Widget actionButton;
    if (isEditing) {
      actionButton = HiveButton(
        key: const Key('pauses_proposal_discard_button'),
        label: l10n.pausesProposalDiscardAction,
        variant: HiveButtonVariant.ghost,
        size: HiveButtonSize.small,
        onPressed: isBusy ? null : widget.onDiscardProposalEdit,
      );
    } else {
      actionButton = HiveButton(
        key: const Key('pauses_proposal_edit_button'),
        label: l10n.pausesProposalEditAction,
        variant: HiveButtonVariant.secondary,
        size: HiveButtonSize.small,
        onPressed: isBusy
            ? null
            : () {
                final pretty = PauseL10n.prettyJson(pause.proposal);
                _proposalController
                  ..text = pretty
                  ..selection = TextSelection.collapsed(offset: pretty.length);
                widget.onStartProposalEdit(pretty);
              },
      );
    }

    final errorText = switch (widget.proposalCheck) {
      ProposalDraftInvalid(:final messages) => messages.join('\n'),
      _ => null,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  headingText,
                  style: typography.label.copyWith(color: colors.onSurface),
                ),
              ),
            ),
            SizedBox(width: spacing.space2),
            actionButton,
          ],
        ),
        SizedBox(height: spacing.space1),
        if (isEditing)
          Semantics(
            liveRegion: true,
            child: HiveTextArea(
              key: const Key('pauses_proposal_field'),
              label: l10n.pausesProposalEditorLabel,
              mono: true,
              minLines: 6,
              maxLines: 16,
              controller: _proposalController,
              enabled: !isBusy,
              errorText: errorText,
              onChanged: widget.onProposalDraftChanged,
            ),
          )
        else
          HiveCodeBlock(
            key: const Key('pauses_proposal_view'),
            code: PauseL10n.prettyJson(pause.proposal),
            copyLabel: l10n.pausesProposalCopy,
            maxHeight: spacing.space8 * 5,
          ),
      ],
    );
  }

  Widget _buildQuestionSection(
    BuildContext context,
    AppLocalizations l10n,
    Pause pause,
  ) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final isBusy = widget.state.isSubmitting;
    final questions = pause.questions;
    final total = questions.length;

    return FocusTraversalGroup(
      policy: WidgetOrderTraversalPolicy(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (final (i, question) in questions.indexed) ...<Widget>[
            Text(
              total == 1
                  ? l10n.pausesQuestionLabel(1)
                  : l10n.pausesQuestionOfLabel(i + 1, total),
              key: Key('pauses_question_label_$i'),
              style: typography.label.copyWith(color: colors.onSurfaceMuted),
            ),
            SizedBox(height: spacing.spaceHalf),
            if (question.question.trim().isNotEmpty) ...<Widget>[
              Text(
                question.question,
                style: typography.labelLarge.copyWith(color: colors.onSurface),
              ),
              SizedBox(height: spacing.space2),
            ],
            if (question.suggestions.isNotEmpty) ...<Widget>[
              Wrap(
                spacing: spacing.space1,
                runSpacing: spacing.space1,
                children: <Widget>[
                  for (final (j, suggestion) in question.suggestions.indexed)
                    HiveSuggestionButton(
                      key: Key('pauses_suggestion_${i}_$j'),
                      label: suggestion,
                      semanticHint: l10n.pausesSuggestionHint(i + 1),
                      onPressed: isBusy
                          ? null
                          : () => _selectSuggestion(i, suggestion),
                    ),
                ],
              ),
              SizedBox(height: spacing.space2),
            ],
            HiveTextField(
              key: Key('pauses_answer_field_$i'),
              label: l10n.pausesAnswerLabel,
              semanticLabel: l10n.pausesQuestionFieldSemantic(
                i + 1,
                question.question,
              ),
              hintText: l10n.pausesAnswerHint,
              controller: _answerControllers[i],
              multiline: true,
              enabled: !isBusy,
              onChanged: (value) => widget.onAnswerDraftChanged(i, value),
            ),
            SizedBox(height: i == total - 1 ? spacing.space3 : spacing.space5),
          ],
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: HiveButton(
              key: const Key('pauses_submit_answer_button'),
              label:
                  widget.state.submittingAction == PauseSubmittingAction.answer
                  ? l10n.pausesSubmittingLabel
                  : l10n.pausesSubmitAnswerAction,
              loading:
                  widget.state.submittingAction == PauseSubmittingAction.answer,
              onPressed: isBusy ? null : widget.onSubmitAnswer,
            ),
          ),
          if (widget.state.showsAnswerRequiredError(pause.id)) ...<Widget>[
            SizedBox(height: spacing.space1),
            Semantics(
              liveRegion: true,
              child: HiveFieldMessage(
                key: const Key('pauses_answer_required_error'),
                text: l10n.pausesAnswerRequiredError,
                isError: true,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPermissionSection(
    BuildContext context,
    AppLocalizations l10n,
    Pause pause,
  ) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final motion = context.hiveMotion;
    final request = pause.permissionRequest;
    if (request == null) {
      return Text(
        l10n.pausesPermissionMissing,
        style: typography.body.copyWith(color: colors.onSurface),
      );
    }

    final isBusy = widget.state.isSubmitting;
    final details = request.details;
    String? primaryId;
    for (final option in request.options) {
      if (option.kind.startsWith('allow')) {
        primaryId = option.id;
        break;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Semantics(
          header: true,
          child: Text(
            l10n.pausesPermissionHeader(request.harness.displayName),
            style: typography.label.copyWith(color: colors.onSurface),
          ),
        ),
        SizedBox(height: spacing.space1),
        Tooltip(
          message: request.toolTitle,
          excludeFromSemantics: true,
          waitDuration: motion.resolve(context, motion.long),
          exitDuration: motion.resolve(context, motion.short),
          padding: EdgeInsets.symmetric(
            horizontal: spacing.space1,
            vertical: spacing.spaceHalf,
          ),
          decoration: ShapeDecoration(
            color: colors.surface3,
            shape: RoundedRectangleBorder(
              borderRadius: context.hiveRadii.control,
              side: BorderSide(
                color: colors.borderSubtle,
                width: context.hiveElevation.hairline,
              ),
            ),
          ),
          textStyle: typography.bodySmall.copyWith(color: colors.onSurface),
          child: Text(
            request.toolTitle,
            key: const Key('pauses_permission_tool_title'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: typography.labelLarge.copyWith(color: colors.onSurface),
          ),
        ),
        SizedBox(height: spacing.spaceHalf),
        Text(
          l10n.pausesPermissionToolKind(request.toolKind),
          style: typography.label.copyWith(color: colors.onSurfaceMuted),
        ),
        SizedBox(height: spacing.space3),
        if (details != null && details.trim().isNotEmpty)
          HiveCodeBlock(
            key: const Key('pauses_permission_details'),
            code: details,
            copyLabel: l10n.pausesPermissionCopyDetails,
            maxHeight: spacing.space8 * 5,
          )
        else
          Text(
            l10n.pausesPermissionNoDetails,
            key: const Key('pauses_permission_no_details'),
            style: typography.body.copyWith(color: colors.onSurfaceMuted),
          ),
        SizedBox(height: spacing.space3),
        if (request.options.isEmpty)
          Text(
            l10n.pausesPermissionNoOptions,
            style: typography.body.copyWith(color: colors.onSurfaceMuted),
          )
        else
          Wrap(
            spacing: spacing.space2,
            runSpacing: spacing.space2,
            children: <Widget>[
              for (final option in request.options)
                HiveButton(
                  key: ValueKey<String>(
                    'pauses_permission_option_${option.id}',
                  ),
                  label: option.label,
                  variant: option.id == primaryId
                      ? HiveButtonVariant.primary
                      : HiveButtonVariant.secondary,
                  loading: widget.state.submittingOptionId == option.id,
                  onPressed: isBusy
                      ? null
                      : () => widget.onSelectPermissionOption(option.id),
                ),
            ],
          ),
      ],
    );
  }
}
