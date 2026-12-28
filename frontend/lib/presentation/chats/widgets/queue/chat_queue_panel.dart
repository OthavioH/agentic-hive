import 'dart:async';

import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/active_chat_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/queue/chat_queued_message_editor.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The queued messages of an open chat, shown above its composer. Takes no
/// space while there are none.
class ChatQueuePanel extends ConsumerStatefulWidget {
  /// Creates a [ChatQueuePanel].
  const new({
    required this.chatId,
    required this.queue,
    required this.maxHeight,
    required this.offline,
    required this.readOnly,
    this.canSteer = false,
    super.key,
  });

  /// Identifier of the open chat.
  final String chatId;

  /// The queue to show.
  final ChatQueue queue;

  /// Height at which the panel starts to scroll.
  final double maxHeight;

  /// Whether the backend is disconnected, so nothing can change.
  final bool offline;

  /// Whether the chat folder is missing, so the queue cannot resume.
  final bool readOnly;

  /// Whether a queued message can be turned into a steer of the running turn.
  final bool canSteer;

  @override
  ConsumerState<ChatQueuePanel> createState() => _ChatQueuePanelState();
}

class _ChatQueuePanelState extends ConsumerState<ChatQueuePanel> {
  final FocusNode _editFocus = FocusNode();

  /// The message being edited, as it was when editing started.
  ChatQueuedMessage? _editing;

  /// The message whose edit button takes the focus after editing.
  String? _lastEditedId;

  ActiveChatController get _controller =>
      ref.read(activeChatControllerProvider(widget.chatId).notifier);

  @override
  void dispose() {
    _editFocus.dispose();
    super.dispose();
  }

  void _edit(ChatQueuedMessage message) => setState(() {
    _editing = message;
    _lastEditedId = message.id;
  });

  void _closeEditor() {
    setState(() => _editing = null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editFocus.context != null) _editFocus.requestFocus();
    });
  }

  Future<void> _save(
    ChatQueuedMessage message,
    String text, {
    required bool gone,
  }) async {
    final saved = gone
        ? await _controller.queueMessage(text)
        : await _controller.editQueuedMessage(message.id, text);
    if (saved && mounted && _editing?.id == message.id) _closeEditor();
  }

  Future<void> _move(ChatQueuedMessage message, int position, int delta) async {
    final moved = await _controller.moveQueuedMessage(message.id, delta);
    if (!moved || !mounted) return;
    await SemanticsService.sendAnnouncement(
      View.of(context),
      AppLocalizations.of(context)!
          .chatQueueMoved(position + delta, widget.queue.messages.length),
      Directionality.of(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    final messages = widget.queue.messages;
    final editing = _editing;
    if (messages.isEmpty && editing == null) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context)!;
    final gone = editing != null && !messages.any((m) => m.id == editing.id);
    final paused = messages.isEmpty ? null : widget.queue.pauseReason;
    return Padding(
      padding: EdgeInsets.only(top: context.hiveSpacing.space2),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: widget.maxHeight),
        child: HiveMessageQueue(
          title: l10n.chatQueueTitle(messages.length),
          notice: switch (paused) {
            null => null,
            ChatQueuePauseReason.stopped => l10n.chatQueuePausedStopped,
            ChatQueuePauseReason.failed => l10n.chatQueuePausedFailed,
            ChatQueuePauseReason.interrupted => l10n.chatQueuePausedInterrupted,
            ChatQueuePauseReason.notStarted => l10n.chatQueuePausedNotStarted,
          },
          action: paused == null
              ? null
              : HiveButton(
                  label: l10n.chatQueueResume,
                  icon: HiveIcons.play,
                  variant: HiveButtonVariant.secondary,
                  size: HiveButtonSize.small,
                  onPressed: widget.offline || widget.readOnly
                      ? null
                      : () => unawaited(_controller.resumeQueue()),
                ),
          children: <Widget>[
            if (gone) _editor(editing, gone: true),
            for (final (index, message) in messages.indexed)
              if (message.id == editing?.id)
                _editor(editing!, gone: false)
              else
                _row(l10n, message, index + 1),
          ],
        ),
      ),
    );
  }

  Widget _editor(ChatQueuedMessage message, {required bool gone}) =>
      ChatQueuedMessageEditor(
        key: ValueKey<String>('edit-${message.id}'),
        initialText: message.text,
        allowEmpty: message.attachments.isNotEmpty,
        gone: gone,
        enabled: !widget.offline,
        onSave: (text) => _save(message, text, gone: gone),
        onCancel: _closeEditor,
      );

  Widget _row(AppLocalizations l10n, ChatQueuedMessage message, int position) {
    final files = message.attachments.map((a) => a.fileName).join(', ');
    final hasText = message.text.trim().isNotEmpty;
    final enabled = !widget.offline;
    return HiveQueuedMessage(
      key: ValueKey<String>(message.id),
      position: position,
      text: hasText ? message.text.trim() : files,
      attachments: hasText && files.isNotEmpty ? files : null,
      labels: HiveQueuedMessageLabels(
        steer: widget.canSteer ? l10n.chatQueueSteer(position) : null,
        edit: l10n.chatQueueEdit(position),
        moveUp: l10n.chatQueueMoveUp(position),
        moveDown: l10n.chatQueueMoveDown(position),
        remove: l10n.chatQueueRemove(position),
      ),
      editFocusNode: message.id == _lastEditedId ? _editFocus : null,
      onSteer: enabled && widget.canSteer
          ? () => unawaited(_controller.steerQueuedMessage(message.id))
          : null,
      onEdit: enabled && _editing == null ? () => _edit(message) : null,
      onMoveUp: enabled && position > 1
          ? () => unawaited(_move(message, position, -1))
          : null,
      onMoveDown: enabled && position < widget.queue.messages.length
          ? () => unawaited(_move(message, position, 1))
          : null,
      onRemove: enabled
          ? () => unawaited(_controller.removeQueuedMessage(message.id))
          : null,
    );
  }
}
