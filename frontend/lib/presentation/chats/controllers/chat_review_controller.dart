import 'dart:async';

import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'chat_review_controller.g.dart';

/// File, line or range the comment editor is writing about.
@immutable
final class ChatReviewCommentTarget {
  /// Creates a target; a null [startLine] is the whole file.
  const new({
    required this.path,
    this.startLine,
    this.endLine,
    this.side = ChatReviewCommentSide.newSide,
  });

  /// File being commented.
  final String path;

  /// First commented line, or null for the whole file.
  final int? startLine;

  /// Last commented line of a range.
  final int? endLine;

  /// Diff side the line numbers belong to.
  final ChatReviewCommentSide side;
}

/// Immutable UI state for a chat's review panel.
@immutable
final class ChatReviewState {
  /// Creates a [ChatReviewState].
  const new({
    this.isOpen = false,
    this.splitFraction = 0.40,
    this.treeSplitFraction = 0.37,
    this.source = ChatReviewSource.uncommitted,
    this.hasGitRepo,
    this.summary,
    this.summaryLoading = false,
    this.isRefreshing = false,
    this.summaryError,
    this.selectedPath,
    this.selectedOldPath,
    this.diff,
    this.diffLoading = false,
    this.diffError,
    this.searchQuery = '',
    this.collapsedDirs = const <String>{},
    this.openFilePath,
    this.openFileLine,
    this.fileContent,
    this.fileLoading = false,
    this.fileError,
    this.commentTarget,
    this.commentDraft = '',
    this.commentError,
    this.lastDiscard,
    this.discardError,
    this.discarding = false,
  });

  /// Whether the review panel is currently visible.
  final bool isOpen;

  /// Horizontal split fraction allocated to the chat pane when side by side.
  final double splitFraction;

  /// Split fraction allocated to the file tree inside the review panel.
  final double treeSplitFraction;

  /// Active review source (default [ChatReviewSource.uncommitted]).
  final ChatReviewSource source;

  /// Whether the chat folder is a git repository, or `null` until a git source
  /// has answered. When `false` only [ChatReviewSource.thisChat] is offered.
  final bool? hasGitRepo;

  /// Latest summary loaded from the backend, or `null` before first load.
  final ChatReviewSummary? summary;

  /// Whether the initial summary load is in flight.
  final bool summaryLoading;

  /// Whether a subsequent refresh is in flight while showing previous data.
  final bool isRefreshing;

  /// Latest summary fetch failure, if any.
  final Failure? summaryError;

  /// Currently selected file path, if any.
  final String? selectedPath;

  /// Previous path for the currently selected renamed file, if any.
  final String? selectedOldPath;

  /// Loaded diff for [selectedPath], or `null` when unavailable/loading.
  final ChatReviewFileDiff? diff;

  /// Whether the selected file's diff is currently loading.
  final bool diffLoading;

  /// Latest diff load failure for [selectedPath], if any.
  final Failure? diffError;

  /// Current case-insensitive substring filter applied to the file tree.
  final String searchQuery;

  /// Folder paths manually collapsed by the user.
  final Set<String> collapsedDirs;

  /// Relative POSIX path of the file open in full-file view, or `null` when
  /// showing diffs.
  final String? openFilePath;

  /// Optional 1-based line number to highlight when viewing [openFilePath].
  final int? openFileLine;

  /// Loaded content for [openFilePath], or `null` while loading/unavailable.
  final ChatReviewFileContent? fileContent;

  /// Whether [openFilePath] is currently loading.
  final bool fileLoading;

  /// Latest failure when loading [openFilePath], if any.
  final Failure? fileError;

  /// Where the open comment editor is anchored, if any.
  final ChatReviewCommentTarget? commentTarget;

  /// Text of the open editor, kept here so scrolling its row away keeps it.
  final String commentDraft;

  /// Why the latest comment could not be saved.
  final Failure? commentError;

  /// Last discard that can still be undone.
  final ChatReviewDiscardResult? lastDiscard;

  /// Why the latest discard or undo was refused.
  final Failure? discardError;

  /// Whether a discard or undo is in flight.
  final bool discarding;

