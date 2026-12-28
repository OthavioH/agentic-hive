import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';

/// Single-letter status code shown in compact file tree badges.
String reviewStatusCode(ChatReviewFileStatus status) => switch (status) {
  ChatReviewFileStatus.modified => 'M',
  ChatReviewFileStatus.added => 'A',
  ChatReviewFileStatus.deleted => 'D',
  ChatReviewFileStatus.renamed => 'R',
  ChatReviewFileStatus.untracked => 'U',
};

/// Full localized status word for screen readers, tooltips, and diff headers.
String reviewStatusLabel(AppLocalizations l10n, ChatReviewFileStatus status) =>
    switch (status) {
      ChatReviewFileStatus.modified => l10n.chatReviewStatusModified,
      ChatReviewFileStatus.added => l10n.chatReviewStatusAdded,
      ChatReviewFileStatus.deleted => l10n.chatReviewStatusDeleted,
      ChatReviewFileStatus.renamed => l10n.chatReviewStatusRenamed,
      ChatReviewFileStatus.untracked => l10n.chatReviewStatusUntracked,
    };

/// [HiveBadgeTone] associated with [status].
HiveBadgeTone reviewStatusBadgeTone(ChatReviewFileStatus status) =>
    switch (status) {
      ChatReviewFileStatus.modified => HiveBadgeTone.warning,
      ChatReviewFileStatus.added ||
      ChatReviewFileStatus.untracked => HiveBadgeTone.success,
      ChatReviewFileStatus.deleted => HiveBadgeTone.danger,
      ChatReviewFileStatus.renamed => HiveBadgeTone.info,
    };

/// Formats a byte count concisely for binary file notices.
String formatReviewBytes(int bytes) {
  if (bytes >= 1024 * 1024) {
    final value = bytes / (1024 * 1024);
    final formatted = value >= 10
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(1);
    return '$formatted MiB';
  }
  if (bytes >= 1024) {
    final value = bytes / 1024;
    final formatted = value >= 10
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(1);
    return '$formatted KiB';
  }
  return '$bytes B';
}

/// `path:12-14 · text`, the one-line form of a review comment.
String reviewCommentLabel(ChatReviewComment comment) {
  final start = comment.startLine;
  final end = comment.endLine;
  final lines = start == null
      ? ''
      : end == null
      ? ':$start'
      : ':$start-$end';
  return '${comment.path}$lines · ${comment.body}';
}

/// Line a comment card opens the full file at. A removed-side line number has
/// no place in the current file, so such a card opens the top of the file.
int? reviewCommentFileLine(ChatReviewComment comment) =>
    comment.side == ChatReviewCommentSide.newSide ? comment.startLine : null;
