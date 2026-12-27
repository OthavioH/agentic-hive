import 'dart:async';

import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/active_chat_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_mcp_servers_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/mcp/mcp_servers_list.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the searchable MCP servers dialog for [chatId].
///
/// Called by the chat header Tools button and reusable directly by `/mcp`
/// (#605).
Future<void> showChatMcpServersDialog(
  BuildContext context, {
  required String chatId,
  required HarnessId harnessId,
}) {
  final l10n = AppLocalizations.of(context)!;
  return HiveDialog.show<void>(
    context: context,
    barrierLabel: l10n.chatMcpClose,
    builder: (_) => _ChatMcpServersDialog(chatId: chatId, harnessId: harnessId),
  );
}

class _ChatMcpServersDialog extends ConsumerStatefulWidget {
  const new({required this.chatId, required this.harnessId});

  final String chatId;
  final HarnessId harnessId;

  @override
  ConsumerState<_ChatMcpServersDialog> createState() =>
      _ChatMcpServersDialogState();
}

class _ChatMcpServersDialogState extends ConsumerState<_ChatMcpServersDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final colors = context.hiveColors;

    final serversAsync = ref.watch(
      chatMcpServersControllerProvider(widget.chatId),
    );
    final activeState = ref
        .watch(activeChatControllerProvider(widget.chatId))
        .asData
        ?.value;
    final offline = ref.watch(
      backendConnectionProvider.select((conn) {
        final session = conn.sessionOrNull;
        return session == null || session.isClosed;
      }),
    );

    final String? lockedReason;
    if (offline) {
      lockedReason = l10n.chatMcpLockedOffline;
    } else if (activeState?.readOnly ?? false) {
      lockedReason = l10n.chatMcpLockedFolderMissing;
    } else if (activeState?.selectorsLocked ?? false) {
      lockedReason = l10n.chatMcpLockedTurnRunning;
    } else {
      lockedReason = null;
    }

    final controller = ref.read(
      chatMcpServersControllerProvider(widget.chatId).notifier,
    );

    final content = serversAsync.when(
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
      data: (state) => ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: spacing.space8 * 7,
          maxWidth: spacing.space8 * 9,
          maxHeight: spacing.space8 * 7,
        ),
        child: McpServersList(
          response: state.response,
          query: _query,
          onQueryChanged: (next) => setState(() => _query = next),
          togglingServers: state.togglingServers,
          isRefreshing: state.isRefreshing,
          actionError: state.actionError,
          lockedReason: lockedReason,
          onToggleServer: (serverName, {required enabled}) =>
              unawaited(controller.setEnabled(serverName, enabled: enabled)),
        ),
      ),
    );

    final refreshing = serversAsync.asData?.value.isRefreshing ?? false;

    return HiveDialog(
      title: '${l10n.chatToolsButton} · ${widget.harnessId.displayName}',
      content: content,
      actions: <Widget>[
        HiveButton(
          key: const Key('chat_mcp_refresh_button'),
          label: l10n.chatMcpRefresh,
          icon: HiveIcons.refresh,
          variant: HiveButtonVariant.ghost,
          onPressed: serversAsync.isLoading || refreshing
              ? null
              : () => unawaited(controller.refresh()),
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
