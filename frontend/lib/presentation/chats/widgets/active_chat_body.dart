import 'dart:async';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/active_chat_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_list_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_review_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/active_chat_conversation.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_dialogs.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_header.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_loading_skeleton.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_tools_dialog.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/review/chat_review_panel.dart';
import 'package:agentic_hive_frontend/presentation/subagents/widgets/subagent_session_panel.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/workspace_registry_controller.dart';
import 'package:agentic_hive_frontend/routes/app_routes.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Body of the chat screen for an existing chat.
class ActiveChatBody extends ConsumerWidget {
  /// Creates an [ActiveChatBody].
  const new({required this.chatId, required this.offline, super.key});

  /// Identifier of the open chat.
  final String chatId;

  /// Whether the backend WebSocket is disconnected.
  final bool offline;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final activeAsync = ref.watch(activeChatControllerProvider(chatId));
    final workspaces =
        ref
            .watch(workspaceRegistryControllerProvider)
            .asData
            ?.value
            .workspaces ??
        const <Workspace>[];

    return activeAsync.when(
      loading: () => ChatLoadingSkeleton(label: l10n.chatLoading),
      error: (error, _) => Center(
        child: SingleChildScrollView(
          child: HiveEmptyState(
            icon: HiveIcons.alert,
            title: l10n.chatLoadErrorTitle,
            message: error is Failure ? error.message : error.toString(),
            action: HiveButton(
              label: l10n.chatRetry,
              variant: HiveButtonVariant.secondary,
              onPressed: () =>
                  ref.invalidate(activeChatControllerProvider(chatId)),
            ),
          ),
        ),
      ),
      data: (state) {
        final chat = state.detail.chat;
        final notifier = ref.read(
          activeChatControllerProvider(chatId).notifier,
        );
        Workspace? workspace;
        if (chat.workspaceId != null) {
          for (final ws in workspaces) {
            if (ws.id == chat.workspaceId) {
              workspace = ws;
              break;
            }
          }
        }

        final reviewState = ref.watch(chatReviewControllerProvider(chatId));
        final reviewNotifier = ref.read(
          chatReviewControllerProvider(chatId).notifier,
        );

        final userMessageCount = state.detail.blocks
            .whereType<ChatBlockUserMessage>()
            .length;
        final agentMessageCount = state.detail.blocks
            .whereType<ChatBlockAgentMessage>()
            .length;
        final turnCount = state.detail.turns.length;

        return LayoutBuilder(
          builder: (context, constraints) {
            final spacing = context.hiveSpacing;
            final wideEnoughForSplit =
                constraints.maxWidth >= spacing.space8 * 16;

            Widget buildConversation(BoxConstraints paneConstraints) =>
                ActiveChatConversation(
                  state: state,
                  workspace: workspace,
                  offline: offline,
                  constraints: paneConstraints,
                );

            final selectedSubagentId = state.selectedSubagentId;
            final Widget? rightPanel;
            if (selectedSubagentId != null) {
              rightPanel = SubagentSessionPanel(
                key: ValueKey<String>('subagent_panel:$selectedSubagentId'),
                subagentId: selectedSubagentId,
                offline: offline,
                onClose: notifier.closeSubagent,
              );
            } else if (reviewState.isOpen) {
              rightPanel = ChatReviewPanel(chatId: chatId);
            } else {
              rightPanel = null;
            }

            final Widget body;
            if (rightPanel == null) {
              body = buildConversation(constraints);
            } else if (wideEnoughForSplit) {
              body = HiveSplitter(
                key: ValueKey<String>('chat_review_splitter:$chatId'),
                initialPosition: reviewState.splitFraction,
                minFirst: spacing.space8 * 5 + spacing.space6,
                minSecond: spacing.space8 * 6,
                semanticLabel: l10n.chatReviewResizeLabel,
                onChanged: reviewNotifier.setSplitFraction,
                first: LayoutBuilder(
                  builder: (context, leftConstraints) =>
                      buildConversation(leftConstraints),
                ),
                second: rightPanel,
              );
            } else {
              body = Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  buildConversation(constraints),
                  Positioned.fill(child: rightPanel),
                ],
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                ChatHeader(
                  chat: chat,
                  workspaceName: workspace?.name,
                  userMessageCount: userMessageCount,
                  agentMessageCount: agentMessageCount,
                  turnCount: turnCount,
                  reviewOpen: reviewState.isOpen && selectedSubagentId == null,
                  onToggleReview: () {
                    notifier.closeSubagent();
                    unawaited(reviewNotifier.toggle());
                  },
                  onRename: () =>
                      unawaited(_handleRename(context, notifier, chat)),
                  onDelete: () => unawaited(_handleDelete(context, ref, chat)),
                  onOpenTools: () => unawaited(
                    showChatToolsDialog(
                      context,
                      chatId: chat.id,
                      harnessId: chat.harnessId,
                    ),
                  ),
                ),
                Expanded(child: body),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _handleRename(
    BuildContext context,
    ActiveChatController notifier,
    Chat chat,
  ) async {
    final next = await showRenameChatDialog(context, currentTitle: chat.title);
    if (next == null || !context.mounted) return;
    await notifier.rename(next);
  }

  Future<void> _handleDelete(
    BuildContext context,
    WidgetRef ref,
    Chat chat,
  ) async {
    final confirmed = await confirmDeleteChat(context);
    if (!confirmed || !context.mounted) return;
    await ref.read(chatListControllerProvider.notifier).delete(chat.id);
    if (!context.mounted) return;
    const NewChatRoute().go(context);
  }
}
