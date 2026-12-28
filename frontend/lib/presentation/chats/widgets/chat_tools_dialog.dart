import 'dart:async';

import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/active_chat_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_mcp_servers_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/mcp/mcp_servers_list.dart';
import 'package:agentic_hive_frontend/presentation/harnesses/controllers/mcp_sign_in_controller.dart';
import 'package:agentic_hive_frontend/presentation/skills/controllers/skills_controller.dart';
import 'package:agentic_hive_frontend/presentation/skills/widgets/skills_pane.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Sections of the Tools dialog.
enum ChatToolsSection {
  /// MCP servers, opened by `/mcp` and the Tools button.
  mcpServers,

  /// Skills, opened by `/skills`.
  skills,
}

/// Opens the Tools dialog of [chatId] on [section].
Future<void> showChatToolsDialog(
  BuildContext context, {
  required String chatId,
  required HarnessId harnessId,
  ChatToolsSection section = ChatToolsSection.mcpServers,
}) {
  final l10n = AppLocalizations.of(context)!;
  return HiveDialog.show<void>(
    context: context,
    barrierLabel: l10n.chatMcpClose,
    builder: (_) => _ChatToolsDialog(
      chatId: chatId,
      harnessId: harnessId,
      initialSection: section,
    ),
  );
}

class _ChatToolsDialog extends ConsumerStatefulWidget {
  const new({
    required this.chatId,
    required this.harnessId,
    required this.initialSection,
  });

  final String chatId;
  final HarnessId harnessId;
  final ChatToolsSection initialSection;

  @override
  ConsumerState<_ChatToolsDialog> createState() => _ChatToolsDialogState();
}

class _ChatToolsDialogState extends ConsumerState<_ChatToolsDialog> {
  late ChatToolsSection _section = widget.initialSection;

  // A section loads when first shown and then stays loaded.
  late final Set<ChatToolsSection> _opened = <ChatToolsSection>{_section};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final colors = context.hiveColors;

    final serversAsync = _opened.contains(ChatToolsSection.mcpServers)
        ? ref.watch(chatMcpServersControllerProvider(widget.chatId))
        : const AsyncLoading<ChatMcpServersState>();
    final skillsProvider = skillsControllerProvider((
      harnessId: widget.harnessId,
      chatId: widget.chatId,
    ));
    final skillsAsync = _opened.contains(ChatToolsSection.skills)
        ? ref.watch(skillsProvider)
        : const AsyncLoading<SkillsState>();
    final showsSkills = _section == ChatToolsSection.skills;
    final signInView =
        ref
            .watch(mcpSignInControllerProvider(widget.harnessId))
            .asData
            ?.value ??
        const McpSignInViewState();
    final activeState = ref
        .watch(activeChatControllerProvider(widget.chatId))
        .asData
        ?.value;

    ref.listen<AsyncValue<McpSignInViewState>>(
      mcpSignInControllerProvider(widget.harnessId),
      (previous, next) {
        final prevStates =
            previous?.asData?.value.states ?? const <String, McpSignInState>{};
        final nextStates = next.asData?.value.states;
        if (nextStates == null) return;
        for (final entry in nextStates.entries) {
          final prev = prevStates[entry.key];
          if (entry.value.status == McpSignInStatus.succeeded &&
              prev?.status.isActive == true) {
            unawaited(
              ref
                  .read(
                    chatMcpServersControllerProvider(widget.chatId).notifier,
                  )
                  .refresh(),
            );
            HiveToast.show(
              context,
              message: l10n.mcpSignInSucceeded(entry.key),
              tone: HiveToastTone.success,
            );
          }
        }
      },
    );
    final offline = ref.watch(
      backendConnectionProvider.select((conn) {
        final session = conn.sessionOrNull;
        return session == null || session.isClosed;
      }),
    );

    final String? lockedReason;
    if (offline) {
      lockedReason = showsSkills
          ? l10n.skillsLockedOffline
          : l10n.chatMcpLockedOffline;
    } else if (activeState?.readOnly ?? false) {
      lockedReason = l10n.chatMcpLockedFolderMissing;
    } else if (activeState?.selectorsLocked ?? false) {
      lockedReason = showsSkills
          ? l10n.skillsLockedTurnRunning
          : l10n.chatMcpLockedTurnRunning;
    } else {
      lockedReason = null;
    }

