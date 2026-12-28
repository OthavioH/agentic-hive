import 'dart:convert';
import 'dart:io';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Formats [comments] as a Markdown section for the agent prompt (ADR 0051).
///
/// Returns `''` when [comments] is empty.
String formatReviewCommentsMarkdown(List<ChatReviewComment> comments) {
  if (comments.isEmpty) return '';
  final sections = <String>['## Review comments'];
  for (final comment in comments) {
    final location = _commentLocation(comment);
    final header = '### `${comment.path}` ($location)';
    final quoted = comment.quotedCode;
    if (quoted.isNotEmpty) {
      final fence = _codeFenceFor(quoted);
      sections.add('$header\n$fence\n$quoted\n$fence\n${comment.body}');
    } else {
      sections.add('$header\n${comment.body}');
    }
  }
  return sections.join('\n\n');
}

String _commentLocation(ChatReviewComment comment) {
  final start = comment.startLine;
  if (start == null) return 'file';
  final end = comment.endLine;
  final range = end != null && end > start
      ? 'lines $start-$end'
      : 'line $start';
  return comment.side == ChatReviewCommentSide.oldSide ? '$range, old' : range;
}

String _codeFenceFor(String text) {
  var ticks = 3;
  final matches = RegExp('`+').allMatches(text);
  for (final match in matches) {
    final len = match.end - match.start;
    if (len >= ticks) ticks = len + 1;
  }
  return '`' * ticks;
}

/// Builds the ACP prompt of a turn. Attachments the agent cannot take as
/// content blocks are listed as paths in the text.
Future<({String? text, List<AcpContentBlock> content})> buildChatPrompt({
  required String text,
  required String? agentPrompt,
  required List<(ChatAttachment attachment, String path)> attachments,
  required AcpAgentCapabilities? capabilities,
  List<ChatReviewComment> reviewComments = const <ChatReviewComment>[],
  String? replay,
}) async {
  final content = <AcpContentBlock>[];
  final fallback = <(ChatAttachment attachment, String path)>[];
  final canImage = capabilities?.promptImage ?? false;
  final canEmbedded = capabilities?.promptEmbeddedContext ?? false;

  for (final (att, path) in attachments) {
    final uri = Uri.file(path).toString();
    if (att.kind == ChatAttachmentKind.image && canImage) {
      final bytes = await File(path).readAsBytes();
      content.add(
        AcpImageBlock(
          data: base64Encode(bytes),
          mimeType: att.mimeType,
          uri: uri,
        ),
      );
    } else if (att.mimeType == ChatAttachmentLimits.pdfMimeType &&
        canEmbedded) {
      final bytes = await File(path).readAsBytes();
      content.add(
        AcpBlobResourceBlock(
          uri: uri,
          blob: base64Encode(bytes),
          mimeType: att.mimeType,
        ),
      );
    } else if (att.mimeType == ChatAttachmentLimits.textMimeType &&
        canEmbedded) {
      final fileText = await File(path).readAsString();
      content.add(
        AcpTextResourceBlock(uri: uri, text: fileText, mimeType: att.mimeType),
      );
    } else {
      fallback.add((att, path));
    }
  }

  final fallbackLines = [
    for (final (att, path) in fallback) '- $path (${att.fileName})',
  ].join('\n');
  final fallbackSection =
      '## Chat attachments\n'
      'Open these files with your file-reading tool:\n'
      '$fallbackLines';
  final commentsSection = formatReviewCommentsMarkdown(reviewComments);
  final parts = <String>[
    if (agentPrompt != null && agentPrompt.isNotEmpty) agentPrompt,
    if (replay != null && replay.isNotEmpty) replay,
    if (commentsSection.isNotEmpty) commentsSection,
    if (text.isNotEmpty) text,
    if (fallback.isNotEmpty) fallbackSection,
  ];
  final joined = parts.join('\n\n');
  return (text: joined.isEmpty ? null : joined, content: content);
}
