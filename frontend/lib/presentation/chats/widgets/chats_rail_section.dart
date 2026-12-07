import 'dart:async';

import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_list_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_dialogs.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/workspace_registry_controller.dart';
import 'package:agentic_hive_frontend/routes/app_routes.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Filter sentinel for scratch chats with no workspace.
const String _noWorkspaceSentinel = '__none__';

/// Collapsible Chats section hosted inside the Workspaces rail panel below
/// `SideRailTree`.
class ChatsRailSection extends ConsumerWidget {
  /// Creates a [ChatsRailSection].
  const new({required this.currentLocation, this.onChatSelected, super.key});

  /// Current router path used to highlight the open chat row and redirect on
  /// delete.
  final String currentLocation;

  /// Called after selecting a chat row so the rail panel can close if unpinned.
  final VoidCallback? onChatSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final colors = context.hiveColors;
    final listAsync = ref.watch(chatListControllerProvider);
    final workspaces =
        ref
            .watch(workspaceRegistryControllerProvider)
            .asData
            ?.value
            .workspaces ??
        const <Workspace>[];
    final workspaceNames = <String, String>{
      for (final ws in workspaces) ws.id: ws.name,
    };
    final activeFilter = listAsync.asData?.value.workspaceFilter;

    final filterSelect = Padding(
      padding: EdgeInsets.only(bottom: spacing.space2),
      child: HiveSelect<String?>(
        key: const Key('chats_rail_workspace_filter'),
        label: l10n.chatWorkspaceLabel,
        semanticLabel: l10n.chatWorkspaceLabel,
        value: activeFilter,
        options: <HiveSelectOption<String?>>[
          HiveSelectOption<String?>(value: null, label: l10n.chatsFilterAll),
          HiveSelectOption<String?>(
            value: _noWorkspaceSentinel,
            label: l10n.chatsFilterNoWorkspace,
          ),
          for (final ws in workspaces)
            HiveSelectOption<String?>(value: ws.id, label: ws.name),
        ],
        onChanged: (value) => unawaited(
          ref.read(chatListControllerProvider.notifier).setFilter(value),
        ),
      ),
    );

    return HiveCollapsibleSection(
      key: const Key('chats_rail_section'),
      title: l10n.chatsSectionTitle,
      initiallyExpanded: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          filterSelect,
          listAsync.when(
            loading: () => Padding(
              padding: EdgeInsets.all(spacing.space2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  HiveInsetPanel(
                    child: SizedBox(
                      height: spacing.space4,
                      width: double.infinity,
                    ),
                  ),
                  SizedBox(height: spacing.space1),
                  HiveInsetPanel(
                    child: SizedBox(
                      height: spacing.space4,
                      width: double.infinity,
                    ),
                  ),
                ],
              ),
            ),
            error: (_, _) => Padding(
              padding: EdgeInsets.all(spacing.space2),
              child: HiveBanner(
                tone: HiveFeedbackTone.danger,
                density: HiveBannerDensity.compact,
                title: l10n.chatsLoadError,
                actions: <Widget>[
                  HiveButton(
                    label: l10n.chatsRetry,
                    variant: HiveButtonVariant.ghost,
                    size: HiveButtonSize.small,
                    onPressed: () => unawaited(
                      ref.read(chatListControllerProvider.notifier).refresh(),
                    ),
                  ),
                ],
              ),
            ),
            data: (state) {
              if (state.items.isEmpty) {
                return Padding(
                  padding: EdgeInsets.all(spacing.space2),
                  child: Text(
                    state.workspaceFilter == null
                        ? l10n.chatsEmpty
                        : l10n.chatsEmptyFiltered,
                    style: typography.bodySmall.copyWith(
                      color: colors.onSurfaceMuted,
                    ),
                  ),
                );
              }

              return ConstrainedBox(
                constraints: BoxConstraints(maxHeight: spacing.space8 * 3),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: state.items.length,
                  itemBuilder: (context, index) {
                    final chat = state.items[index];
                    final isStopping = state.stoppingIds.contains(chat.id);
                    final isSelected = currentLocation == '/chats/${chat.id}';
                    final title = chat.title.trim().isEmpty
                        ? l10n.chatUntitled
                        : chat.title;
                    final subtitle = chat.workspaceId == null
                        ? l10n.chatsFilterNoWorkspace
                        : (workspaceNames[chat.workspaceId!] ??
                              l10n.chatsFilterNoWorkspace);

                    return HiveTreeItem(
                      key: ValueKey<String>('chat_rail_item_${chat.id}'),
                      label: title,
                      subtitle: subtitle,
                      selected: isSelected,
                      leading: _statusDot(l10n, chat.latestTurnStatus),
                      trailing: isStopping
                          ? Semantics(
                              label: l10n.chatsStoppingTurn,
                              child: HiveTooltip(
                                message: l10n.chatsStoppingTurn,
                                child: HiveSpinner(
                                  size: spacing.space4,
                                  color: colors.onSurfaceMuted,
                                ),
                              ),
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                HiveIconButton(
                                  key: ValueKey<String>(
                                    'chat_rail_rename_${chat.id}',
                                  ),
                                  icon: HiveIcons.edit,
                                  size: HiveButtonSize.small,
                                  semanticLabel: l10n.chatRenameAction,
                                  onPressed: () => unawaited(
                                    _handleRename(context, ref, chat, title),
                                  ),
                                ),
                                HiveIconButton(
                                  key: ValueKey<String>(
                                    'chat_rail_delete_${chat.id}',
                                  ),
                                  icon: HiveIcons.delete,
                                  size: HiveButtonSize.small,
                                  semanticLabel: l10n.chatDeleteAction,
                                  onPressed: () => unawaited(
                                    _handleDelete(context, ref, chat),
                                  ),
                                ),
                              ],
                            ),
                      onPressed: () {
                        ChatRoute(id: chat.id).go(context);
                        onChatSelected?.call();
                      },
                    );
                  },
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget? _statusDot(AppLocalizations l10n, ChatTurnStatus? status) {
    return switch (status) {
      ChatTurnStatus.running => HiveStatusDot(
        status: HiveNodeStatus.running,
        semanticLabel: l10n.chatsStatusRunning,
      ),
      ChatTurnStatus.waiting => HiveStatusDot(
        status: HiveNodeStatus.paused,
        semanticLabel: l10n.chatsStatusWaiting,
      ),
      ChatTurnStatus.interrupted || ChatTurnStatus.failed => HiveStatusDot(
        status: HiveNodeStatus.failed,
        semanticLabel: l10n.chatsStatusInterrupted,
      ),
      ChatTurnStatus.completed || ChatTurnStatus.cancelled || null => null,
    };
  }

  Future<void> _handleRename(
    BuildContext context,
    WidgetRef ref,
    Chat chat,
    String currentTitle,
  ) async {
    final next = await showRenameChatDialog(
      context,
      currentTitle: currentTitle,
    );
    if (next == null || !context.mounted) return;
    await ref.read(chatListControllerProvider.notifier).rename(chat.id, next);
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
    if (currentLocation == '/chats/${chat.id}') {
      const NewChatRoute().go(context);
    }
  }
}
