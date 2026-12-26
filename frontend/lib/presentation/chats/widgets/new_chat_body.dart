import 'dart:async';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_attachment_drafts.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/new_chat_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/new_chat_welcome.dart';
import 'package:agentic_hive_frontend/routes/app_routes.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Body of the chat screen before the chat exists.
class NewChatBody extends ConsumerWidget {
  /// Creates a [NewChatBody].
  const new({required this.offline, super.key});

  /// Whether the backend WebSocket is disconnected.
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
