import 'dart:async';

import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_attachment_drafts.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/new_chat_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_composer_bar.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_settings_selectors.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/new_worktree_dialog.dart';
import 'package:agentic_hive_frontend/presentation/workspace/controllers/workspace_registry_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Empty-state welcome screen for `/chats/new`.
class NewChatWelcome extends ConsumerWidget {
  /// Creates a [NewChatWelcome].
  const new({
    required this.draft,
    required this.offline,
    required this.onStart,
    super.key,
  });

  /// Current new-chat draft configuration.
  final NewChatDraft draft;

  /// Whether the backend WebSocket is disconnected.
  final bool offline;

  /// Called when the user submits the first message.
  final void Function(String text, List<ChatAttachmentDraft> attachments)
  onStart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final colors = context.hiveColors;
    final notifier = ref.read(newChatControllerProvider.notifier);

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(spacing.space4),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: spacing.space8 * 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Center(
                child: Column(
                  children: <Widget>[
                    HiveHexMark(
                      semanticLabel: l10n.appTitle,
                      size: spacing.space8,
                    ),
                    SizedBox(height: spacing.space3),
                    Semantics(
                      header: true,
                      child: Text(
                        l10n.chatWelcomeTitle,
                        style: typography.display,
                        textAlign: TextAlign.center,
                      ),
                    ),
                    SizedBox(height: spacing.space1),
                    Text(
                      l10n.chatWelcomeSubtitle,
                      style: typography.body.copyWith(
                        color: colors.onSurfaceMuted,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
              SizedBox(height: spacing.space4),
              ChatTargetSelector(draft: draft),
              SizedBox(height: spacing.space3),
              ChatSettingsSelectors(
                workspaceId: draft.workspaceId,
                harnessId: draft.harnessId,
                model: draft.model,
                effort: draft.effort,
                agentId: draft.agentId,
                locked: draft.isStarting,
                onHarnessChanged: notifier.setHarnessId,
                onModelEffortChanged: notifier.setModelAndEffort,
                onAgentChanged: notifier.setAgentId,
                keyPrefix: 'new_chat',
              ),
              SizedBox(height: spacing.space2),
              HiveSwitch(
                key: const Key('new_chat_full_permissions'),
                value: draft.fullPermissions,
                label: l10n.chatFullPermissions,
                onChanged: draft.isStarting
                    ? null
                    : notifier.setFullPermissions,
              ),
              if (draft.startError case final failure?) ...<Widget>[
                SizedBox(height: spacing.space2),
                HiveBanner(
                  tone: HiveFeedbackTone.danger,
                  title: failure.message,
                ),
              ],
              SizedBox(height: spacing.space3),
              ChatComposerBar(
                chatKey: 'new',
                workspaceId: draft.workspaceId,
                harnessId: draft.harnessId,
                model: draft.model,
                effort: draft.effort,
                agentId: draft.agentId,
                selectorsLocked: draft.isStarting,
                isTurnActive: false,
                isSending: draft.isStarting,
                isStopping: false,
                offline: offline,
                readOnly: false,
                showSelectors: false,
                onHarnessChanged: notifier.setHarnessId,
                onModelEffortChanged: notifier.setModelAndEffort,
                onAgentChanged: notifier.setAgentId,
                onSend: onStart,
                onStop: () {},
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Workspace and run-target selector row on [NewChatWelcome].
class ChatTargetSelector extends ConsumerStatefulWidget {
  /// Creates a [ChatTargetSelector].
  const new({required this.draft, super.key});

  /// Current new-chat draft.
  final NewChatDraft draft;

  @override
  ConsumerState<ChatTargetSelector> createState() => _ChatTargetSelectorState();
}

class _ChatTargetSelectorState extends ConsumerState<ChatTargetSelector> {
  List<Worktree> _worktrees = const <Worktree>[];
  String? _loadedForWorkspaceId;

  @override
  void initState() {
    super.initState();
    unawaited(_loadWorktreesIfNeeded());
  }

  @override
  void didUpdateWidget(ChatTargetSelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.draft.workspaceId != widget.draft.workspaceId) {
      unawaited(_loadWorktreesIfNeeded());
    }
  }

  Future<void> _loadWorktreesIfNeeded() async {
    final wsId = widget.draft.workspaceId;
    if (wsId == null) {
      if (mounted) {
        setState(() {
          _loadedForWorkspaceId = null;
          _worktrees = const <Worktree>[];
        });
      }
      return;
    }
    if (_loadedForWorkspaceId == wsId) return;
    _loadedForWorkspaceId = wsId;
    final result = await ref.read(listWorktreesProvider)(wsId);
    if (!mounted || widget.draft.workspaceId != wsId) return;
    if (result case Success<List<Worktree>>(:final value)) {
      setState(() => _worktrees = value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final workspaces =
        ref
            .watch(workspaceRegistryControllerProvider)
            .asData
            ?.value
            .workspaces ??
        const <Workspace>[];
    final notifier = ref.read(newChatControllerProvider.notifier);
    final wsId = widget.draft.workspaceId;

    return Wrap(
      spacing: spacing.space2,
      runSpacing: spacing.space2,
      children: <Widget>[
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: spacing.space8 * 8),
          child: HiveSelect<String?>(
            key: const Key('new_chat_workspace_select'),
            label: l10n.chatWorkspaceLabel,
            semanticLabel: l10n.chatWorkspaceLabel,
            value: wsId,
            options: <HiveSelectOption<String?>>[
              HiveSelectOption<String?>(
                value: null,
                label: l10n.chatTargetScratch,
              ),
              for (final ws in workspaces)
                HiveSelectOption<String?>(value: ws.id, label: ws.name),
            ],
            onChanged: widget.draft.isStarting
                ? null
                : (value) => unawaited(notifier.setWorkspace(value)),
          ),
        ),
        if (wsId != null)
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: spacing.space8 * 8),
            child: HiveSelect<NewChatTargetKind>(
              key: const Key('new_chat_target_select'),
              label: l10n.chatTargetLabel,
              semanticLabel: l10n.chatTargetLabel,
              value: widget.draft.targetKind == NewChatTargetKind.scratch
                  ? NewChatTargetKind.primary
                  : widget.draft.targetKind,
              options: <HiveSelectOption<NewChatTargetKind>>[
                HiveSelectOption<NewChatTargetKind>(
                  value: NewChatTargetKind.primary,
                  label: l10n.chatTargetPrimary,
                ),
                HiveSelectOption<NewChatTargetKind>(
                  value: NewChatTargetKind.existingWorktree,
                  label: l10n.chatTargetExistingWorktree,
                ),
                HiveSelectOption<NewChatTargetKind>(
                  value: NewChatTargetKind.newWorktree,
                  label: l10n.chatTargetNewWorktree,
                ),
              ],
              onChanged: widget.draft.isStarting
                  ? null
                  : (kind) => unawaited(_handleTargetChanged(context, kind)),
            ),
          ),
        if (wsId != null &&
            widget.draft.targetKind == NewChatTargetKind.existingWorktree)
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: spacing.space8 * 8),
            child: HiveSelect<String?>(
              key: const Key('new_chat_worktree_select'),
              label: l10n.chatWorktreeLabel,
              semanticLabel: l10n.chatWorktreeLabel,
              value: widget.draft.worktreeId,
              options: <HiveSelectOption<String?>>[
                for (final wt in _worktrees)
                  HiveSelectOption<String?>(value: wt.id, label: wt.name),
              ],
              onChanged: widget.draft.isStarting || _worktrees.isEmpty
                  ? null
                  : notifier.setWorktreeId,
            ),
          ),
      ],
    );
  }

  Future<void> _handleTargetChanged(
    BuildContext context,
    NewChatTargetKind kind,
  ) async {
    final notifier = ref.read(newChatControllerProvider.notifier);
    if (kind == NewChatTargetKind.newWorktree) {
      final branch = await showNewWorktreeDialog(context);
      if (branch == null) return;
      notifier.setNewWorktreeBranch(branch.isEmpty ? null : branch);
      return;
    }
    notifier.setTargetKind(kind);
    if (kind == NewChatTargetKind.existingWorktree &&
        widget.draft.worktreeId == null &&
        _worktrees.isNotEmpty) {
      notifier.setWorktreeId(_worktrees.first.id);
    }
  }
}
