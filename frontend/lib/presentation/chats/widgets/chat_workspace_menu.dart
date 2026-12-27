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
import 'package:path/path.dart' as p;

/// Borderless workspace row below the chat composer: interactive popover menu
/// for New Chat, or a read-only workspace, branch, and path row once the chat
/// has started.
class ChatWorkspaceMenu extends ConsumerStatefulWidget {
  /// Creates an interactive [ChatWorkspaceMenu] for New Chat.
  const new({required this.draft, super.key})
    : readOnly = false,
      workspaceId = null,
      workspaceName = null,
      isGit = false,
      targetKind = ChatTargetKind.primaryCheckout,
      worktreeId = null,
      targetPath = null;

  /// Creates a non-interactive read-only workspace row for an active chat.
  const new readOnly({
    this.workspaceId,
    this.workspaceName,
    this.isGit = false,
    this.targetKind = ChatTargetKind.primaryCheckout,
    this.worktreeId,
    this.targetPath,
    super.key,
  }) : draft = null,
       readOnly = true;

  /// Current new-chat draft, or `null` while loading or in [readOnly] mode.
  final NewChatDraft? draft;

  /// Whether the row is read-only with no menu.
  final bool readOnly;

  /// Workspace id used in [readOnly] mode to track live branch changes.
  final String? workspaceId;

  /// Workspace name shown in [readOnly] mode (`null` falls back to folder
  /// name when [workspaceId] is set, or Global when unset).
  final String? workspaceName;

  /// Whether the active chat's workspace is a git repository.
  final bool isGit;

  /// Target kind of the active chat in [readOnly] mode.
  final ChatTargetKind targetKind;

  /// Worktree id of the active chat when [targetKind] is
  /// [ChatTargetKind.worktree].
  final String? worktreeId;

  /// Folder path of the active chat shown on the right in [readOnly] mode.
  final String? targetPath;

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
    _announce(
      l10n,
      l10n.chatTargetSection,
      branch.isEmpty ? l10n.chatWorktreeNewBranch : branch,
    );
    notifier.setNewWorktreeBranch(branch.isEmpty ? null : branch);
  }

  Worktree? _primaryWorktree(List<Worktree> worktrees) {
    for (final wt in worktrees) {
      if (wt.isPrimary) return wt;
    }
    return null;
  }

  Worktree? _worktreeById(List<Worktree> worktrees, String? id) {
    if (id == null) return null;
    for (final wt in worktrees) {
      if (wt.id == id) return wt;
    }
    return null;
  }

  Widget _buildReadOnly(BuildContext context, AppLocalizations l10n) {
    final isScratch =
        widget.workspaceId == null ||
        widget.targetKind == ChatTargetKind.scratch;
    final wsId = widget.workspaceId;
    final worktrees = !isScratch && widget.isGit && wsId != null
        ? ref.watch(chatWorktreesProvider(wsId)).asData?.value ??
              const <Worktree>[]
        : const <Worktree>[];

    final String? branch;
    if (!isScratch && widget.isGit) {
      final matched = widget.targetKind == ChatTargetKind.worktree
          ? _worktreeById(worktrees, widget.worktreeId)
          : _primaryWorktree(worktrees);
      branch = matched?.branch;
    } else {
      branch = null;
    }

    final targetPath = widget.targetPath;
    final workspaceLabel = isScratch
        ? l10n.chatWorkspaceGlobal
        : widget.workspaceName ??
              (targetPath != null && targetPath.isNotEmpty
                  ? p.basename(targetPath)
                  : l10n.chatWorkspaceGlobal);
    final displayedPath = targetPath != null && targetPath.isNotEmpty
        ? targetPath
        : (isScratch ? l10n.chatWorkspaceNoRepository : null);

    return HiveWorkspaceRow(
      leading: HiveWorkspaceButton(
        key: const Key('chat_workspace_chip'),
        workspaceIcon: isScratch ? HiveIcons.global : HiveIcons.folder,
        workspaceName: workspaceLabel,
        branch: branch,
        semanticLabel: l10n.chatWorkspaceReadOnly,
        tooltip: l10n.chatWorkspaceReadOnly,
      ),
      path: displayedPath,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (widget.readOnly) return _buildReadOnly(context, l10n);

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

    final isGit = currentWorkspace?.isGit ?? false;
    final worktrees = wsId != null && isGit
        ? ref.watch(chatWorktreesProvider(wsId)).asData?.value ??
              const <Worktree>[]
        : const <Worktree>[];
    final primary = _primaryWorktree(worktrees);

    final label = currentWorkspace?.name ?? l10n.chatWorkspaceGlobal;
    final String? branch;
    final String? branchDetail;
    final String? displayedPath;

    if (currentWorkspace == null || draft == null) {
      branch = null;
      branchDetail = null;
      displayedPath = l10n.chatWorkspaceNoRepository;
    } else if (!isGit) {
      branch = null;
      branchDetail = null;
      displayedPath = currentWorkspace.rootPath;
    } else {
      switch (draft.targetKind) {
        case NewChatTargetKind.scratch:
          branch = null;
          branchDetail = null;
          displayedPath = l10n.chatWorkspaceNoRepository;
        case NewChatTargetKind.primary:
          branch = primary?.branch;
          branchDetail = null;
          displayedPath = primary?.path ?? currentWorkspace.rootPath;
        case NewChatTargetKind.existingWorktree:
          final selected = _worktreeById(worktrees, draft.worktreeId);
          branch = selected?.branch;
          branchDetail = null;
          displayedPath = selected?.path ?? currentWorkspace.rootPath;
        case NewChatTargetKind.newWorktree:
          final custom = draft.newWorktreeBranch?.trim();
          branch = (custom != null && custom.isNotEmpty)
              ? custom
              : l10n.chatWorktreeNewBranch;
          final base = primary?.branch;
          branchDetail = base != null && base.isNotEmpty
              ? l10n.chatBranchFromBase(base)
              : null;
          displayedPath = currentWorkspace.rootPath;
      }
    }

    final tooltip = currentWorkspace != null
        ? '${currentWorkspace.name}\n$displayedPath'
        : l10n.chatWorkspaceNoRepository;
    final enabled = draft != null && !draft.isStarting;
    final notifier = ref.read(newChatControllerProvider.notifier);

    return HiveWorkspaceRow(
      path: displayedPath,
      leading: HiveMenuPanel(
        controller: _menuController,
        builder: (context, open, toggle, focusNode) => HiveWorkspaceButton(
          key: const Key('chat_workspace_chip'),
          workspaceIcon: wsId == null ? HiveIcons.global : HiveIcons.folder,
          workspaceName: label,
          branch: branch,
          branchDetail: branchDetail,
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
          if (wsId != null && draft != null && isGit) ...<Widget>[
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
      ),
    );
  }
}
