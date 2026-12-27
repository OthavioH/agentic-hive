import 'dart:async';

import 'package:agentic_hive_frontend/domain/chats/chat_attachment_drafts.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_composer_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_options_provider.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_model_settings_menu.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_agent_menu.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_attach_button.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_attachment_cards.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_attachment_error_banner.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_attachment_input.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_composer_action.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_effort_menu.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_model_catalog_view.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Unified chat composer built on [HiveChatComposer] with attachment cards,
/// attachment error banner, toolbar menus, keyboard shortcuts, and Send/Stop.
class ChatComposerBar extends ConsumerStatefulWidget {
  /// Creates a [ChatComposerBar].
  const new({
    required this.chatKey,
    required this.workspaceId,
    required this.harnessId,
    required this.model,
    required this.effort,
    required this.agentId,
    required this.fullPermissions,
    required this.locked,
    required this.isTurnActive,
    required this.isSending,
    required this.isStopping,
    required this.offline,
    required this.readOnly,
    required this.hintText,
    required this.onHarnessChanged,
    required this.onModelEffortChanged,
    required this.onAgentChanged,
    required this.onFullPermissionsChanged,
    required this.onSend,
    required this.onStop,
    this.workspaceRow,
    this.enabled = true,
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

  /// Whether full permissions are enabled.
  final bool fullPermissions;

  /// Whether a turn is running or a send is in flight.
  final bool locked;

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

  /// Placeholder text shown in the composer input.
  final String hintText;

  /// Optional borderless workspace row rendered below the composer card.
  final Widget? workspaceRow;

  /// Whether the composer and toolbar controls are enabled.
  final bool enabled;

  /// Called when the user selects a harness.
  final ValueChanged<HarnessId?> onHarnessChanged;

  /// Called when the user updates model or effort.
  final void Function(String? model, String? effort) onModelEffortChanged;

  /// Called when the user selects an agent.
  final ValueChanged<String?> onAgentChanged;

  /// Called when the user toggles full permissions.
  final ValueChanged<bool> onFullPermissionsChanged;

  /// Called with the message text and staged attachments when sending.
  final void Function(String text, List<ChatAttachmentDraft> attachments)
  onSend;

  /// Called when clicking Stop while a turn is active.
  final VoidCallback onStop;

  @override
  ConsumerState<ChatComposerBar> createState() => _ChatComposerBarState();
}

class _ChatComposerBarState extends ConsumerState<ChatComposerBar>
    with ChatAttachmentInput {
  final TextEditingController _textController = TextEditingController();

  @override
  late final FocusNode inputFocusNode = FocusNode(
    onKeyEvent: _handleInputKeyEvent,
  );

  @override
  void dispose() {
    _textController.dispose();
    inputFocusNode.dispose();
    super.dispose();
  }

  KeyEventResult _handleInputKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    final isPaste =
        event.logicalKey == LogicalKeyboardKey.keyV &&
        (HardwareKeyboard.instance.isControlPressed ||
            HardwareKeyboard.instance.isMetaPressed);
    if (isPaste) {
      unawaited(paste());
      return KeyEventResult.handled;
    }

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

    final composer = ref.read(chatComposerControllerProvider(widget.chatKey));
    final composerNotifier = ref.read(
      chatComposerControllerProvider(widget.chatKey).notifier,
    );
    _submitIfReady(composer, composerNotifier);
    return KeyEventResult.handled;
  }

  void _submitIfReady(
    ChatComposerState composer,
    ChatComposerController composerNotifier,
  ) {
    if (!widget.enabled ||
        widget.isTurnActive ||
        widget.isSending ||
        widget.offline ||
        widget.readOnly) {
      return;
    }
    final text = _textController.text;
    if (text.trim().isEmpty && composer.attachments.isEmpty) return;
    final attachments = List<ChatAttachmentDraft>.of(composer.attachments);
    _textController.clear();
    composerNotifier.clear();
    widget.onSend(text, attachments);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final composer = ref.watch(chatComposerControllerProvider(widget.chatKey));
    final composerNotifier = ref.read(
      chatComposerControllerProvider(widget.chatKey).notifier,
    );

    final options = ref
        .watch(chatOptionsProvider(workspaceId: widget.workspaceId))
        .asData
        ?.value;
    final harnessId = widget.harnessId;
    final effortMenu = harnessId == null
        ? null
        : chatEffortMenu(
            context,
            ref,
            catalogView: ChatModelCatalogView.watch(ref, l10n, harnessId),
            model: widget.model,
            effort: widget.effort,
            locked: widget.locked,
            enabled: widget.enabled,
            onChanged: widget.onModelEffortChanged,
          );

    final toolbar = <Widget>[
      ChatAttachButton(
        onPressed:
            !widget.enabled ||
                widget.readOnly ||
                widget.offline ||
                widget.isSending
            ? null
            : () => unawaited(pickFiles()),
      ),
      ChatModelSettingsMenu(
        workspaceId: widget.workspaceId,
        harnessId: harnessId,
        model: widget.model,
        effort: widget.effort,
        fullPermissions: widget.fullPermissions,
        locked: widget.locked,
        enabled: widget.enabled,
        onHarnessChanged: widget.onHarnessChanged,
        onModelEffortChanged: widget.onModelEffortChanged,
        onFullPermissionsChanged: widget.onFullPermissionsChanged,
      ),
      if (effortMenu != null) HiveToolbarCollapsible(child: effortMenu),
      HiveToolbarCollapsible(
        child: chatAgentMenu(
          context,
          agents: options?.agents ?? const <AgentSummary>[],
          agentId: widget.agentId,
          locked: widget.locked,
          enabled: widget.enabled,
          onChanged: widget.onAgentChanged,
        ),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (composer.attachmentError case final error?) ...<Widget>[
          ChatAttachmentErrorBanner(error),
          SizedBox(height: spacing.space1),
        ],
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _textController,
          builder: (context, value, _) {
            final action = chatComposerAction(
              l10n,
              isTurnActive: widget.isTurnActive,
              isSending: widget.isSending,
              isStopping: widget.isStopping,
              offline: widget.offline,
              readOnly: widget.readOnly,
              canSend:
                  widget.enabled &&
                  (value.text.trim().isNotEmpty ||
                      composer.attachments.isNotEmpty),
              onSend: () => _submitIfReady(composer, composerNotifier),
              onStop: widget.onStop,
            );

            return KeyedSubtree(
              key: const Key('chat_composer_input'),
              child: HiveChatComposer(
                controller: _textController,
                focusNode: inputFocusNode,
                semanticLabel: widget.hintText,
                hintText: widget.hintText,
                enabled: widget.enabled && !widget.readOnly,
                attachments: chatAttachmentCards(
                  l10n,
                  composer.attachments,
                  onRemoveAt: composerNotifier.removeAttachmentAt,
                ),
                toolbar: toolbar,
                footer: widget.workspaceRow,
                action: action,
              ),
            );
          },
        ),
      ],
    );
  }
}
