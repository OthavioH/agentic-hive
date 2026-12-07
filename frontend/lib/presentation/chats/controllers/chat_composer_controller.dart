import 'package:agentic_hive_frontend/domain/runs/run_attachment_drafts.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'chat_composer_controller.g.dart';

/// Immutable composer attachment/drop-zone state for a chat or new-chat draft.
@immutable
final class ChatComposerState {
  /// Creates a [ChatComposerState].
  const new({
    this.attachments = const <RunAttachmentDraft>[],
    this.dropActive = false,
    this.attachmentError,
  });

  /// Staged attachment drafts.
  final List<RunAttachmentDraft> attachments;

  /// Whether a file drag is hovering over the chat drop zone.
  final bool dropActive;

  /// Compact danger banner text for an invalid attachment, if any.
  final String? attachmentError;

  /// Returns a copy with updated fields.
  ChatComposerState copyWith({
    List<RunAttachmentDraft>? attachments,
    bool? dropActive,
    String? Function()? attachmentError,
  }) => ChatComposerState(
    attachments: attachments ?? this.attachments,
    dropActive: dropActive ?? this.dropActive,
    attachmentError: attachmentError != null
        ? attachmentError()
        : this.attachmentError,
  );
}

/// Holds composer attachment and drop-zone state keyed by chat id or `'new'`.
@riverpod
class ChatComposerController extends _$ChatComposerController {
  @override
  ChatComposerState build(String chatKey) => const ChatComposerState();

  /// Replaces the staged attachments list.
  void setAttachments(List<RunAttachmentDraft> attachments) {
    state = state.copyWith(attachments: attachments);
  }

  /// Removes the attachment at [index].
  void removeAttachmentAt(int index) {
    if (index < 0 || index >= state.attachments.length) return;
    final next = List<RunAttachmentDraft>.of(state.attachments)
      ..removeAt(index);
    state = state.copyWith(attachments: next);
  }

  /// Sets whether the drop zone is active.
  void setDropActive(bool active) {
    state = state.copyWith(dropActive: active);
  }

  /// Sets or clears the attachment validation error message.
  void setAttachmentError(String? error) {
    state = state.copyWith(attachmentError: () => error);
  }
}
