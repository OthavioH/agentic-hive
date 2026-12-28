import 'package:agentic_hive_frontend/core/backend/backend_connection.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/active_chat_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_composer_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/active_chat_body.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/new_chat_body.dart';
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
    // A new connection missed events, and a restarted backend interrupts turns
    // and pauses their queues.
    ref.listen(backendConnectionProvider.select((conn) => conn.sessionOrNull), (
      _,
      session,
    ) {
      final id = chatId;
      if (session == null || id == null) return;
      ref.invalidate(activeChatControllerProvider(id));
    });

    final Widget body = chatId == null
        ? NewChatBody(offline: offline)
        : ActiveChatBody(chatId: chatId!, offline: offline);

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
