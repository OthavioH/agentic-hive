import 'dart:async';

import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_attachment_drafts.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/active_chat_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_composer_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_list_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/new_chat_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_composer_bar.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_dialogs.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_header.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_transcript.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_workspace_menu.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/new_chat_welcome.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/workspace_registry_controller.dart';
import 'package:agentic_hive_frontend/routes/app_routes.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Chat screen for `/chats/new` (`chatId == null`) or `/chats/:id`.
class ChatPage extends ConsumerWidget {
  /// Creates a [ChatPage].
  const new({this.chatId, super.key});

  /// Identifier of the open chat, or `null` for the new-chat draft state.
  final String? chatId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final chatKey = chatId ?? 'new';
    final composer = ref.watch(chatComposerControllerProvider(chatKey));
    final offline = ref.watch(
      backendConnectionProvider.select((conn) {
        final session = conn.sessionOrNull;
        return session == null || session.isClosed;
      }),
    );

    final Widget body = chatId == null
        ? _NewChatBody(offline: offline)
        : _ActiveChatBody(chatId: chatId!, offline: offline);

    return HivePage(
      child: HiveDropZone(
        active: composer.dropActive,
        caption: l10n.chatDropCaption,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (offline) ...<Widget>[
              HiveBanner(
                key: const Key('chat_offline_banner'),
                tone: HiveFeedbackTone.warning,
                title: l10n.chatOffline,
              ),
              SizedBox(height: spacing.space2),
            ],
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

class _NewChatBody extends ConsumerWidget {
  const new({required this.offline});

  final bool offline;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final draftAsync = ref.watch(newChatControllerProvider);

    return draftAsync.when(
      loading: () =>
          NewChatWelcome(draft: null, offline: offline, onStart: (_, _) {}),
      error: (error, _) => Center(
        child: SingleChildScrollView(
          child: HiveEmptyState(
            icon: HiveIcons.alert,
            title: l10n.chatLoadErrorTitle,
            message: error.toString(),
            action: HiveButton(
              label: l10n.chatRetry,
              variant: HiveButtonVariant.secondary,
              onPressed: () => ref.invalidate(newChatControllerProvider),
            ),
          ),
        ),
      ),
      data: (draft) => NewChatWelcome(
        draft: draft,
        offline: offline,
        onStart: (text, attachments) =>
            unawaited(_startChat(context, ref, text, attachments)),
      ),
    );
  }

  Future<void> _startChat(
    BuildContext context,
    WidgetRef ref,
    String text,
    List<ChatAttachmentDraft> attachments,
  ) async {
    final result = await ref
        .read(newChatControllerProvider.notifier)
        .start(text, attachments: attachments);
    if (!context.mounted) return;
    if (result case Success<Chat>(:final value)) {
      ChatRoute(id: value.id).go(context);
    }
  }
}

class _ActiveChatBody extends ConsumerWidget {
  const new({required this.chatId, required this.offline});

  final String chatId;
  final bool offline;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final activeAsync = ref.watch(activeChatControllerProvider(chatId));
    final workspaces =
        ref
            .watch(workspaceRegistryControllerProvider)
            .asData
            ?.value
            .workspaces ??
        const <Workspace>[];

    return activeAsync.when(
      loading: () => _ChatLoadingSkeleton(label: l10n.chatLoading),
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

        return LayoutBuilder(
          builder: (context, constraints) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              ChatHeader(
                chat: chat,
                workspaceName: workspace?.name,
                onRename: () =>
                    unawaited(_handleRename(context, notifier, chat)),
                onDelete: () => unawaited(_handleDelete(context, ref, chat)),
              ),
              Expanded(
                child: Align(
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
                            answeringIds: state.answeringIds,
                            onAnswerPermission: (requestId, optionId) =>
                                unawaited(
                                  notifier.answerPermission(
                                    requestId,
                                    optionId,
                                  ),
                                ),
                            onAnswerQuestion: (questionId, answers) =>
                                unawaited(
                                  notifier.answerQuestion(questionId, answers),
                                ),
                            isRetrying: state.isSending,
                            onRetry: () => unawaited(notifier.retry()),
                          ),
                        ),
                        if (state.selectorsLocked) ...<Widget>[
                          SizedBox(height: spacing.space1),
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              l10n.chatRunning,
                              style: context.hiveTypography.bodySmall.copyWith(
                                color: context.hiveColors.onSurfaceMuted,
                              ),
                            ),
                          ),
                        ],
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
                        SizedBox(height: spacing.space2),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight:
                                constraints.maxHeight *
                                (constraints.maxHeight < spacing.space8 * 8 ||
                                        constraints.maxWidth <
                                            spacing.space8 * 8
                                    ? 0.30
                                    : 0.55),
                          ),
                          child: SingleChildScrollView(
                            reverse: true,
                            child: ChatComposerBar(
                              chatKey: chatId,
                              workspaceId: chat.workspaceId,
                              workspaceChip: ChatWorkspaceMenu.readOnly(
                                workspaceName: workspace?.name,
                                rootPath: workspace?.rootPath,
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
                              hintText: l10n.chatComposerHint,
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
                              onModelEffortChanged: (model, effort) =>
                                  unawaited(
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
                              onSend: (text, attachments) => unawaited(
                                notifier.send(text, attachments: attachments),
                              ),
                              onStop: () => unawaited(notifier.stop()),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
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

class _ChatLoadingSkeleton extends StatelessWidget {
  const new({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final spacing = context.hiveSpacing;
    return Semantics(
      label: label,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          HivePageHeader(title: label),
          HiveInsetPanel(
            child: SizedBox(height: spacing.space8, width: double.infinity),
          ),
          SizedBox(height: spacing.space2),
          HiveInsetPanel(
            child: SizedBox(height: spacing.space8 * 2, width: double.infinity),
          ),
        ],
      ),
    );
  }
}
