import 'dart:async';

import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/active_chat_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_review_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_composer_bar.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_tools_dialog.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_workspace_menu.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/review/chat_review_format.dart';
import 'package:agentic_hive_frontend/routes/app_routes.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Composer of an open chat, bound to its settings and turn state.
class ActiveChatComposer extends ConsumerWidget {
  /// Creates an [ActiveChatComposer].
  const new({
    required this.state,
    required this.workspace,
    required this.offline,
    super.key,
  });

  /// State of the open chat.
  final ActiveChatState state;

  /// The chat's workspace, or null when it has none.
  final Workspace? workspace;

  /// Whether the backend WebSocket is disconnected.
  final bool offline;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final chat = state.detail.chat;
    final notifier = ref.read(activeChatControllerProvider(chat.id).notifier);
    return ChatComposerBar(
      chatKey: chat.id,
      chatId: chat.id,
      workspaceId: chat.workspaceId,
      onOpenMcp: () => unawaited(
        showChatToolsDialog(
          context,
          chatId: chat.id,
          harnessId: chat.harnessId,
        ),
      ),
      onOpenSkills: () => unawaited(
        showChatToolsDialog(
          context,
          chatId: chat.id,
          harnessId: chat.harnessId,
          section: ChatToolsSection.skills,
        ),
      ),
      onOpenChanges: () => unawaited(
        ref.read(chatReviewControllerProvider(chat.id).notifier).open(),
      ),
      onNewChat: () => const NewChatRoute().go(context),
      workspaceRow: ChatWorkspaceMenu.readOnly(
        workspaceId: chat.workspaceId,
        workspaceName: workspace?.name,
        isGit: workspace?.isGit ?? false,
        targetKind: chat.targetKind,
        worktreeId: chat.worktreeId,
        targetPath: chat.targetPath,
      ),
      harnessId: chat.harnessId,
      model: chat.model,
      effort: chat.effort,
      agentId: chat.agentId,
      fullPermissions: chat.fullPermissions,
      locked: state.selectorsLocked || state.isSending,
      isTurnActive: state.activeTurn != null,
      isSending: state.isSending,
      isStopping: state.isStopping,
      offline: offline,
      readOnly: state.readOnly,
      hintText: state.activeTurn == null
          ? l10n.chatComposerHint
          : state.detail.steeringSupported
          ? l10n.chatComposerSteerHint
          : l10n.chatComposerQueueHint,
      onHarnessChanged: (harness) {
        if (harness == null) return;
        unawaited(
          notifier.updateSettings(
            UpdateChatSettingsRequest(
              harnessId: harness,
              agentId: chat.agentId,
              fullPermissions: chat.fullPermissions,
            ),
          ),
        );
      },
      onModelEffortChanged: (model, effort) => unawaited(
        notifier.updateSettings(
          UpdateChatSettingsRequest(
            harnessId: chat.harnessId,
            model: model,
            effort: effort,
            agentId: chat.agentId,
            fullPermissions: chat.fullPermissions,
          ),
        ),
      ),
      onAgentChanged: (agentId) => unawaited(
        notifier.updateSettings(
          UpdateChatSettingsRequest(
            harnessId: chat.harnessId,
            model: chat.model,
            effort: chat.effort,
            agentId: agentId,
            fullPermissions: chat.fullPermissions,
          ),
        ),
      ),
      onFullPermissionsChanged: (value) => unawaited(
        notifier.updateSettings(
          UpdateChatSettingsRequest(
            harnessId: chat.harnessId,
            model: chat.model,
            effort: chat.effort,
            agentId: chat.agentId,
            fullPermissions: value,
          ),
        ),
      ),
      onSend: (text, attachments) =>
          notifier.send(text, attachments: attachments),
      onSteer: (text, attachments) =>
          notifier.steer(text, attachments: attachments),
      onQueue: (text, attachments) =>
          notifier.queueMessage(text, attachments: attachments),
      steeringSupported: state.detail.steeringSupported,
      queueing: state.selectorsLocked || state.detail.queue.messages.isNotEmpty,
      onStop: () => unawaited(notifier.stop()),
      reviewCommentCards: <HiveAttachmentCard>[
        for (final comment in state.detail.reviewComments)
          HiveAttachmentCard.file(
            key: Key('chat_review_comment_${comment.id}'),
            fileName: reviewCommentLabel(comment),
            removeSemanticLabel: l10n.chatReviewRemoveComment(comment.path),
            onRemoved: () =>
                unawaited(notifier.removeReviewComment(comment.id)),
            onPressed: () => unawaited(
              ref
                  .read(chatReviewControllerProvider(chat.id).notifier)
                  .openFullFile(
                    comment.path,
                    line: reviewCommentFileLine(comment),
                  ),
            ),
          ),
      ],
    );
  }
}