    final signInController = ref.read(
      mcpSignInControllerProvider(widget.harnessId).notifier,
    );

    Widget mcpServers() => serversAsync.when(
      loading: () => Padding(
        padding: EdgeInsets.symmetric(vertical: spacing.space4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Semantics(
              label: l10n.chatMcpLoading,
              child: HiveSpinner(
                size: spacing.space2,
                color: colors.onSurfaceMuted,
              ),
            ),
            SizedBox(width: spacing.space1),
            Text(
              l10n.chatMcpLoading,
              style: typography.body.copyWith(color: colors.onSurfaceMuted),
            ),
          ],
        ),
      ),
      error: (error, _) => HiveEmptyState(
        icon: HiveIcons.alert,
        title: l10n.chatMcpErrorTitle,
        message: error is Failure ? error.message : error.toString(),
        action: HiveButton(
          label: l10n.chatRetry,
          variant: HiveButtonVariant.secondary,
          onPressed: () =>
              ref.invalidate(chatMcpServersControllerProvider(widget.chatId)),
        ),
      ),
      data: (state) => McpServersList(
        response: state.response,
        query: _query,
        onQueryChanged: (next) => setState(() => _query = next),
        togglingServers: state.togglingServers,
        signInStates: signInView.states,
        signInErrors: signInView.errors,
        isRefreshing: state.isRefreshing,
        actionError: state.actionError,
        lockedReason: lockedReason,
        onToggleServer: (serverName, {required enabled}) => unawaited(
          ref
              .read(chatMcpServersControllerProvider(widget.chatId).notifier)
              .setEnabled(serverName, enabled: enabled),
        ),
        onStartSignIn: (serverName) => unawaited(
          signInController.startSignIn(serverName, chatId: widget.chatId),
        ),
        onCancelSignIn: (serverName) =>
            unawaited(signInController.cancelSignIn(serverName)),
      ),
    );

    final refreshing = showsSkills
        ? skillsAsync.value?.isRefreshing ?? true
        : serversAsync.value?.isRefreshing ?? true;

    return HiveDialog(
      title: '${l10n.chatToolsButton} · ${widget.harnessId.displayName}',
      content: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: spacing.space8 * 7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: HiveSegmentedControl<ChatToolsSection>(
                key: const Key('chat_tools_sections'),
                semanticLabel: l10n.chatToolsButton,
                selected: _section,
                segments: <HiveSegment<ChatToolsSection>>[
                  HiveSegment<ChatToolsSection>(
                    value: ChatToolsSection.mcpServers,
                    label: l10n.chatMcpSectionTitle,
                  ),
                  HiveSegment<ChatToolsSection>(
                    value: ChatToolsSection.skills,
                    label: l10n.skillsTitle,
                  ),
                ],
                onChanged: (next) => setState(() {
                  _section = next;
                  _query = '';
                  _opened.add(next);
                }),
              ),
            ),
            SizedBox(height: spacing.space2),
            Flexible(
              child: showsSkills
                  ? SkillsPane(
                      scope: (
                        harnessId: widget.harnessId,
                        chatId: widget.chatId,
                      ),
                      lockedReason: lockedReason,
                      autofocusSearch: true,
                    )
                  : mcpServers(),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        HiveButton(
          key: const Key('chat_mcp_refresh_button'),
          label: l10n.chatMcpRefresh,
          icon: HiveIcons.refresh,
          variant: HiveButtonVariant.ghost,
          onPressed: refreshing
              ? null
              : () => unawaited(
                  showsSkills
                      ? ref.read(skillsProvider.notifier).refresh()
                      : ref
                            .read(
                              chatMcpServersControllerProvider(widget.chatId)
                                  .notifier,
                            )
                            .refresh(),
                ),
        ),
        HiveButton(
          key: const Key('chat_mcp_close_button'),
          label: l10n.chatMcpClose,
          variant: HiveButtonVariant.secondary,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
