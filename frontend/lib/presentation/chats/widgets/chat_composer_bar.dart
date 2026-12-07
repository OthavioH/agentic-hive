import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_composer_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_settings_selectors.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Composer bar with harness/model/effort/agent selectors, staged attachment
/// chips, attachment error banner, message input, and Send/Stop button.
class ChatComposerBar extends ConsumerStatefulWidget {
  /// Creates a [ChatComposerBar].
  const new({
    required this.chatKey,
    required this.workspaceId,
    required this.harnessId,
    required this.model,
    required this.effort,
    required this.agentId,
    required this.selectorsLocked,
    required this.isTurnActive,
    required this.isSending,
    required this.isStopping,
    required this.offline,
    required this.readOnly,
    required this.onHarnessChanged,
    required this.onModelEffortChanged,
    required this.onAgentChanged,
    required this.onSend,
    required this.onStop,
    this.showSelectors = true,
    super.key,
  });

  /// Key for [chatComposerControllerProvider] (chat id or `'new'`).
  final String chatKey;

  /// Workspace id for scoping agents.
  final String? workspaceId;

  /// Selected harness id.
  final HarnessId? harnessId;

  /// Selected model id.
  final String? model;

  /// Selected effort level.
  final String? effort;

  /// Selected agent id.
  final String? agentId;

  /// Whether selectors are locked.
  final bool selectorsLocked;

  /// Whether a turn is currently running or waiting.
  final bool isTurnActive;

  /// Whether a send call is in flight.
  final bool isSending;

  /// Whether a stop call is in flight.
  final bool isStopping;

  /// Whether the backend WebSocket is disconnected.
  final bool offline;

  /// Whether the chat folder is missing (read-only).
  final bool readOnly;

  /// Whether to render the inline settings selectors above the input.
  final bool showSelectors;

  /// Called when the user selects a harness.
  final ValueChanged<HarnessId?> onHarnessChanged;

  /// Called when the user updates model or effort.
  final void Function(String? model, String? effort) onModelEffortChanged;

  /// Called when the user selects an agent.
  final ValueChanged<String?> onAgentChanged;

  /// Called with the message text when sending.
  final ValueChanged<String> onSend;

  /// Called when clicking Stop while a turn is active.
  final VoidCallback onStop;

  @override
  ConsumerState<ChatComposerBar> createState() => _ChatComposerBarState();
}

class _ChatComposerBarState extends ConsumerState<ChatComposerBar> {
  final TextEditingController _textController = TextEditingController();

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  void _submitIfReady(ChatComposerState composer) {
    if (widget.isTurnActive ||
        widget.isSending ||
        widget.offline ||
        widget.readOnly) {
      return;
    }
    final text = _textController.text;
    if (text.trim().isEmpty && composer.attachments.isEmpty) return;
    _textController.clear();
    widget.onSend(text);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final composer = ref.watch(chatComposerControllerProvider(widget.chatKey));
    final composerNotifier = ref.read(
      chatComposerControllerProvider(widget.chatKey).notifier,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (widget.showSelectors) ...<Widget>[
          ChatSettingsSelectors(
            workspaceId: widget.workspaceId,
            harnessId: widget.harnessId,
            model: widget.model,
            effort: widget.effort,
            agentId: widget.agentId,
            locked: widget.selectorsLocked,
            onHarnessChanged: widget.onHarnessChanged,
            onModelEffortChanged: widget.onModelEffortChanged,
            onAgentChanged: widget.onAgentChanged,
            keyPrefix: widget.chatKey,
          ),
          SizedBox(height: spacing.space2),
        ],
        if (composer.attachments.isNotEmpty) ...<Widget>[
          Wrap(
            spacing: spacing.space1,
            runSpacing: spacing.space1,
            children: <Widget>[
              for (var i = 0; i < composer.attachments.length; i++)
                HiveChip.removable(
                  label: composer.attachments[i].fileName,
                  removeSemanticLabel: l10n.chatRemoveAttachment(
                    composer.attachments[i].fileName,
                  ),
                  onRemoved: () => composerNotifier.removeAttachmentAt(i),
                ),
            ],
          ),
          SizedBox(height: spacing.space1),
        ],
        if (composer.attachmentError case final error?) ...<Widget>[
          HiveBanner(
            key: const Key('chat_attachment_error_banner'),
            tone: HiveFeedbackTone.danger,
            density: HiveBannerDensity.compact,
            title: error,
          ),
          SizedBox(height: spacing.space1),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            HiveIconButton(
              key: const Key('chat_attach_button'),
              icon: HiveIcons.add,
              semanticLabel: l10n.chatAttachFiles,
              disabledReason: l10n.chatAttachmentsUnavailableReason,
              // shortcut: picker/paste/drop + chat validation land in #504
              onPressed: null,
            ),
            SizedBox(width: spacing.space2),
            Expanded(
              child: Focus(
                onKeyEvent: (node, event) {
                  if (event is! KeyDownEvent) return KeyEventResult.ignored;
                  if (event.logicalKey != LogicalKeyboardKey.enter &&
                      event.logicalKey != LogicalKeyboardKey.numpadEnter) {
                    return KeyEventResult.ignored;
                  }
                  if (HardwareKeyboard.instance.isShiftPressed) {
                    return KeyEventResult.ignored;
                  }
                  if (_textController.value.composing.isValid) {
                    return KeyEventResult.ignored;
                  }
                  _submitIfReady(composer);
                  return KeyEventResult.handled;
                },
                child: HiveTextArea(
                  key: const Key('chat_composer_input'),
                  controller: _textController,
                  semanticLabel: l10n.chatComposerHint,
                  hintText: l10n.chatComposerHint,
                  enabled: !widget.readOnly,
                  minLines: 1,
                  maxLines: 4,
                ),
              ),
            ),
            SizedBox(width: spacing.space2),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _textController,
              builder: (context, value, _) {
                if (widget.isTurnActive) {
                  return HiveButton(
                    key: const Key('chat_stop_button'),
                    label: widget.isStopping
                        ? l10n.chatStopping
                        : l10n.chatStop,
                    variant: HiveButtonVariant.secondary,
                    loading: widget.isStopping,
                    onPressed: widget.isStopping ? null : widget.onStop,
                  );
                }
                final hasContent =
                    value.text.trim().isNotEmpty ||
                    composer.attachments.isNotEmpty;
                final canSend =
                    hasContent &&
                    !widget.isSending &&
                    !widget.offline &&
                    !widget.readOnly;
                return HiveButton(
                  key: const Key('chat_send_button'),
                  label: widget.isSending ? l10n.chatSending : l10n.chatSend,
                  loading: widget.isSending,
                  onPressed: canSend ? () => _submitIfReady(composer) : null,
                );
              },
            ),
          ],
        ),
      ],
    );
  }
}
