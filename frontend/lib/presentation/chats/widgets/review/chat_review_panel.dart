import 'dart:async';
import 'dart:convert';

import 'package:agentic_hive_frontend/core/preferences/chat_review_diff_layout.dart';
import 'package:agentic_hive_frontend/core/preferences/chat_review_diff_layout_controller.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_review_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/review/chat_review_diff_pane.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/review/chat_review_file_pane.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/review/chat_review_file_tree.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Resizable review panel showing the changes of a chat: uncommitted or whole
/// branch in its folder, or what the chat reported (ADR 0051).
///
/// Designed with a clean extension slot for `#620` (discard action inside
/// [diffActionsBuilder]).
class ChatReviewPanel extends ConsumerWidget {
  /// Creates a [ChatReviewPanel] for [chatId].
  const new({required this.chatId, this.diffActionsBuilder, super.key});

  /// Identifier of the chat whose changes are reviewed.
  final String chatId;

  /// Optional per-file diff actions builder (`#617`, `#620`).
  final Widget? Function(BuildContext context, ChatReviewFile file)?
  diffActionsBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final radii = context.hiveRadii;
    final hairline = context.hiveElevation.hairline;

    final state = ref.watch(chatReviewControllerProvider(chatId));
    final notifier = ref.read(chatReviewControllerProvider(chatId).notifier);
    final diffLayout = ref.watch(chatReviewDiffLayoutControllerProvider);
    final diffLayoutNotifier = ref.read(
      chatReviewDiffLayoutControllerProvider.notifier,
    );
    final summary = state.summary;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): notifier.close,
      },
      child: Focus(
        child: Semantics(
          key: const Key('chat_review_panel'),
          container: true,
          label: l10n.chatReviewPanelLabel,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surface1,
              borderRadius: radii.panel,
              border: Border.all(color: colors.borderSubtle, width: hairline),
            ),
            child: ClipRRect(
              borderRadius: radii.panel,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _PanelHeader(
                    summary: summary,
                    isRefreshing: state.isRefreshing,
                    sourceSelector: _SourceSelector(
                      selected: state.source,
                      hasGitRepo: state.hasGitRepo,
                      onChanged: (source) =>
                          unawaited(notifier.setSource(source)),
                    ),
                    onRefresh: () => unawaited(notifier.refresh()),
                    onClose: notifier.close,
                  ),
                  if (summary != null && summary.truncated)
                    Padding(
                      padding: EdgeInsets.only(
                        left: spacing.space1,
                        top: spacing.space1,
                        right: spacing.space1,
                      ),
                      child: HiveBanner(
                        key: const Key('chat_review_summary_truncated'),
                        tone: HiveFeedbackTone.warning,
                        density: HiveBannerDensity.compact,
                        title: l10n.chatReviewSummaryTruncated(
                          summary.files.length,
                          summary.totalFileCount,
                        ),
                      ),
                    ),
                  if (state.discardError != null || state.lastDiscard != null)
                    Padding(
                      padding: EdgeInsets.only(
                        left: spacing.space1,
                        top: spacing.space1,
                        right: spacing.space1,
                      ),
                      child: _discardBanner(context, state, notifier),
                    ),
                  Expanded(
                    child: _buildBody(
                      context,
                      state,
                      notifier,
                      diffLayout,
                      diffLayoutNotifier,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    ChatReviewState state,
    ChatReviewController notifier,
    ChatReviewDiffLayout diffLayout,
    ChatReviewDiffLayoutController diffLayoutNotifier,
  ) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final summary = state.summary;
    final hasFileTree =
        summary != null && !summary.folderMissing && summary.files.isNotEmpty;

    if (state.openFilePath case final openPath? when !hasFileTree) {
      return _filePane(state, notifier, openPath, hasDiffs: false);
    }

    if (state.summaryLoading && summary == null) {
      return Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Semantics(
              label: l10n.chatReviewLoading,
              child: HiveSpinner(
                size: spacing.space2,
                color: colors.onSurfaceMuted,
              ),
            ),
            SizedBox(width: spacing.space1),
            Text(
              l10n.chatReviewLoading,
              style: typography.body.copyWith(color: colors.onSurfaceMuted),
            ),
          ],
        ),
      );
    }

    if (state.summaryError != null && summary == null) {
      return SingleChildScrollView(
        child: HiveEmptyState(
          icon: HiveIcons.alert,
          title: l10n.chatReviewLoadErrorTitle,
          message: state.summaryError!.message,
          action: HiveButton(
            label: l10n.chatReviewRetry,
            variant: HiveButtonVariant.secondary,
            onPressed: () => unawaited(notifier.refresh()),
          ),
        ),
      );
    }

    if (summary == null) {
      return const SizedBox.shrink();
    }

    if (summary.folderMissing) {
      return SingleChildScrollView(
        child: HiveEmptyState(
          key: const Key('chat_review_folder_missing'),
          icon: HiveIcons.folder,
          title: l10n.chatReviewFolderMissingTitle,
          message: l10n.chatReviewFolderMissingMessage,
        ),
      );
    }

    if (summary.files.isEmpty) {
      return SingleChildScrollView(child: _emptyChanges(context, summary));
    }

    ChatReviewFile? selectedFile;
    if (state.selectedPath case final selectedPath?) {
      for (final file in summary.files) {
        if (file.path == selectedPath) {
          selectedFile = file;
          break;
        }
      }
    }

    final tree = ChatReviewFileTree(
      files: summary.files,
      selectedPath: state.selectedPath,
      searchQuery: state.searchQuery,
      collapsedDirs: state.collapsedDirs,
      onSearchChanged: notifier.setSearchQuery,
      onToggleDir: notifier.toggleDir,
      onSelectFile: (file) => unawaited(notifier.selectFile(file)),
    );

    final Widget detailPane;
    if (state.openFilePath case final openPath?) {
      detailPane = _filePane(state, notifier, openPath, hasDiffs: true);
    } else {
      detailPane = ChatReviewDiffPane(
        selectedFile: selectedFile,
        diff: state.diff,
        isLoading: state.diffLoading,
        error: state.diffError,
        layout: diffLayout == ChatReviewDiffLayout.sideBySide
            ? HiveDiffLayout.sideBySide
            : HiveDiffLayout.unified,
        onRetry: () => unawaited(notifier.retryDiff()),
        onLineTap: selectedFile == null
            ? null
            : (line, {required oldSide, required extend}) =>
                  notifier.startComment(
                    selectedFile!.path,
                    line: line,
                    side: oldSide
                        ? ChatReviewCommentSide.oldSide
                        : ChatReviewCommentSide.newSide,
                    extend: extend,
                  ),
        lineFooterBuilder: (line, {required oldSide}) {
          final target = state.commentTarget;
          if (target == null ||
              target.path != selectedFile?.path ||
              line != (target.endLine ?? target.startLine) ||
              oldSide != (target.side == ChatReviewCommentSide.oldSide)) {
            return null;
          }
          return _CommentEditor(
            key: ValueKey<String>(
              'comment:${target.path}:${target.startLine}:${target.endLine}',
            ),
            target: target,
            notifier: notifier,
            draft: state.commentDraft,
            error: state.commentError?.message,
            quotedCode: _quotedCode(state.diff, target),
          );
        },
        fileCommentEditor:
            state.commentTarget != null &&
                state.commentTarget!.path == selectedFile?.path &&
                state.commentTarget!.startLine == null
            ? _CommentEditor(
                key: ValueKey<String>('comment:${selectedFile!.path}'),
                target: state.commentTarget!,
                notifier: notifier,
                draft: state.commentDraft,
                error: state.commentError?.message,
                quotedCode: '',
              )
            : null,
        actions: selectedFile == null
            ? null
            : _buildDiffActions(
                context,
                file: selectedFile,
                diffLayout: diffLayout,
                onLayoutChanged: (layout) =>
                    unawaited(diffLayoutNotifier.setLayout(layout)),
                onOpenFullFile: () =>
                    unawaited(notifier.openFullFile(selectedFile!.path)),
                onComment: () => notifier.startComment(selectedFile!.path),
                onDiscard:
                    summary.source != ChatReviewSource.uncommitted ||
                        state.discarding
                    ? null
                    : () => unawaited(
                        _confirmDiscard(context, notifier, selectedFile!),
                      ),
              ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= spacing.space8 * 9;
        if (wide) {
          return HiveSplitter(
            key: const ValueKey<String>('review_inner_horizontal'),
            initialPosition: state.treeSplitFraction,
            minFirst: spacing.space8 * 3,
            minSecond: spacing.space8 * 4,
            semanticLabel: l10n.chatReviewTreeResizeLabel,
            onChanged: notifier.setTreeSplitFraction,
            first: tree,
            second: detailPane,
          );
        }
        return HiveSplitter(
          key: const ValueKey<String>('review_inner_vertical'),
          axis: Axis.vertical,
          initialPosition: state.treeSplitFraction.clamp(0.25, 0.5),
          minFirst: spacing.space8 * 2 + spacing.space4,
          minSecond: spacing.space8 * 2 + spacing.space4,
          semanticLabel: l10n.chatReviewTreeResizeLabel,
          onChanged: notifier.setTreeSplitFraction,
          first: tree,
          second: detailPane,
        );
      },
    );
  }

  Widget _discardBanner(
    BuildContext context,
    ChatReviewState state,
    ChatReviewController notifier,
  ) {
    final l10n = AppLocalizations.of(context)!;
    final error = state.discardError;
    final discard = state.lastDiscard;
    return HiveBanner(
      key: const Key('chat_review_discard_banner'),
      tone: error != null ? HiveFeedbackTone.warning : HiveFeedbackTone.success,
      density: HiveBannerDensity.compact,
      liveRegion: true,
      title: error?.message ?? l10n.chatReviewDiscarded(discard!.path),
      actions: <Widget>[
        if (discard != null)
          HiveButton(
            key: const Key('chat_review_undo_discard'),
            label: l10n.chatReviewUndoDiscard,
            variant: HiveButtonVariant.secondary,
            size: HiveButtonSize.small,
            onPressed: state.discarding
                ? null
                : () => unawaited(notifier.undoDiscard()),
          ),
      ],
      onDismiss: notifier.dismissDiscardNotice,
      dismissSemanticLabel: l10n.chatReviewDismissNotice,
    );
  }

  Future<void> _confirmDiscard(
    BuildContext context,
    ChatReviewController notifier,
    ChatReviewFile file,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final choice = await showHiveConfirmDialog(
      context,
      title: l10n.chatReviewDiscardConfirmTitle,
      message: l10n.chatReviewDiscardConfirmMessage(file.path),
      confirmLabel: l10n.chatReviewDiscard,
      cancelLabel: l10n.chatCancel,
      tone: HiveConfirmTone.destructive,
      icon: HiveIcons.delete,
    );
    if (choice == HiveConfirmChoice.confirm) await notifier.discardFile(file);
  }

  Widget _emptyChanges(BuildContext context, ChatReviewSummary summary) {
    final l10n = AppLocalizations.of(context)!;
    return switch (summary.source) {
      ChatReviewSource.thisChat => HiveEmptyState(
        key: const Key('chat_review_this_chat_empty'),
        icon: HiveIcons.success,
        title: l10n.chatReviewThisChatEmptyTitle,
        message: l10n.chatReviewThisChatEmptyMessage,
      ),
      ChatReviewSource.branch when summary.baseBranch == null => HiveEmptyState(
        key: const Key('chat_review_base_unknown'),
        icon: HiveIcons.alert,
        title: l10n.chatReviewBaseUnknownTitle,
        message: l10n.chatReviewBaseUnknownMessage,
      ),
      ChatReviewSource.branch => HiveEmptyState(
        key: const Key('chat_review_branch_clean'),
        icon: HiveIcons.success,
        title: l10n.chatReviewBranchCleanTitle,
        message: l10n.chatReviewBranchCleanMessage(summary.baseBranch!),
      ),
      ChatReviewSource.uncommitted => HiveEmptyState(
        key: const Key('chat_review_clean'),
        icon: HiveIcons.success,
        title: l10n.chatReviewCleanTitle,
        message: summary.hasCommits
            ? l10n.chatReviewCleanMessage
            : l10n.chatReviewCleanUnbornMessage,
      ),
    };
  }

  Widget _buildDiffActions(
    BuildContext context, {
    required ChatReviewFile file,
    required ChatReviewDiffLayout diffLayout,
    required ValueChanged<ChatReviewDiffLayout> onLayoutChanged,
    required VoidCallback onOpenFullFile,
    required VoidCallback onComment,
    required VoidCallback? onDiscard,
  }) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final extra = diffActionsBuilder?.call(context, file);
    final isDeleted = file.status == ChatReviewFileStatus.deleted;

    final fullFileButton = HiveButton(
      key: const Key('chat_review_open_full_file'),
      label: l10n.chatReviewOpenFullFile,
      variant: HiveButtonVariant.secondary,
      size: HiveButtonSize.small,
      onPressed: isDeleted ? null : onOpenFullFile,
    );

    return Wrap(
      spacing: spacing.space1,
      runSpacing: spacing.spaceHalf,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        if (!file.isBinary)
          HiveSegmentedControl<ChatReviewDiffLayout>(
            key: const Key('chat_review_diff_layout_toggle'),
            semanticLabel: l10n.chatReviewLayoutLabel,
            selected: diffLayout,
            onChanged: onLayoutChanged,
            segments: <HiveSegment<ChatReviewDiffLayout>>[
              HiveSegment<ChatReviewDiffLayout>(
                value: ChatReviewDiffLayout.unified,
                label: l10n.chatReviewLayoutUnified,
              ),
              HiveSegment<ChatReviewDiffLayout>(
                value: ChatReviewDiffLayout.sideBySide,
                label: l10n.chatReviewLayoutSideBySide,
              ),
            ],
          ),
        if (isDeleted)
          HiveTooltip(
            message: l10n.chatReviewFileDeletedDisabled,
            child: fullFileButton,
          )
        else
          fullFileButton,
        HiveButton(
          key: const Key('chat_review_comment_file'),
          label: l10n.chatReviewCommentFile,
          variant: HiveButtonVariant.ghost,
          size: HiveButtonSize.small,
          onPressed: onComment,
        ),
        if (onDiscard != null)
          HiveButton(
            key: const Key('chat_review_discard'),
            label: l10n.chatReviewDiscard,
            variant: HiveButtonVariant.ghost,
            size: HiveButtonSize.small,
            onPressed: onDiscard,
          ),
        ?extra,
      ],
    );
  }
}

