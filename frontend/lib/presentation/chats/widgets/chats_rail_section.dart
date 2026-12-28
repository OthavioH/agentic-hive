import 'dart:async';

import 'package:agentic_hive_frontend/core/shell/chats_section_expanded_controller.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_list_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_dialogs.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/side_rail_tree_controller.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/workspace_registry_controller.dart';
import 'package:agentic_hive_frontend/routes/app_routes.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Collapsible Chats section hosted inside [HiveSideRail].
class ChatsRailSection extends ConsumerWidget {
  /// Creates a [ChatsRailSection].
  const new({required this.currentLocation, super.key});

  /// Current router path used to highlight the open chat row and redirect on
  /// delete.
  final String currentLocation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final colors = context.hiveColors;
    final expanded = ref.watch(chatsSectionExpandedControllerProvider);
    final listAsync = ref.watch(chatListControllerProvider);
    final now = ref.watch(sideRailTreeClockProvider)();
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

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < spacing.space8 * 2) {
          return const SizedBox.shrink();
        }
        return HiveRailCollapsibleSection(
          key: const Key('chats_rail_section'),
          icon: HiveIcons.chat,
          label: l10n.chatsSectionTitle,
          expanded: expanded,
          onExpansionChanged: (value) => unawaited(
            ref
                .read(chatsSectionExpandedControllerProvider.notifier)
                .setExpanded(value),
          ),
          child: listAsync.when(
            loading: () => _ChatsRailSkeleton(label: l10n.chatLoading),
            error: (_, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                HiveBanner(
                  tone: HiveFeedbackTone.danger,
                  density: HiveBannerDensity.compact,
                  shrinkWrap: true,
                  title: l10n.chatsLoadError,
                ),
                SizedBox(height: spacing.space1),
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
            data: (state) {
              if (state.items.isEmpty) {
                return Padding(
                  padding: EdgeInsets.all(spacing.space1),
                  child: Text(
                    l10n.chatsEmpty,
                    style: typography.bodySmall.copyWith(
                      color: colors.onSurfaceMuted,
                    ),
                  ),
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  for (final chat in state.items) ...<Widget>[
                    Builder(
                      builder: (context) {
                        final isStopping = state.stoppingIds.contains(chat.id);
                        final isSelected =
                            currentLocation == '/chats/${chat.id}';
                        final title = chat.title.trim().isEmpty
                            ? l10n.chatUntitled
                            : chat.title;
                        final timeLabel = _relativeTime(
                          l10n,
                          now,
                          chat.lastUsedAt,
                        );
                        final scopeLabel = chat.workspaceId == null
                            ? l10n.workspaceGlobalLabel
                            : (workspaceNames[chat.workspaceId!] ??
                                  l10n.workspaceGlobalLabel);
                        final subtitle = state.workspaceId != null
                            ? timeLabel
                            : '$scopeLabel · $timeLabel';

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
                                      size: spacing.space2,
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
                                        _handleRename(
                                          context,
                                          ref,
                                          chat,
                                          title,
                                        ),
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
                          onPressed: () => ChatRoute(id: chat.id).go(context),
                        );
                      },
                    ),
                  ],
                ],
              );
            },
          ),
        );
      },
    );
  }

  String _relativeTime(
    AppLocalizations l10n,
    DateTime now,
    DateTime timestamp,
  ) {
    final diff = now.difference(timestamp);
    if (diff.inMinutes < 1) return l10n.chatsTimeNow;
    if (diff.inMinutes < 60) return l10n.chatsTimeMinutes(diff.inMinutes);
    if (diff.inHours < 24) return l10n.chatsTimeHours(diff.inHours);
    if (diff.inDays < 7) return l10n.chatsTimeDays(diff.inDays);
    return DateFormat.MMMd().format(timestamp.toLocal());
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

class _ChatsRailSkeleton extends StatelessWidget {
  const new({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final radius = context.hiveRadii.control;

    Widget row() => SizedBox(
      height: spacing.space5,
      child: Padding(
        padding: EdgeInsets.only(left: spacing.space5 + spacing.space1),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Container(
              width: spacing.space8 * 2,
              height: spacing.space2,
              decoration: BoxDecoration(
                color: colors.surface3,
                borderRadius: radius,
              ),
            ),
            SizedBox(height: spacing.spaceHalf),
            Container(
              width: spacing.space8,
              height: spacing.space1,
              decoration: BoxDecoration(
                color: colors.surface3,
                borderRadius: radius,
              ),
            ),
          ],
        ),
      ),
    );

    return Semantics(
      key: const Key('chats_rail_skeleton'),
      label: label,
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            row(),
            SizedBox(height: spacing.spaceHalf),
            row(),
            SizedBox(height: spacing.spaceHalf),
            row(),
          ],
        ),
      ),
    );
  }
}