  /// Returns a copy with updated fields.
  ChatReviewState copyWith({
    bool? isOpen,
    double? splitFraction,
    double? treeSplitFraction,
    ChatReviewSource? source,
    bool? hasGitRepo,
    ChatReviewSummary? Function()? summary,
    bool? summaryLoading,
    bool? isRefreshing,
    Failure? Function()? summaryError,
    String? Function()? selectedPath,
    String? Function()? selectedOldPath,
    ChatReviewFileDiff? Function()? diff,
    bool? diffLoading,
    Failure? Function()? diffError,
    String? searchQuery,
    Set<String>? collapsedDirs,
    String? Function()? openFilePath,
    int? Function()? openFileLine,
    ChatReviewFileContent? Function()? fileContent,
    bool? fileLoading,
    Failure? Function()? fileError,
    ChatReviewCommentTarget? Function()? commentTarget,
    String? commentDraft,
    Failure? Function()? commentError,
    ChatReviewDiscardResult? Function()? lastDiscard,
    Failure? Function()? discardError,
    bool? discarding,
  }) => ChatReviewState(
    isOpen: isOpen ?? this.isOpen,
    splitFraction: splitFraction ?? this.splitFraction,
    treeSplitFraction: treeSplitFraction ?? this.treeSplitFraction,
    source: source ?? this.source,
    hasGitRepo: hasGitRepo ?? this.hasGitRepo,
    summary: summary != null ? summary() : this.summary,
    summaryLoading: summaryLoading ?? this.summaryLoading,
    isRefreshing: isRefreshing ?? this.isRefreshing,
    summaryError: summaryError != null ? summaryError() : this.summaryError,
    selectedPath: selectedPath != null ? selectedPath() : this.selectedPath,
    selectedOldPath: selectedOldPath != null
        ? selectedOldPath()
        : this.selectedOldPath,
    diff: diff != null ? diff() : this.diff,
    diffLoading: diffLoading ?? this.diffLoading,
    diffError: diffError != null ? diffError() : this.diffError,
    searchQuery: searchQuery ?? this.searchQuery,
    collapsedDirs: collapsedDirs ?? this.collapsedDirs,
    openFilePath: openFilePath != null ? openFilePath() : this.openFilePath,
    openFileLine: openFileLine != null ? openFileLine() : this.openFileLine,
    fileContent: fileContent != null ? fileContent() : this.fileContent,
    fileLoading: fileLoading ?? this.fileLoading,
    fileError: fileError != null ? fileError() : this.fileError,
    commentTarget: commentTarget != null ? commentTarget() : this.commentTarget,
    commentDraft: commentDraft ?? this.commentDraft,
    commentError: commentError != null ? commentError() : this.commentError,
    lastDiscard: lastDiscard != null ? lastDiscard() : this.lastDiscard,
    discardError: discardError != null ? discardError() : this.discardError,
    discarding: discarding ?? this.discarding,
  );
}

/// Manages open/close, sizing, search, file selection, diff loading, and
/// live filesystem refresh for one chat's review panel.
@riverpod
class ChatReviewController extends _$ChatReviewController {
  bool _refreshInFlight = false;
  bool _refreshQueued = false;
  int _diffRequestSeq = 0;
  int _fileRequestSeq = 0;

  @override
  ChatReviewState build(String chatId) {
    final watchEvents = ref.watch(watchChatEventsProvider);
    final sub = watchEvents().listen(_onChatEvent);
    ref.onDispose(() => unawaited(sub.cancel()));
    return const ChatReviewState();
  }

  /// Opens the review panel and refreshes its data.
  Future<void> open() async {
    if (!state.isOpen) {
      state = state.copyWith(isOpen: true);
    }
    await refresh();
  }

  /// Closes the review panel without losing scroll/split/filter preferences.
  void close() {
    if (!state.isOpen) return;
    state = state.copyWith(isOpen: false);
  }

  /// Toggles the review panel open or closed.
  Future<void> toggle() async {
    if (state.isOpen) {
      close();
    } else {
      await open();
    }
  }

  /// Remembers the chat/review split fraction (0..1).
  void setSplitFraction(double fraction) {
    if (fraction == state.splitFraction) return;
    state = state.copyWith(splitFraction: fraction.clamp(0.15, 0.85));
  }