/// The full-file view of [openPath], where lines and the file can be commented.
ChatReviewFilePane _filePane(
  ChatReviewState state,
  ChatReviewController notifier,
  String openPath, {
  required bool hasDiffs,
}) {
  final commenting = state.commentTarget;
  // Only new-side comments belong here; removed-side lines are not in the file.
  final target =
      commenting != null &&
          commenting.path == openPath &&
          commenting.side == ChatReviewCommentSide.newSide
      ? commenting
      : null;
  return ChatReviewFilePane(
    path: openPath,
    content: state.fileContent,
    isLoading: state.fileLoading,
    error: state.fileError,
    hasDiffs: hasDiffs,
    highlightedLine: state.openFileLine,
    onRetry: () => unawaited(notifier.retryFullFile()),
    onClose: notifier.closeFullFile,
    onLineTap: (line, {required extend}) =>
        notifier.startComment(openPath, line: line, extend: extend),
    lineFooterBuilder: (line) {
      if (target == null ||
          target.startLine == null ||
          line != (target.endLine ?? target.startLine)) {
        return null;
      }
      return _CommentEditor(
        key: ValueKey<String>(
          'comment:${target.path}:${target.startLine}:${target.endLine}',
        ),
        target: target,
        notifier: notifier,
        draft: state.commentDraft,
        error: state.commentError?.message,
        quotedCode: _fileQuotedCode(state.fileContent, target),
      );
    },
    onCommentFile: () => notifier.startComment(openPath),
    fileCommentEditor: target != null && target.startLine == null
        ? _CommentEditor(
            key: ValueKey<String>('comment:$openPath'),
            target: target,
            notifier: notifier,
            draft: state.commentDraft,
            error: state.commentError?.message,
            quotedCode: '',
          )
        : null,
  );
}

