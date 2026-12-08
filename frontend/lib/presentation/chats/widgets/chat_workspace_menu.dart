import 'dart:async';

import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_options_provider.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/new_chat_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/new_worktree_dialog.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/workspace_registry_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Composer toolbar chip and popover menu for Workspace and Target selection,
/// or a read-only workspace chip for active chats.
class ChatWorkspaceMenu extends ConsumerStatefulWidget {
  /// Creates an interactive [ChatWorkspaceMenu] for New Chat.
  const new({required this.draft, super.key})
    : readOnly = false,
      workspaceName = null,
      rootPath = null;

  /// Creates a non-interactive read-only workspace chip for an active chat.
  const new readOnly({this.workspaceName, this.rootPath, super.key})
    : draft = null,
      readOnly = true;

  /// Current new-chat draft, or `null` while loading or in [readOnly] mode.
  final NewChatDraft? draft;

  /// Whether the chip is read-only with no menu.
  final bool readOnly;

  /// Workspace name shown in [readOnly] mode (`null` renders Global).
  final String? workspaceName;

  /// Workspace root path used in [readOnly] mode.
  final String? rootPath;

  @override
  ConsumerState<ChatWorkspaceMenu> createState() => _ChatWorkspaceMenuState();
}

class _ChatWorkspaceMenuState extends ConsumerState<ChatWorkspaceMenu> {
  final MenuController _menuController = MenuController();

  void _announce(AppLocalizations l10n, String setting, String value) {
    unawaited(
      SemanticsService.sendAnnouncement(
        View.of(context),
        l10n.chatSettingChanged(setting, value),
        Directionality.of(context),
      ),
    );
  }

  Future<void> _pickNewWorktree(
    NewChatController notifier,
    AppLocalizations l10n,
  ) async {
    _menuController.close();
    final branch = await showNewWorktreeDialog(context);
    if (branch == null || !mounted) return;
    _announce(context.mounted ? l10n : l10n, l10n.chatTargetSection, branch);
    notifier.setNewWorktreeBranch(branch.isEmpty ? null : branch);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    if (widget.readOnly) {
      final label = widget.workspaceName ?? l10n.chatWorkspaceGlobal;
      return HiveToolChip(
        key: const Key('chat_workspace_chip'),
        icon: widget.workspaceName == null
            ? HiveIcons.global
            : HiveIcons.folder,
        label: label,
        semanticLabel: l10n.chatWorkspaceReadOnly,
        tooltip: l10n.chatWorkspaceReadOnly,
      );
    }

    final workspaces =
        ref
            .watch(workspaceRegistryControllerProvider)
            .asData
            ?.value
            .workspaces ??
        const <Workspace>[];
    final draft = widget.draft;
    final wsId = draft?.workspaceId;
    Workspace? currentWorkspace;
    if (wsId != null) {
      for (final ws in workspaces) {
        if (ws.id == wsId) {
          currentWorkspace = ws;
          break;
        }
      }
    }

    final label = currentWorkspace?.name ?? l10n.chatWorkspaceGlobal;
    final tooltip = currentWorkspace != null
        ? '${currentWorkspace.name}\n${currentWorkspace.rootPath}'
        : l10n.chatWorkspaceNoRepository;
    final enabled = draft != null && !draft.isStarting;
    final notifier = ref.read(newChatControllerProvider.notifier);

    final worktrees = wsId == null
        ? const <Worktree>[]
        : ref.watch(chatWorktreesProvider(wsId)).asData?.value ??
              const <Worktree>[];

    return HiveMenuPanel(
      controller: _menuController,
      builder: (context, open, toggle, focusNode) => HiveToolChip(
        key: const Key('chat_workspace_chip'),
        icon: wsId == null ? HiveIcons.global : HiveIcons.folder,
        label: label,
        semanticLabel: l10n.chatWorkspaceSection,
        tooltip: tooltip,
        open: open,
        focusNode: focusNode,
        onPressed: enabled ? toggle : null,
      ),
      children: <Widget>[
        HiveMenuSectionHeader(l10n.chatWorkspaceSection),
        HiveMenuItem(
          label: l10n.chatWorkspaceGlobal,
          value: l10n.chatWorkspaceNoRepository,
          selected: wsId == null,
          closeOnActivate: false,
          onPressed: () {
            _announce(
              l10n,
              l10n.chatWorkspaceSection,
              l10n.chatWorkspaceGlobal,
            );
            unawaited(notifier.setWorkspace(null));
          },
        ),
        for (final ws in workspaces)
          HiveMenuItem(
            label: ws.name,
            selected: wsId == ws.id,
            closeOnActivate: false,
            onPressed: () {
              _announce(l10n, l10n.chatWorkspaceSection, ws.name);
              unawaited(notifier.setWorkspace(ws.id));
            },
          ),
        if (wsId != null && draft != null) ...<Widget>[
          HiveMenuSectionHeader(l10n.chatTargetSection),
          HiveMenuItem(
            label: l10n.chatTargetPrimary,
            selected: draft.targetKind == NewChatTargetKind.primary,
            onPressed: () {
              _announce(l10n, l10n.chatTargetSection, l10n.chatTargetPrimary);
              notifier.setTargetKind(NewChatTargetKind.primary);
            },
          ),
          HiveMenuSubmenu<String>(
            label: l10n.chatTargetExistingWorktree,
            value: worktrees.isEmpty
                ? l10n.chatWorktreesNoneAvailable
                : l10n.chatWorktreesAvailable(worktrees.length),
            disabledReason: worktrees.isEmpty
                ? l10n.chatWorktreesNoneAvailable
                : null,
            selected: draft.targetKind == NewChatTargetKind.existingWorktree
                ? draft.worktreeId
                : null,
            options: <HiveSelectOption<String>>[
              for (final wt in worktrees)
                HiveSelectOption<String>(
                  value: wt.id,
                  label: wt.branch ?? wt.path,
                ),
            ],
            onSelected: worktrees.isEmpty
                ? null
                : (wtId) {
                    _announce(l10n, l10n.chatTargetSection, wtId);
                    notifier.setWorktreeId(wtId);
                  },
          ),
          HiveMenuItem(
            label: l10n.chatTargetNewWorktree,
            selected: draft.targetKind == NewChatTargetKind.newWorktree,
            onPressed: () => unawaited(_pickNewWorktree(notifier, l10n)),
          ),
        ],
      ],
    );
  }
}