  /// Remembers the internal file-tree/diff split fraction (0..1).
  void setTreeSplitFraction(double fraction) {
    if (fraction == state.treeSplitFraction) return;
    state = state.copyWith(treeSplitFraction: fraction.clamp(0.15, 0.75));
  }

  /// Changes the review source.
  Future<void> setSource(ChatReviewSource source) async {
    if (source == state.source) return;
    _diffRequestSeq++;
    state = state.copyWith(
      source: source,
      summary: () => null,
      selectedPath: () => null,
      selectedOldPath: () => null,
      diff: () => null,
      diffError: () => null,
      diffLoading: false,
      summaryError: () => null,
    );
    await refresh();
  }

  /// Updates the file tree search filter.
  void setSearchQuery(String query) {
    if (query == state.searchQuery) return;
    state = state.copyWith(searchQuery: query);
  }

  /// Toggles a directory's collapsed state in the file tree.
  void toggleDir(String dirPath) {
    final next = Set<String>.of(state.collapsedDirs);
    if (!next.remove(dirPath)) {
      next.add(dirPath);
    }
    state = state.copyWith(collapsedDirs: next);
  }

  /// Reloads the review summary and refreshes the active file's diff.
  ///
  /// Concurrent calls coalesce cleanly so rapid watcher events never apply
  /// stale results over newer state.
  Future<void> refresh() async {
    if (_refreshInFlight) {
      _refreshQueued = true;
      return;
    }
    _refreshInFlight = true;
    try {
      do {
        _refreshQueued = false;
        await _runRefreshOnce();
      } while (_refreshQueued && ref.mounted && state.isOpen);
    } finally {
      _refreshInFlight = false;
    }
  }

  Future<void> _runRefreshOnce() async {
    if (!ref.mounted) return;
    final hasSummary = state.summary != null;
    state = state.copyWith(
      summaryLoading: !hasSummary,
      isRefreshing: hasSummary,
      summaryError: () => null,
    );

    final source = state.source;
    final result = await ref.read(getChatReviewProvider)(
      chatId,
      source: source,
    );
    if (!ref.mounted) return;

    switch (result) {
      case FailureResult<ChatReviewSummary>(:final failure):
        state = state.copyWith(
          summaryLoading: false,
          isRefreshing: false,
          summaryError: () => failure,
        );
      case Success<ChatReviewSummary>(:final value):
        if (source != ChatReviewSource.thisChat && !value.folderMissing) {
          if (!value.isGitRepo) {
            // Without git only the changes reported by the chat can be shown.
            state = state.copyWith(
              hasGitRepo: false,
              source: ChatReviewSource.thisChat,
              summary: () => null,
              selectedPath: () => null,
              selectedOldPath: () => null,
              diff: () => null,
              diffError: () => null,
            );
            return await _runRefreshOnce();
          }
          state = state.copyWith(hasGitRepo: true);
        }
        final prevSelected = state.selectedPath;
        ChatReviewFile? nextSelected;
        if (!value.folderMissing && value.files.isNotEmpty) {
          if (prevSelected != null) {
            for (final file in value.files) {
              if (file.path == prevSelected) {
                nextSelected = file;
                break;
              }
            }
          }
          nextSelected ??= value.files.first;
        }

        state = state.copyWith(
          summary: () => value,
          summaryLoading: false,
          isRefreshing: false,
          summaryError: () => null,
          selectedPath: () => nextSelected?.path,
          selectedOldPath: () => nextSelected?.oldPath,
          diff: nextSelected == null ? () => null : null,
          diffError: nextSelected == null ? () => null : null,
          diffLoading: nextSelected != null && state.diff == null,
        );

        if (nextSelected != null) {
          await _loadDiff(
            path: nextSelected.path,
            oldPath: nextSelected.oldPath,
            source: source,
            preserveCurrent: prevSelected == nextSelected.path,
          );
        } else {
          _diffRequestSeq++;
        }

        if (state.openFilePath case final openPath?) {
          await _loadFileContent(path: openPath, preserveCurrent: true);
        }
    }
  }