/// The commented lines of a full file.
String _fileQuotedCode(
  ChatReviewFileContent? content,
  ChatReviewCommentTarget target,
) {
  final start = target.startLine;
  if (content == null || start == null) return '';
  final end = target.endLine ?? start;
  return LineSplitter.split(content.content)
      .skip(start - 1)
      .take(end - start + 1)
      .join('\n');
}

/// The commented lines as they appear in the diff.
String _quotedCode(ChatReviewFileDiff? diff, ChatReviewCommentTarget target) {
  final start = target.startLine;
  if (diff == null || start == null) return '';
  final end = target.endLine ?? start;
  final oldSide = target.side == ChatReviewCommentSide.oldSide;
  return <String>[
    for (final hunk in HiveDiffDocument.fromUnifiedDiff(diff.unifiedDiff).hunks)
      for (final line in hunk.lines)
        if (oldSide ? line.oldLineNumber : line.newLineNumber case final n?
            when n >= start &&
                n <= end &&
                (oldSide || line.kind != HiveDiffLineKind.removed))
          line.text,
  ].join('\n');
}

class _CommentEditor extends StatefulWidget {
  const new({
    required this.target,
    required this.notifier,
    required this.quotedCode,
    required this.draft,
    this.error,
    super.key,
  });

  final ChatReviewCommentTarget target;
  final ChatReviewController notifier;
  final String quotedCode;
  final String draft;
  final String? error;

