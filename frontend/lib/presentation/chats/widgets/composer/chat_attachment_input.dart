import 'dart:async';

import 'package:agentic_hive_frontend/core/attachments/attachment_input_source.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_attachment_drafts.dart';
import 'package:agentic_hive_frontend/domain/runs/run_attachment_drafts.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_composer_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_composer_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Takes files into the composer draft from the file picker, the clipboard
/// and drag and drop.
mixin ChatAttachmentInput on ConsumerState<ChatComposerBar> {
  /// Focus node of the message field, where pasted text goes.
  FocusNode get inputFocusNode;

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
    super.dispose();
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

  /// Adds files chosen in the file picker.
  Future<void> pickFiles() async {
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

  /// Attaches the image or files on the clipboard, or pastes its text.
  Future<void> paste() async {
    if (!widget.enabled || widget.readOnly) return;
    final l10n = AppLocalizations.of(context)!;
    final result = await ref
        .read(attachmentInputSourceProvider)
        .readClipboard(
          imageName: () => l10n.startRunPastedImageName(++_pastedCount, 'png'),
        );
    if (!mounted) return;
    final notifier = ref.read(
      chatComposerControllerProvider(widget.chatKey).notifier,
    );
    switch (result) {
      case FailureResult<List<RunAttachmentCandidate>>():
        notifier.setAttachmentError(ChatAttachmentRejection.clipboard);
      case Success<List<RunAttachmentCandidate>>(value: []):
        final focusContext = inputFocusNode.context;
        if (focusContext != null && focusContext.mounted) {
          Actions.maybeInvoke<PasteTextIntent>(
            focusContext,
            const PasteTextIntent(SelectionChangedCause.keyboard),
          );
        }
      case Success<List<RunAttachmentCandidate>>(:final value):
        notifier.addCandidates(value);
    }
  }
}
