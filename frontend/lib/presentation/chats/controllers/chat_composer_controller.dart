import 'package:agentic_hive_frontend/domain/chats/chat_attachment_drafts.dart';
import 'package:agentic_hive_frontend/domain/runs/run_attachment_drafts.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'chat_composer_controller.g.dart';

/// Immutable composer attachment/drop-zone state for a chat or new-chat draft.
@immutable
final class ChatComposerState {
  /// Creates a [ChatComposerState].
  const new({
    this.attachments = const <ChatAttachmentDraft>[],
    this.mentions = const <ChatMentionCandidate>[],
    this.dropActive = false,
    this.attachmentError,
  });

  /// Staged attachment drafts.
  final List<ChatAttachmentDraft> attachments;

  /// Staged `@` file, folder, or attachment mentions.
  final List<ChatMentionCandidate> mentions;

  /// Whether a file drag is hovering over the chat drop zone.
  final bool dropActive;

  /// First validation rejection from the latest attachment batch, if any.
  final ChatAttachmentRejection? attachmentError;

  /// Returns a copy with updated fields.
  ChatComposerState copyWith({
    List<ChatAttachmentDraft>? attachments,
    List<ChatMentionCandidate>? mentions,
    bool? dropActive,
    ChatAttachmentRejection? Function()? attachmentError,
  }) => ChatComposerState(
    attachments: attachments ?? this.attachments,
    mentions: mentions ?? this.mentions,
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
  void setAttachments(List<ChatAttachmentDraft> attachments) {
    state = state.copyWith(attachments: attachments);
  }

  /// Validates and appends [candidates], setting
  /// [ChatComposerState.attachmentError] to the first rejection or clearing it
  /// when all succeed.
  void addCandidates(List<RunAttachmentCandidate> candidates) {
    if (candidates.isEmpty) return;
    final res = addChatAttachments(state.attachments, candidates);
    state = state.copyWith(
      attachments: <ChatAttachmentDraft>[...state.attachments, ...res.accepted],
      attachmentError: () =>
          res.rejected.isEmpty ? null : res.rejected.first.$2,
    );
  }

  /// Removes the attachment at [index].
  void removeAttachmentAt(int index) {
    if (index < 0 || index >= state.attachments.length) return;
    final next = List<ChatAttachmentDraft>.of(state.attachments)
      ..removeAt(index);
    state = state.copyWith(attachments: next);
  }

  /// Appends [candidate] to staged mentions unless its path is already present.
  void addMention(ChatMentionCandidate candidate) {
    if (state.mentions.any((m) => m.path == candidate.path)) return;
    state = state.copyWith(
      mentions: <ChatMentionCandidate>[...state.mentions, candidate],
    );
  }

  /// Removes the mention at [index].
  void removeMentionAt(int index) {
    if (index < 0 || index >= state.mentions.length) return;
    final next = List<ChatMentionCandidate>.of(state.mentions)..removeAt(index);
    state = state.copyWith(mentions: next);
  }

  /// Sets whether the drop zone is active.
  void setDropActive(bool active) {
    state = state.copyWith(dropActive: active);
  }

  /// Sets or clears the attachment validation error.
  void setAttachmentError(ChatAttachmentRejection? error) {
    state = state.copyWith(attachmentError: () => error);
  }

  /// Clears staged attachments, drop state, and attachment error.
  void clear() {
    state = const ChatComposerState();
  }
}
