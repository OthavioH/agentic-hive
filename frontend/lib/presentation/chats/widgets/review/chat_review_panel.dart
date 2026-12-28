import 'dart:async';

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

/// Resizable review panel displaying uncommitted changes in a chat's folder.
///
/// Designed with clean extension slots for `#617` ([diffActionsBuilder]),
/// `#618` ([sourceSelector]), and `#620` (discard action inside
/// [diffActionsBuilder]).
class ChatReviewPanel extends ConsumerWidget {
  /// Creates a [ChatReviewPanel] for [chatId].
  const new({
    required this.chatId,
    this.sourceSelector,
    this.diffActionsBuilder,
    super.key,
  });

  /// Identifier of the chat whose folder is reviewed.
  final String chatId;

  /// Optional review source switcher slot (`#618`).
  final Widget? sourceSelector;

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
                    sourceSelector: sourceSelector,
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
        summary != null &&
        summary.isGitRepo &&
        !summary.folderMissing &&
        summary.files.isNotEmpty;

    if (state.openFilePath case final openPath? when !hasFileTree) {
      return ChatReviewFilePane(
        path: openPath,
        content: state.fileContent,
        isLoading: state.fileLoading,
        error: state.fileError,
        hasDiffs: false,
        highlightedLine: state.openFileLine,
        onRetry: () => unawaited(notifier.retryFullFile()),
        onClose: notifier.closeFullFile,
      );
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

    if (!summary.gitAvailable) {
      return SingleChildScrollView(
        child: HiveEmptyState(
          key: const Key('chat_review_git_unavailable'),
          icon: HiveIcons.alert,
          title: l10n.chatReviewGitUnavailableTitle,
          message: l10n.chatReviewGitUnavailableMessage,
        ),
      );
    }

    if (!summary.isGitRepo) {
      return SingleChildScrollView(
        child: HiveEmptyState(
          key: const Key('chat_review_no_git'),
          icon: HiveIcons.branch,
          title: l10n.chatReviewNoGitTitle,
          message: l10n.chatReviewNoGitMessage,
        ),
      );
    }

    if (summary.files.isEmpty) {
      return SingleChildScrollView(
        child: HiveEmptyState(
          key: const Key('chat_review_clean'),
          icon: HiveIcons.success,
          title: l10n.chatReviewCleanTitle,
          message: summary.hasCommits
              ? l10n.chatReviewCleanMessage
              : l10n.chatReviewCleanUnbornMessage,
        ),
      );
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
      detailPane = ChatReviewFilePane(
        path: openPath,
        content: state.fileContent,
        isLoading: state.fileLoading,
        error: state.fileError,
        hasDiffs: true,
        highlightedLine: state.openFileLine,
        onRetry: () => unawaited(notifier.retryFullFile()),
        onClose: notifier.closeFullFile,
      );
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

  Widget _buildDiffActions(
    BuildContext context, {
    required ChatReviewFile file,
    required ChatReviewDiffLayout diffLayout,
    required ValueChanged<ChatReviewDiffLayout> onLayoutChanged,
    required VoidCallback onOpenFullFile,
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
        ?extra,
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
  final Widget? sourceSelector;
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
                sourceSelector ??
                    HiveBadge(label: l10n.chatReviewSourceUncommitted),
                if (s != null && s.isGitRepo && s.branch != null)
                  HiveBadge(icon: HiveIcons.branch, label: s.branch!),
                if (s != null && s.isGitRepo && s.files.isNotEmpty)
                  Text(
                    l10n.chatReviewFilesCount(s.totalFileCount),
                    style: typography.bodySmall.copyWith(
                      color: colors.onSurfaceMuted,
                    ),
                  ),
                if (s != null &&
                    s.isGitRepo &&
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
