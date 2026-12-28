import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/review/chat_review_format.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Displays the selected file's header metadata and unified diff (or binary,
/// empty, truncated, or error notice).
///
/// Accepts an optional [actions] slot so `#617` (side-by-side / full-file
/// toggle) and `#620` (discard one file) can attach controls cleanly.
class ChatReviewDiffPane extends StatelessWidget {
  /// Creates a [ChatReviewDiffPane].
  const new({
    required this.selectedFile,
    required this.diff,
    required this.isLoading,
    required this.error,
    required this.onRetry,
    this.layout = HiveDiffLayout.unified,
    this.actions,
    this.onLineTap,
    this.lineFooterBuilder,
    this.fileCommentEditor,
    super.key,
  });

  /// Selected file entry from the review summary, or `null`.
  final ChatReviewFile? selectedFile;

  /// Loaded diff response for [selectedFile], or `null`.
  final ChatReviewFileDiff? diff;

  /// Whether the diff request is currently in flight.
  final bool isLoading;

  /// Latest diff fetch failure, if any.
  final Failure? error;

  /// Called when the user clicks Retry after a diff load failure.
  final VoidCallback onRetry;

  /// Unified or side-by-side diff layout.
  final HiveDiffLayout layout;

  /// Called when a diff line is activated, to comment on it.
  final void Function(int line, {required bool oldSide, required bool extend})?
  onLineTap;

  /// Content shown below a diff line, such as the comment editor.
  final Widget? Function(int line, {required bool oldSide})? lineFooterBuilder;

  /// Editor of a comment on the whole file, shown above the diff.
  final Widget? fileCommentEditor;

  /// Optional trailing actions slot in the file diff header (`#617`, `#620`).
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final diffColors = context.hiveDiffColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final hairline = context.hiveElevation.hairline;