  @override
  State<_CommentEditor> createState() => _CommentEditorState();
}

class _CommentEditorState extends State<_CommentEditor> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.draft,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final start = widget.target.startLine;
    final end = widget.target.endLine;
    final label = start == null
        ? l10n.chatReviewCommentOnFile
        : end == null
        ? l10n.chatReviewCommentOnLine(start)
        : l10n.chatReviewCommentOnLines(start, end);
    return Padding(
      padding: EdgeInsets.all(spacing.space1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          HiveTextField(
            key: const Key('chat_review_comment_field'),
            controller: _controller,
            label: label,
            autofocus: true,
            minLines: 2,
            maxLines: 6,
            onChanged: widget.notifier.updateCommentDraft,
          ),
          if (widget.error case final error?) ...<Widget>[
            SizedBox(height: spacing.spaceHalf),
            HiveBanner(
              tone: HiveFeedbackTone.warning,
              density: HiveBannerDensity.compact,
              title: error,
              liveRegion: true,
            ),
          ],
          SizedBox(height: spacing.space1),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: spacing.space1,
            children: <Widget>[
              HiveButton(
                label: l10n.chatCancel,
                variant: HiveButtonVariant.ghost,
                size: HiveButtonSize.small,
                onPressed: widget.notifier.cancelComment,
              ),
              HiveButton(
                key: const Key('chat_review_comment_save'),
                label: l10n.chatReviewCommentAdd,
                size: HiveButtonSize.small,
                onPressed: () => unawaited(
                  widget.notifier.saveComment(quotedCode: widget.quotedCode),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SourceSelector extends StatelessWidget {
  const new({
    required this.selected,
    required this.hasGitRepo,
    required this.onChanged,
  });

  final ChatReviewSource selected;
  final bool? hasGitRepo;
  final ValueChanged<ChatReviewSource> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // Without git only what the chat reported can be reviewed (ADR 0051).
    final sources = <ChatReviewSource>[
      if (hasGitRepo != false) ...<ChatReviewSource>[
        ChatReviewSource.uncommitted,
        ChatReviewSource.branch,
      ],
      ChatReviewSource.thisChat,
    ];
    String labelOf(ChatReviewSource source) => switch (source) {
      ChatReviewSource.uncommitted => l10n.chatReviewSourceUncommitted,
      ChatReviewSource.branch => l10n.chatReviewSourceBranch,
      ChatReviewSource.thisChat => l10n.chatReviewSourceThisChat,
    };
    // A segmented control needs two choices; a single one is only a label.
    if (sources.length == 1) {
      return HiveBadge(label: labelOf(sources.single));
    }
    return HiveSegmentedControl<ChatReviewSource>(
      key: const Key('chat_review_source_toggle'),
      semanticLabel: l10n.chatReviewSourceLabel,
      selected: selected,
      onChanged: onChanged,
      segments: <HiveSegment<ChatReviewSource>>[
        for (final source in sources)
          HiveSegment<ChatReviewSource>(value: source, label: labelOf(source)),
      ],
    );
  }
}

class _PanelHeader extends StatelessWidget {
  const new({
    required this.summary,
    required this.isRefreshing,
    required this.sourceSelector,
    required this.onRefresh,
    required this.onClose,
  });

  final ChatReviewSummary? summary;
  final bool isRefreshing;
  final Widget sourceSelector;
  final VoidCallback onRefresh;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final diffColors = context.hiveDiffColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final hairline = context.hiveElevation.hairline;
    final s = summary;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: spacing.space2,
        vertical: spacing.space1,
      ),
      decoration: BoxDecoration(
        color: colors.surface2,
        border: Border(
          bottom: BorderSide(color: colors.borderSubtle, width: hairline),
        ),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Wrap(
              spacing: spacing.space1,
              runSpacing: spacing.spaceHalf,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Semantics(
                  header: true,
                  child: Text(
                    l10n.chatReviewPanelTitle,
                    style: typography.titleSmall.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                ),
                sourceSelector,
                if (s != null && s.branch != null)
                  HiveBadge(icon: HiveIcons.branch, label: s.branch!),
                if (s != null && s.baseBranch != null)
                  Text(
                    l10n.chatReviewAgainstBase(s.baseBranch!),
                    style: typography.bodySmall.copyWith(
                      color: colors.onSurfaceMuted,
                    ),
                  ),
                if (s != null && s.files.isNotEmpty)
                  Text(
                    l10n.chatReviewFilesCount(s.totalFileCount),
                    style: typography.bodySmall.copyWith(
                      color: colors.onSurfaceMuted,
                    ),
                  ),
                if (s != null &&
                    (s.totalAddedLines > 0 || s.totalRemovedLines > 0))
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        '+${s.totalAddedLines}',
                        style: typography.mono.copyWith(
                          color: diffColors.addedText,
                        ),
                      ),
                      SizedBox(width: spacing.spaceHalf),
                      Text(
                        '-${s.totalRemovedLines}',
                        style: typography.mono.copyWith(
                          color: diffColors.removedText,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          SizedBox(width: spacing.space1),
          HiveTooltip(
            message: l10n.chatReviewRefreshTooltip,
            child: HiveIconButton(
              key: const Key('chat_review_refresh'),
              icon: HiveIcons.refresh,
              size: HiveButtonSize.small,
              loading: isRefreshing,
              semanticLabel: l10n.chatReviewRefreshTooltip,
              onPressed: isRefreshing ? null : onRefresh,
            ),
          ),
          SizedBox(width: spacing.spaceHalf),
          HiveTooltip(
            message: l10n.chatReviewCloseTooltip,
            child: HiveIconButton(
              key: const Key('chat_review_close'),
              icon: HiveIcons.close,
              size: HiveButtonSize.small,
              semanticLabel: l10n.chatReviewCloseTooltip,
              onPressed: onClose,
            ),
          ),
        ],
      ),
    );
  }
}
