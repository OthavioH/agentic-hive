import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// One subclass per kind of attachment; the first that accepts the type wins.
const List<ChatAttachmentPreview> _previews = <ChatAttachmentPreview>[
  _ImagePreview(),
  _VideoPreview(),
  _FilePreview(),
];

/// How one kind of attachment looks, in the composer and in sent messages.
///
/// Adding a kind means adding a subclass to the list above.
abstract base class ChatAttachmentPreview {
  /// Creates a preview.
  const new();

  /// The preview of files of type [mimeType].
  factory of(String mimeType) =>
      _previews.firstWhere((p) => p.accepts(mimeType));

  /// Whether this preview shows files of type [mimeType].
  bool accepts(String mimeType);

  /// Builds the card. [content] is only read by previews that draw it.
  HiveAttachmentCard card({
    required String fileName,
    required ImageProvider content,
    String removeSemanticLabel = '',
    VoidCallback? onRemoved,
    Key? key,
  });
}

final class _ImagePreview extends ChatAttachmentPreview {
  const new();

  @override
  bool accepts(String mimeType) =>
      ChatAttachmentLimits.imageMimeTypes.contains(mimeType);

  @override
  HiveAttachmentCard card({
    required String fileName,
    required ImageProvider content,
    String removeSemanticLabel = '',
    VoidCallback? onRemoved,
    Key? key,
  }) => HiveAttachmentCard.image(
    key: key,
    fileName: fileName,
    image: content,
    removeSemanticLabel: removeSemanticLabel,
    onRemoved: onRemoved,
  );
}

final class _VideoPreview extends ChatAttachmentPreview {
  const new();

  @override
  bool accepts(String mimeType) => mimeType.startsWith('video/');

  @override
  HiveAttachmentCard card({
    required String fileName,
    required ImageProvider content,
    String removeSemanticLabel = '',
    VoidCallback? onRemoved,
    Key? key,
  }) => HiveAttachmentCard.video(
    key: key,
    fileName: fileName,
    removeSemanticLabel: removeSemanticLabel,
    onRemoved: onRemoved,
  );
}

final class _FilePreview extends ChatAttachmentPreview {
  const new();

  @override
  bool accepts(String mimeType) => true;

  @override
  HiveAttachmentCard card({
    required String fileName,
    required ImageProvider content,
    String removeSemanticLabel = '',
    VoidCallback? onRemoved,
    Key? key,
  }) => HiveAttachmentCard.file(
    key: key,
    fileName: fileName,
    removeSemanticLabel: removeSemanticLabel,
    onRemoved: onRemoved,
  );
}
