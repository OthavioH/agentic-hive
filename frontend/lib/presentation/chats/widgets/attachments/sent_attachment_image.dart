import 'dart:ui' as ui;

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/get_chat_attachment.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Image sent in a chat, fetched from the backend when first drawn and then
/// kept in Flutter's image cache.
@immutable
final class SentAttachmentImage extends ImageProvider<SentAttachmentImage> {
  /// Creates the image of attachment [attachmentId] of chat [chatId].
  const new({
    required this.chatId,
    required this.attachmentId,
    required this._getAttachment,
  });

  /// Chat the image was sent in.
  final String chatId;

  /// Id of the attachment.
  final String attachmentId;

  final GetChatAttachment _getAttachment;

  @override
  Future<SentAttachmentImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<SentAttachmentImage>(this);

  @override
  ImageStreamCompleter loadImage(
    SentAttachmentImage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: _load(decode),
    scale: 1,
    debugLabel: 'attachment $attachmentId',
  );

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    switch (await _getAttachment(chatId, attachmentId)) {
      case Success<Uint8List>(:final value):
        return await decode(await ui.ImmutableBuffer.fromUint8List(value));
      case FailureResult<Uint8List>(:final failure):
        throw StateError(failure.message);
    }
  }

  @override
  bool operator ==(Object other) =>
      other is SentAttachmentImage &&
      other.chatId == chatId &&
      other.attachmentId == attachmentId;

  @override
  int get hashCode => Object.hash(chatId, attachmentId);
}