  /// Opens the editor on a line, or extends it to a range when [extend].
  void startComment(
    String path, {
    int? line,
    ChatReviewCommentSide side = ChatReviewCommentSide.newSide,
    bool extend = false,
  }) {
    final current = state.commentTarget;
    final anchor = current?.startLine;
    var start = line;
    int? end;
    var draft = '';
    if (extend &&
        line != null &&
        anchor != null &&
        current!.path == path &&
        current.side == side) {
      start = line < anchor ? line : anchor;
      end = line < anchor ? anchor : line;
      draft = state.commentDraft;
    }
    state = state.copyWith(
      commentTarget: () => ChatReviewCommentTarget(
        path: path,
        startLine: start,
        endLine: end,
        side: side,
      ),
      commentDraft: draft,
      commentError: () => null,
    );
  }

  /// Remembers what the editor holds.
  void updateCommentDraft(String text) {
    state = state.copyWith(commentDraft: text);
  }

  /// Closes the comment editor.
  void cancelComment() {
    state = state.copyWith(
      commentDraft: '',
      commentTarget: () => null,
      commentError: () => null,
    );
  }

  /// Saves the draft as an unsent comment quoting [quotedCode].
  Future<void> saveComment({String quotedCode = ''}) async {
    final target = state.commentTarget;
    if (target == null || state.commentDraft.trim().isEmpty) return;
    final result = await ref.read(addChatReviewCommentProvider)(
      chatId,
      CreateChatReviewCommentRequest(
        path: target.path,
        body: state.commentDraft,
        startLine: target.startLine,
        endLine: target.endLine,
        side: target.side,
        quotedCode: quotedCode,
      ),
    );
    if (!ref.mounted) return;
    switch (result) {
      case Success<ChatReviewComment>():
        cancelComment();
      case FailureResult<ChatReviewComment>(:final failure):
        state = state.copyWith(commentError: () => failure);
    }
  }

  /// Discards [file]'s uncommitted changes. The caller confirms first.
  Future<void> discardFile(ChatReviewFile file) async {
    if (state.discarding) return;
    state = state.copyWith(discarding: true, discardError: () => null);
    final result = await ref.read(discardChatReviewFileProvider)(
      chatId,
      path: file.path,
      oldPath: file.oldPath,
    );
    if (!ref.mounted) return;
    switch (result) {
      case Success<ChatReviewDiscardResult>(:final value):
        state = state.copyWith(discarding: false, lastDiscard: () => value);
        await refresh();
      case FailureResult<ChatReviewDiscardResult>(:final failure):
        state = state.copyWith(discarding: false, discardError: () => failure);
    }
  }

  /// Restores the last discarded file.
  Future<void> undoDiscard() async {
    final discard = state.lastDiscard;
    if (discard == null || state.discarding) return;
    state = state.copyWith(discarding: true, discardError: () => null);
    final result = await ref.read(undoChatReviewDiscardProvider)(
      chatId,
      undoId: discard.undoId,
    );
    if (!ref.mounted) return;
    switch (result) {
      case Success<ChatReviewUndoResult>():
        state = state.copyWith(discarding: false, lastDiscard: () => null);
        await refresh();
      case FailureResult<ChatReviewUndoResult>(:final failure):
        state = state.copyWith(discarding: false, discardError: () => failure);
    }
  }

  /// Hides the discard banner.
  void dismissDiscardNotice() {
    state = state.copyWith(lastDiscard: () => null, discardError: () => null);
  }

  /// Selects [file] and loads its unified diff.
  Future<void> selectFile(ChatReviewFile file) async {
    final alreadySelected =
        state.openFilePath == null &&
        state.selectedPath == file.path &&
        state.selectedOldPath == file.oldPath &&
        state.diff != null &&
        state.diffError == null;
    if (alreadySelected) return;

    _fileRequestSeq++;
    state = state.copyWith(
      selectedPath: () => file.path,
      selectedOldPath: () => file.oldPath,
      diff: () => null,
      diffError: () => null,
      diffLoading: true,
      openFilePath: () => null,
      openFileLine: () => null,
      fileContent: () => null,
      fileError: () => null,
      fileLoading: false,
    );
    await _loadDiff(
      path: file.path,
      oldPath: file.oldPath,
      source: state.source,
      preserveCurrent: false,
    );
  }

