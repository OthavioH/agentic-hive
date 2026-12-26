import 'dart:convert';
import 'dart:io';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Builds the ACP prompt of a turn. Attachments the agent cannot take as
/// content blocks are listed as paths in the text.
Future<({String? text, List<AcpContentBlock> content})> buildChatPrompt({
  required String text,
  required String? agentPrompt,
  required List<(ChatAttachment attachment, String path)> attachments,
  required AcpAgentCapabilities? capabilities,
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
  final parts = <String>[
    if (agentPrompt != null && agentPrompt.isNotEmpty) agentPrompt,
    if (replay != null && replay.isNotEmpty) replay,
    if (text.isNotEmpty) text,
    if (fallback.isNotEmpty) fallbackSection,
  ];
  final joined = parts.join('\n\n');
  return (text: joined.isEmpty ? null : joined, content: content);
}
