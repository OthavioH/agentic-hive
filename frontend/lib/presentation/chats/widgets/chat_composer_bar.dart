import 'dart:async';

import 'package:agentic_hive_frontend/core/attachments/attachment_input_source.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_attachment_drafts.dart';
import 'package:agentic_hive_frontend/domain/runs/run_attachment_drafts.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_composer_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_settings_selectors.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class _PasteIntent extends Intent {
  const new();
}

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
  final FocusNode _inputFocusNode = FocusNode();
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

  void _onDropEvent(AttachmentDropEvent event) {
    if (!mounted || widget.readOnly) return;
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
    if (widget.readOnly || widget.offline || widget.isSending) return;
    final files = await ref.read(attachmentInputSourceProvider).pickFiles();
    if (!mounted || files.isEmpty) return;
    ref
        .read(chatComposerControllerProvider(widget.chatKey).notifier)
        .addCandidates(files);
  }

  Future<void> _paste() async {
    if (widget.readOnly) return;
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
    if (widget.isTurnActive ||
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
            title: _errorMessage(l10n, error),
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
              onPressed: widget.readOnly || widget.offline || widget.isSending
                  ? null
                  : () => unawaited(_pickFiles()),
            ),
            SizedBox(width: spacing.space2),
            Expanded(
              child: Shortcuts(
                shortcuts: const <ShortcutActivator, Intent>{
                  SingleActivator(LogicalKeyboardKey.keyV, control: true):
                      _PasteIntent(),
                  SingleActivator(LogicalKeyboardKey.keyV, meta: true):
                      _PasteIntent(),
                },
                child: Actions(
                  actions: <Type, Action<Intent>>{
                    _PasteIntent: CallbackAction<_PasteIntent>(
                      onInvoke: (_) {
                        unawaited(_paste());
                        return null;
                      },
                    ),
                  },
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
                      _submitIfReady(composer, composerNotifier);
                      return KeyEventResult.handled;
                    },
                    child: HiveTextArea(
                      key: const Key('chat_composer_input'),
                      controller: _textController,
                      focusNode: _inputFocusNode,
                      semanticLabel: l10n.chatComposerHint,
                      hintText: l10n.chatComposerHint,
                      enabled: !widget.readOnly,
                      minLines: 1,
                      maxLines: 4,
                    ),
                  ),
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
                  onPressed: canSend
                      ? () => _submitIfReady(composer, composerNotifier)
                      : null,
                );
              },
            ),
          ],
        ),
      ],
    );
  }
}
