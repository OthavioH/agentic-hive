import 'dart:ui' as ui;

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/get_tool_call_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Image read or returned by a tool call in a chat, fetched from the backend
/// when first drawn and kept in Flutter's image cache.
@immutable
final class ToolCallImageProvider extends ImageProvider<ToolCallImageProvider> {
  /// Creates the provider for image [imageId] on tool call block [blockId] of
  /// chat [chatId].
  const new({
    required this.chatId,
    required this.blockId,
    required this.imageId,
    required this._getToolCallImage,
  });

  /// Chat that owns the tool call.
  final String chatId;

  /// Persisted tool call block id.
  final String blockId;

  /// Image identifier inside the tool call block.
  final String imageId;

  final GetToolCallImage _getToolCallImage;

  @override
  Future<ToolCallImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<ToolCallImageProvider>(this);

  @override
  ImageStreamCompleter loadImage(
    ToolCallImageProvider key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: _load(decode),
    scale: 1,
    debugLabel: 'tool image $blockId/$imageId',
  );

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    switch (await _getToolCallImage(chatId, blockId, imageId)) {
      case Success<Uint8List>(:final value):
        return await decode(await ui.ImmutableBuffer.fromUint8List(value));
      case FailureResult<Uint8List>(:final failure):
        throw StateError(failure.message);
    }
  }

  @override
  bool operator ==(Object other) =>
      other is ToolCallImageProvider &&
      other.chatId == chatId &&
      other.blockId == blockId &&
      other.imageId == imageId;

  @override
  int get hashCode => Object.hash(chatId, blockId, imageId);
}
