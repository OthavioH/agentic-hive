import 'dart:async';

import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_file_link.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/active_chat_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_review_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/active_chat_composer.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_background_shells_bar.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_form_panel.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_transcript.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/queue/chat_queue_panel.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/review/chat_review_format.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/tasks/chat_task_list_panel.dart';
import 'package:agentic_hive_frontend/presentation/subagents/widgets/chat_subagents_bar.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Transcript of an open chat with its notices and the composer below.
class ActiveChatConversation extends ConsumerWidget {
  /// Creates an [ActiveChatConversation].
  const new({
    required this.state,
    required this.workspace,
    required this.offline,
    required this.constraints,
    super.key,
  });

  /// State of the open chat.
  final ActiveChatState state;

  /// The chat's workspace, or null when it has none.
  final Workspace? workspace;

  /// Whether the backend WebSocket is disconnected.
  final bool offline;

  /// Size available to the whole chat, which limits the composer's height.
  final BoxConstraints constraints;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final notifier = ref.read(
      activeChatControllerProvider(state.detail.chat.id).notifier,
    );
    final form = state.pendingForms.values.firstOrNull;
    final reviewNotifier = ref.read(
      chatReviewControllerProvider(state.detail.chat.id).notifier,
    );
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: spacing.space8 * 12 + spacing.space4,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: ChatTranscript(
                detail: state.detail,
                pendingPermissions: state.pendingPermissions,
                pendingQuestions: state.pendingQuestions,
                getAttachment: ref.watch(getChatAttachmentProvider),
                getToolCallImage: ref.watch(getToolCallImageProvider),
                answeringIds: state.answeringIds,
                onAnswerPermission: (requestId, optionId) =>
                    unawaited(notifier.answerPermission(requestId, optionId)),
                onAnswerQuestion: (questionId, answers) =>
                    unawaited(notifier.answerQuestion(questionId, answers)),
                onOpenReviewComment: (comment) => unawaited(
                  ref
                      .read(
                        chatReviewControllerProvider(state.detail.chat.id)
                            .notifier,
                      )
                      .openFullFile(
                        comment.path,
                        line: reviewCommentFileLine(comment),
                      ),
                ),
                onTapLink: (href) => _handleConversationLink(
                  context,
                  href: href,
                  chatFolderPath: state.detail.chat.targetPath,
                  reviewNotifier: reviewNotifier,
                ),
                isRetrying: state.isSending,
                onRetry: offline ? null : () => unawaited(notifier.retry()),
              ),
            ),
            if (state.readOnly) ...<Widget>[
              SizedBox(height: spacing.space2),
              HiveBanner(
                key: const Key('chat_folder_missing_banner'),
                tone: HiveFeedbackTone.warning,
                title: l10n.chatFolderMissing,
              ),
            ],
            if (state.sendError case final failure?) ...<Widget>[
              SizedBox(height: spacing.space2),
              HiveBanner(
                key: const Key('chat_send_error_banner'),
                tone: HiveFeedbackTone.danger,
                density: HiveBannerDensity.compact,
                title: failure.message,
              ),
            ],
            if (state.runningBackgroundShells.isNotEmpty) ...<Widget>[
              SizedBox(height: spacing.space2),
              ChatBackgroundShellsBar(
                chatId: state.detail.chat.id,
                shells: state.runningBackgroundShells,
                stoppingShellIds: state.stoppingShellIds,
                offline: offline,
                onStopShell: (shellId) =>
                    unawaited(notifier.stopBackgroundShell(shellId)),
              ),
            ],
            ChatTaskListPanel(
              key: ValueKey<String>('tasks-${state.detail.chat.id}'),
              detail: state.detail,
              maxHeight: constraints.maxHeight * 0.3,
            ),
            ChatQueuePanel(
              key: ValueKey<String>(state.detail.chat.id),
              chatId: state.detail.chat.id,
              queue: state.detail.queue,
              maxHeight: constraints.maxHeight * 0.3,
              offline: offline,
              readOnly: state.readOnly,
              canSteer:
                  state.activeTurn != null && state.detail.steeringSupported,
            ),
            if (state.detail.subagents.isNotEmpty) ...<Widget>[
              SizedBox(height: spacing.space2),
              ChatSubagentsBar(
                subagents: state.detail.subagents,
                selectedSubagentId: state.selectedSubagentId,
                onSelect: (subagentId) {
                  reviewNotifier.close();
                  notifier.openSubagent(subagentId);
                },
              ),
            ],
            SizedBox(height: spacing.space2),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight:
                    constraints.maxHeight *
                    (constraints.maxHeight < spacing.space8 * 8 ||
                            constraints.maxWidth < spacing.space8 * 8
                        ? 0.30
                        : 0.55),
              ),
              child: SingleChildScrollView(
                reverse: true,
                child: form == null
                    ? ActiveChatComposer(
                        state: state,
                        workspace: workspace,
                        offline: offline,
                      )
                    : ChatFormPanel(
                        key: ValueKey<String>(form.formId),
                        event: form,
                        busy: state.answeringIds.contains(form.formId),
                        onSubmit: offline
                            ? null
                            : (values) => unawaited(
                                notifier.answerForm(
                                  form.formId,
                                  values: values,
                                ),
                              ),
                        onDismiss: offline
                            ? null
                            : () => unawaited(
                                notifier.answerForm(form.formId, dismiss: true),
                              ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _handleConversationLink(
    BuildContext context, {
    required String href,
    required String chatFolderPath,
    required ChatReviewController reviewNotifier,
  }) {
    final resolution = resolveChatFileLink(
      href,
      chatFolderPath: chatFolderPath,
    );
    switch (resolution) {
      case ChatFileLink(:final relativePath, :final line):
        unawaited(reviewNotifier.openFullFile(relativePath, line: line));
      case OutsideChatFolderLink():
        HiveToast.show(
          context,
          tone: HiveToastTone.warning,
          message: AppLocalizations.of(context)!.chatReviewFileOutsideFolder,
        );
      case ExternalOrIgnoredLink():
        break;
    }
  }
}