    final file = selectedFile;
    if (file == null) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(spacing.space2),
          child: Text(
            l10n.chatReviewSelectFile,
            textAlign: TextAlign.center,
            style: typography.body.copyWith(color: colors.onSurfaceMuted),
          ),
        ),
      );
    }

    final statusWord = reviewStatusLabel(l10n, file.status);
    final loadedDiff = diff;
    final oldPath = loadedDiff?.oldPath ?? file.oldPath;
    final addedLines = loadedDiff?.addedLines ?? file.addedLines;
    final removedLines = loadedDiff?.removedLines ?? file.removedLines;
    final isBinary = loadedDiff?.isBinary ?? file.isBinary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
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
          child: LayoutBuilder(
            builder: (context, constraints) {
              final stats = Wrap(
                spacing: spacing.space1,
                runSpacing: spacing.spaceHalf,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  if (file.staged) HiveBadge(label: l10n.chatReviewBadgeStaged),
                  if (isBinary)
                    HiveBadge(label: l10n.chatReviewBadgeBinary)
                  else if (addedLines > 0 || removedLines > 0)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          '+$addedLines',
                          style: typography.mono.copyWith(
                            color: diffColors.addedText,
                          ),
                        ),
                        SizedBox(width: spacing.spaceHalf),
                        Text(
                          '-$removedLines',
                          style: typography.mono.copyWith(
                            color: diffColors.removedText,
                          ),
                        ),
                      ],
                    ),
                ],
              );

              final titleRow = Row(
                children: <Widget>[
                  HiveBadge(
                    label: statusWord,
                    tone: reviewStatusBadgeTone(file.status),
                  ),
                  SizedBox(width: spacing.space1),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        HiveTooltip(
                          message: file.path,
                          child: Text(
                            file.path,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: typography.mono.copyWith(
                              color: colors.onSurface,
                            ),
                          ),
                        ),
                        if (oldPath != null && oldPath != file.path)
                          HiveTooltip(
                            message: oldPath,
                            child: Text(
                              l10n.chatReviewRenamedFrom(oldPath),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: typography.bodySmall.copyWith(
                                color: colors.onSurfaceMuted,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  SizedBox(width: spacing.space1),
                  stats,
                  if (actions != null &&
                      constraints.maxWidth >= spacing.space8 * 10) ...<Widget>[
                    SizedBox(width: spacing.space1),
                    actions!,
                  ],
                ],
              );

              if (actions == null ||
                  constraints.maxWidth >= spacing.space8 * 10) {
                return titleRow;
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  titleRow,
                  SizedBox(height: spacing.space1),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: actions,
                  ),
                ],
              );
            },
          ),
        ),
        ?fileCommentEditor,
        Expanded(child: _buildBody(context, file, loadedDiff)),
      ],
    );
  }

  Widget _buildBody(
    BuildContext context,
    ChatReviewFile file,
    ChatReviewFileDiff? loadedDiff,
  ) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;

    if (isLoading && loadedDiff == null) {
      return Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Semantics(
              label: l10n.chatReviewDiffLoading,
              child: HiveSpinner(
                size: spacing.space2,
                color: colors.onSurfaceMuted,
              ),
            ),
            SizedBox(width: spacing.space1),
            Text(
              l10n.chatReviewDiffLoading,
              style: typography.body.copyWith(color: colors.onSurfaceMuted),
            ),
          ],
        ),
      );
    }

    if (error != null && loadedDiff == null) {
      return SingleChildScrollView(
        child: HiveEmptyState(
          compact: true,
          icon: HiveIcons.alert,
          title: l10n.chatReviewDiffLoadErrorTitle,
          message: error!.message,
          action: HiveButton(
            label: l10n.chatReviewRetry,
            variant: HiveButtonVariant.secondary,
            size: HiveButtonSize.small,
            onPressed: onRetry,
          ),
        ),
      );
    }

    if (loadedDiff == null) {
      return const SizedBox.shrink();
    }

    if (loadedDiff.isBinary) {
      final oldSize = loadedDiff.oldSizeBytes;
      final newSize = loadedDiff.newSizeBytes;
      final String? sizeDetail;
      if (oldSize != null && newSize != null) {
        sizeDetail = l10n.chatReviewBinarySizes(
          formatReviewBytes(oldSize),
          formatReviewBytes(newSize),
        );
      } else if (newSize != null) {
        sizeDetail = formatReviewBytes(newSize);
      } else if (oldSize != null) {
        sizeDetail = formatReviewBytes(oldSize);
      } else {
        sizeDetail = null;
      }

      return SingleChildScrollView(
        child: HiveEmptyState(
          key: const Key('chat_review_binary_notice'),
          icon: HiveIcons.file,
          title: l10n.chatReviewBinaryTitle,
          message: sizeDetail == null
              ? l10n.chatReviewBinaryMessage
              : '${l10n.chatReviewBinaryMessage}\n$sizeDetail',
        ),
      );
    }

    final notice = loadedDiff.notice;
    if (loadedDiff.unifiedDiff.isEmpty) {
      if (notice != null && notice.isNotEmpty) {
        return SingleChildScrollView(
          child: HiveEmptyState(
            compact: true,
            icon: HiveIcons.info,
            title: file.path,
            message: notice,
          ),
        );
      }
      final String emptyMessage;
      if (loadedDiff.status == ChatReviewFileStatus.renamed &&
          loadedDiff.oldPath != null) {
        emptyMessage = l10n.chatReviewRenamedNoChanges(loadedDiff.oldPath!);
      } else if (loadedDiff.status == ChatReviewFileStatus.untracked ||
          loadedDiff.status == ChatReviewFileStatus.added) {
        emptyMessage = l10n.chatReviewEmptyFile;
      } else {
        emptyMessage = l10n.chatReviewNoDiffContent;
      }
      return SingleChildScrollView(
        child: HiveEmptyState(
          compact: true,
          icon: HiveIcons.file,
          title: emptyMessage,
        ),
      );
    }

    final document = HiveDiffDocument.fromUnifiedDiff(loadedDiff.unifiedDiff);
    final diffView = HiveDiffView(
      key: ValueKey<String>(
        'review_diff:${loadedDiff.path}:${layout.name}:'
        '${loadedDiff.unifiedDiff.hashCode}',
      ),
      document: document,
      layout: layout,
      path: loadedDiff.path,
      onLineTap: onLineTap,
      lineFooterBuilder: lineFooterBuilder,
      labels: HiveDiffLabels(
        semanticLabel: l10n.chatReviewDiffRegionLabel,
        addedLine: l10n.chatReviewDiffAddedLine,
        removedLine: l10n.chatReviewDiffRemovedLine,
        empty: l10n.chatReviewNoDiffContent,
        truncated: l10n.chatReviewDiffTruncated,
      ),
    );

    if (notice == null || notice.isEmpty) {
      return diffView;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: EdgeInsets.all(spacing.space1),
          child: HiveBanner(
            key: const Key('chat_review_diff_notice'),
            tone: HiveFeedbackTone.warning,
            density: HiveBannerDensity.compact,
            title: notice,
          ),
        ),
        Expanded(child: diffView),
      ],
    );
  }
}