  /// Opens [path] in full-file view inside the review panel, opening the panel
  /// if needed. Optional [line] highlights and scrolls to that 1-based line.
  Future<void> openFullFile(String path, {int? line}) async {
    final normalized = path
        .replaceAll(r'\', '/')
        .split('/')
        .where((s) => s.isNotEmpty && s != '.')
        .join('/');
    if (normalized.isEmpty) return;

    final needSummary = state.summary == null && !state.summaryLoading;
    final sameFileLoaded =
        state.openFilePath == normalized &&
        state.fileContent != null &&
        state.fileError == null;

    if (!state.isOpen) {
      state = state.copyWith(isOpen: true);
    }

    if (sameFileLoaded) {
      state = state.copyWith(openFileLine: () => line);
      return;
    }

    state = state.copyWith(
      openFilePath: () => normalized,
      openFileLine: () => line,
      fileContent: () => null,
      fileError: () => null,
      fileLoading: true,
    );

    if (needSummary) {
      unawaited(refresh());
    }
    await _loadFileContent(path: normalized, preserveCurrent: false);
  }

  /// Exits full-file view and returns to the diff view (or summary state).
  void closeFullFile() {
    if (state.openFilePath == null) return;
    _fileRequestSeq++;
    state = state.copyWith(
      openFilePath: () => null,
      openFileLine: () => null,
      fileContent: () => null,
      fileError: () => null,
      fileLoading: false,
    );
  }

  /// Retries loading the currently open full file.
  Future<void> retryFullFile() async {
    final path = state.openFilePath;
    if (path == null) return;
    await _loadFileContent(path: path, preserveCurrent: false);
  }

  Future<void> _loadFileContent({
    required String path,
    required bool preserveCurrent,
  }) async {
    final seq = ++_fileRequestSeq;
    if (!preserveCurrent) {
      state = state.copyWith(fileLoading: true, fileError: () => null);
    }

    final result = await ref.read(getChatReviewFileProvider)(
      chatId,
      path: path,
    );
    if (!ref.mounted || seq != _fileRequestSeq) return;

    switch (result) {
      case Success<ChatReviewFileContent>(:final value):
        state = state.copyWith(
          fileContent: () => value,
          fileLoading: false,
          fileError: () => null,
        );
      case FailureResult<ChatReviewFileContent>(:final failure):
        state = state.copyWith(fileLoading: false, fileError: () => failure);
    }
  }

  /// Retries loading the currently selected file's diff.
  Future<void> retryDiff() async {
    final path = state.selectedPath;
    if (path == null) return;
    await _loadDiff(
      path: path,
      oldPath: state.selectedOldPath,
      source: state.source,
      preserveCurrent: false,
    );
  }

  Future<void> _loadDiff({
    required String path,
    required String? oldPath,
    required ChatReviewSource source,
    required bool preserveCurrent,
  }) async {
    final seq = ++_diffRequestSeq;
    if (!preserveCurrent) {
      state = state.copyWith(diffLoading: true, diffError: () => null);
    }

    final result = await ref.read(getChatReviewDiffProvider)(
      chatId,
      path: path,
      oldPath: oldPath,
      source: source,
    );
    if (!ref.mounted || seq != _diffRequestSeq) return;

    switch (result) {
      case Success<ChatReviewFileDiff>(:final value):
        state = state.copyWith(
          diff: () => value,
          diffLoading: false,
          diffError: () => null,
        );
      case FailureResult<ChatReviewFileDiff>(:final failure):
        state = state.copyWith(diffLoading: false, diffError: () => failure);
    }
  }

  void _onChatEvent(ChatEventPayload event) {
    if (!state.isOpen) return;
    if (event is ChatEventReviewChanged && event.chatId == chatId) {
      unawaited(refresh());
    } else if (event is ChatEventTurnFinished &&
        event.chatId == chatId &&
        state.source == ChatReviewSource.thisChat) {
      // Reported diffs of this chat only change when a turn ends.
      unawaited(refresh());
    }
  }
}
