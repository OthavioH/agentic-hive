import 'dart:async';

import 'package:agentic_hive_frontend/core/attachments/attachment_input_source.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_attachment_drafts.dart';
import 'package:agentic_hive_frontend/domain/runs/run_attachment_drafts.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_composer_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_model_settings_menu.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Unified chat composer built on [HiveChatComposer] with attachment chips,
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
    this.workspaceChip,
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

  /// Optional workspace chip shown in the toolbar (New Chat or read-only).
  final Widget? workspaceChip;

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

class _ChatComposerBarState extends ConsumerState<ChatComposerBar> {
  final TextEditingController _textController = TextEditingController();
  late final FocusNode _inputFocusNode = FocusNode(
    onKeyEvent: _handleInputKeyEvent,
  );
  StreamSubscription<AttachmentDropEvent>? _dropSub;
  int _pastedCount = 0;

  @override
  void initState() {
    super.initState();
    _dropSub = ref
        .read(attachmentInputSourceProvider)
        .drops
        .listen(_onDropEvent);
  }

  @override
  void dispose() {
    unawaited(_dropSub?.cancel());
    _textController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  KeyEventResult _handleInputKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    final isPaste =
        event.logicalKey == LogicalKeyboardKey.keyV &&
        (HardwareKeyboard.instance.isControlPressed ||
            HardwareKeyboard.instance.isMetaPressed);
    if (isPaste) {
      unawaited(_paste());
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

  void _onDropEvent(AttachmentDropEvent event) {
    if (!mounted || widget.readOnly || !widget.enabled) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    final notifier = ref.read(
      chatComposerControllerProvider(widget.chatKey).notifier,
    );
    switch (event) {
      case AttachmentDragEntered():
        notifier.setDropActive(true);
      case AttachmentDragExited():
        notifier.setDropActive(false);
      case AttachmentFilesDropped(:final files):
        notifier
          ..setDropActive(false)
          ..addCandidates(files);
    }
  }

  Future<void> _pickFiles() async {
    if (!widget.enabled ||
        widget.readOnly ||
        widget.offline ||
        widget.isSending) {
      return;
    }
    final files = await ref.read(attachmentInputSourceProvider).pickFiles();
    if (!mounted || files.isEmpty) return;
    ref
        .read(chatComposerControllerProvider(widget.chatKey).notifier)
        .addCandidates(files);
  }

  Future<void> _paste() async {
    if (!widget.enabled || widget.readOnly) return;
    final bytes = await ref
        .read(attachmentInputSourceProvider)
        .readClipboardImage();
    if (!mounted) return;
    if (bytes == null) {
      final focusContext = _inputFocusNode.context;
      if (focusContext != null && focusContext.mounted) {
        Actions.maybeInvoke<PasteTextIntent>(
          focusContext,
          const PasteTextIntent(SelectionChangedCause.keyboard),
        );
      }
      return;
    }

    final l10n = AppLocalizations.of(context)!;
    final mime = sniffImageMimeType(bytes);
    final ext = mime == null ? 'png' : extensionForMime(mime);
    final fileName = l10n.startRunPastedImageName(++_pastedCount, ext);
    ref
        .read(chatComposerControllerProvider(widget.chatKey).notifier)
        .addCandidates(<RunAttachmentCandidate>[
          RunAttachmentCandidate(
            fileName: fileName,
            sizeBytes: bytes.length,
            bytes: bytes,
          ),
        ]);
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

  String _errorMessage(
    AppLocalizations l10n,
    ChatAttachmentRejection rejection,
  ) => switch (rejection) {
    ChatAttachmentRejection.tooLarge => l10n.chatAttachmentTooLarge,
    ChatAttachmentRejection.unsupported => l10n.chatAttachmentUnsupported,
    ChatAttachmentRejection.limits => l10n.chatAttachmentLimits,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final composer = ref.watch(chatComposerControllerProvider(widget.chatKey));
    final composerNotifier = ref.read(
      chatComposerControllerProvider(widget.chatKey).notifier,
    );

    final toolbar = <Widget>[
      for (final chip in <Widget>[
        HiveToolChip(
          key: const Key('chat_attach_button'),
          icon: HiveIcons.add,
          label: l10n.chatAttach,
          semanticLabel: l10n.chatAttachFiles,
          showChevron: false,
          onPressed:
              !widget.enabled ||
                  widget.readOnly ||
                  widget.offline ||
                  widget.isSending
              ? null
              : () => unawaited(_pickFiles()),
        ),
        ChatModelSettingsMenu(
          workspaceId: widget.workspaceId,
          harnessId: widget.harnessId,
          model: widget.model,
          effort: widget.effort,
          agentId: widget.agentId,
          fullPermissions: widget.fullPermissions,
          locked: widget.locked,
          enabled: widget.enabled,
          onHarnessChanged: widget.onHarnessChanged,
          onModelEffortChanged: widget.onModelEffortChanged,
          onAgentChanged: widget.onAgentChanged,
          onFullPermissionsChanged: widget.onFullPermissionsChanged,
        ),
        ?widget.workspaceChip,
      ])
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: chip),
    ];

    final attachmentChips = <Widget>[
      for (var i = 0; i < composer.attachments.length; i++)
        HiveChip.removable(
          key: ValueKey<String>(
            'chat_attachment_${composer.attachments[i].fileName}_$i',
          ),
          label: composer.attachments[i].fileName,
          removeSemanticLabel: l10n.chatRemoveAttachment(
            composer.attachments[i].fileName,
          ),
          onRemoved: () => composerNotifier.removeAttachmentAt(i),
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (composer.attachmentError case final error?) ...<Widget>[
          HiveBanner(
            key: const Key('chat_attachment_error_banner'),
            tone: HiveFeedbackTone.danger,
            density: HiveBannerDensity.compact,
            title: _errorMessage(l10n, error),
          ),
          SizedBox(height: spacing.space1),
        ],
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _textController,
          builder: (context, value, _) {
            final HiveChatComposerAction action;
            if (widget.isTurnActive) {
              action = HiveChatComposerStop(
                semanticLabel: l10n.chatStop,
                tooltip: l10n.chatStop,
                busy: widget.isStopping,
                onPressed: widget.isStopping ? null : widget.onStop,
              );
            } else {
              final hasContent =
                  value.text.trim().isNotEmpty ||
                  composer.attachments.isNotEmpty;
              final canSend =
                  widget.enabled &&
                  hasContent &&
                  !widget.isSending &&
                  !widget.offline &&
                  !widget.readOnly;
              final disabledReason = widget.offline
                  ? l10n.chatOffline
                  : (widget.readOnly ? l10n.chatFolderMissing : null);
              action = HiveChatComposerSend(
                semanticLabel: l10n.chatSend,
                tooltip: l10n.chatSend,
                busy: widget.isSending,
                disabledReason: disabledReason,
                onPressed: canSend
                    ? () => _submitIfReady(composer, composerNotifier)
                    : null,
              );
            }

            return KeyedSubtree(
              key: const Key('chat_composer_input'),
              child: HiveChatComposer(
                controller: _textController,
                focusNode: _inputFocusNode,
                semanticLabel: widget.hintText,
                hintText: widget.hintText,
                enabled: widget.enabled && !widget.readOnly,
                attachments: attachmentChips,
                toolbar: toolbar,
                action: action,
              ),
            );
          },
        ),
      ],
    );
  }
}
