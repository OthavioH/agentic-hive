import 'package:agentic_hive_frontend/domain/chats/chat_attachment_drafts.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/new_chat_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_composer_bar.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_workspace_menu.dart';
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

  /// Current new-chat draft configuration, or `null` while defaults load.
  final NewChatDraft? draft;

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
              if (draft?.startError case final failure?) ...<Widget>[
                SizedBox(height: spacing.space3),
                HiveBanner(
                  tone: HiveFeedbackTone.danger,
                  title: failure.message,
                ),
              ],
              SizedBox(height: spacing.space4),
              ChatComposerBar(
                chatKey: 'new',
                workspaceId: draft?.workspaceId,
                worktreeId:
                    draft?.targetKind == NewChatTargetKind.existingWorktree
                    ? draft?.worktreeId
                    : null,
                harnessId: draft?.harnessId,
                model: draft?.model,
                effort: draft?.effort,
                agentId: draft?.agentId,
                fullPermissions: draft?.fullPermissions ?? false,
                locked: draft?.isStarting ?? false,
                enabled: draft != null,
                isTurnActive: false,
                isSending: draft?.isStarting ?? false,
                isStopping: false,
                offline: offline,
                readOnly: false,
                hintText: l10n.chatComposerNewChatHint,
                workspaceRow: ChatWorkspaceMenu(draft: draft),
                onNewChat: () {},
                onHarnessChanged: notifier.setHarnessId,
                onModelEffortChanged: notifier.setModelAndEffort,
                onAgentChanged: notifier.setAgentId,
                onFullPermissionsChanged: notifier.setFullPermissions,
                onSend: (text, attachments) async {
                  onStart(text, attachments);
                  return true;
                },
                onStop: () {},
              ),
            ],
          ),
        ),
      ),
    );
  }
}
