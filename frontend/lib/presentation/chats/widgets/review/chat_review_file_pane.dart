import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/review/chat_review_format.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Displays the full contents of a single file inside the chat review panel.
class ChatReviewFilePane extends StatelessWidget {
  /// Creates a [ChatReviewFilePane].
  const new({
    required this.path,
    required this.content,
    required this.isLoading,
    required this.error,
    required this.hasDiffs,
    required this.onRetry,
    required this.onClose,
    this.highlightedLine,
    this.onLineTap,
    this.lineFooterBuilder,
    this.onCommentFile,
    this.fileCommentEditor,
    super.key,
  });

  /// Normalized POSIX path relative to the chat folder.
  final String path;

  /// Loaded file content response, or `null` while loading or failed.
  final ChatReviewFileContent? content;

  /// Whether the file request is currently in flight.
  final bool isLoading;

  /// Latest fetch failure, if any.
  final Failure? error;

  /// Whether there is an active diff tree to return to ("Back to diff" vs
  /// "Close file").
  final bool hasDiffs;

  /// Optional 1-based line number to highlight and scroll toward.
  final int? highlightedLine;

  /// Called when the user retries after an error.
  final VoidCallback onRetry;

  /// Called when the user closes the full-file view.
  final VoidCallback onClose;

  /// Called when a line is activated, to comment on it.
  final void Function(int line, {required bool extend})? onLineTap;

  /// Content shown below a line, such as the comment editor.
  final Widget? Function(int line)? lineFooterBuilder;

  /// Called when the user comments on the whole file.
  final VoidCallback? onCommentFile;

  /// Editor of a comment on the whole file, shown above the content.
  final Widget? fileCommentEditor;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final hairline = context.hiveElevation.hairline;
    final loaded = content;

    return Column(
      key: const Key('chat_review_file_pane'),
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
          child: Row(
            children: <Widget>[
              HiveIcon(
                HiveIcons.file,
                size: spacing.space2,
                color: colors.onSurfaceMuted,
              ),
              SizedBox(width: spacing.space1),
              Expanded(
                child: HiveTooltip(
                  message: path,
                  child: Text(
                    path,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: typography.mono.copyWith(color: colors.onSurface),
                  ),
                ),
              ),
              SizedBox(width: spacing.space1),
              Wrap(
                spacing: spacing.space1,
                runSpacing: spacing.spaceHalf,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  if (loaded != null && loaded.isBinary)
                    HiveBadge(label: l10n.chatReviewBadgeBinary)
                  else if (loaded != null && loaded.lineCount > 0)
                    HiveBadge(
                      label: l10n.chatReviewFileLinesCount(loaded.lineCount),
                    ),
                  if (onCommentFile != null)
                    HiveButton(
                      key: const Key('chat_review_comment_file_full'),
                      label: l10n.chatReviewCommentFile,
                      variant: HiveButtonVariant.ghost,
                      size: HiveButtonSize.small,
                      onPressed: onCommentFile,
                    ),
                  HiveButton(
                    key: const Key('chat_review_close_full_file'),
                    label: hasDiffs
                        ? l10n.chatReviewBackToDiff
                        : l10n.chatReviewCloseFile,
                    variant: HiveButtonVariant.secondary,
                    size: HiveButtonSize.small,
                    onPressed: onClose,
                  ),
                ],
              ),
            ],
          ),
        ),
        ?fileCommentEditor,
        Expanded(child: _buildBody(context, loaded)),
      ],
    );
  }

  Widget _buildBody(BuildContext context, ChatReviewFileContent? loaded) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;

    if (isLoading && loaded == null) {
      return Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Semantics(
              label: l10n.chatReviewFileLoading,
              child: HiveSpinner(
                size: spacing.space2,
                color: colors.onSurfaceMuted,
              ),
            ),
            SizedBox(width: spacing.space1),
            Text(
              l10n.chatReviewFileLoading,
              style: typography.body.copyWith(color: colors.onSurfaceMuted),
            ),
          ],
        ),
      );
    }

    if (error != null && loaded == null) {
      return SingleChildScrollView(
        child: HiveEmptyState(
          key: const Key('chat_review_file_error'),
          compact: true,
          icon: HiveIcons.alert,
          title: l10n.chatReviewFileLoadErrorTitle,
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

    if (loaded == null) {
      return const SizedBox.shrink();
    }

    if (loaded.isBinary) {
      final size = loaded.sizeBytes;
      return SingleChildScrollView(
        child: HiveEmptyState(
          key: const Key('chat_review_file_binary'),
          icon: HiveIcons.file,
          title: l10n.chatReviewBinaryTitle,
          message: size == null
              ? l10n.chatReviewBinaryMessage
              : '${l10n.chatReviewBinaryMessage}\n${formatReviewBytes(size)}',
        ),
      );
    }

    if (loaded.content.isEmpty) {
      return SingleChildScrollView(
        child: HiveEmptyState(
          key: const Key('chat_review_file_empty'),
          compact: true,
          icon: HiveIcons.file,
          title: l10n.chatReviewFileEmpty,
        ),
      );
    }

    final viewer = HiveFileViewer(
      key: ValueKey<String>(
        'review_file:$path:${highlightedLine ?? 0}:${loaded.content.hashCode}',
      ),
      content: loaded.content,
      path: path,
      highlightedLine: highlightedLine,
      onLineTap: onLineTap,
      lineFooterBuilder: lineFooterBuilder,
      semanticLabel: l10n.chatReviewFileRegionLabel,
      emptyLabel: l10n.chatReviewFileEmpty,
    );

    final notice = loaded.notice;
    if (notice == null || notice.isEmpty) {
      return viewer;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: EdgeInsets.all(spacing.space1),
          child: HiveBanner(
            key: const Key('chat_review_file_notice'),
            tone: HiveFeedbackTone.warning,
            density: HiveBannerDensity.compact,
            title: notice,
          ),
        ),
        Expanded(child: viewer),
      ],
    );
  }
}
