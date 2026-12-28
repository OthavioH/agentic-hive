import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_frontend/core/attachments/attachment_input_source.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/runs/run_attachment_drafts.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:nativeapi/nativeapi.dart' as na;
import 'package:path/path.dart' as p;

/// Decodes a base64 string (raw or `data:<mime>;base64,...`) returned by
/// `na.Image.toBase64()`.
@visibleForTesting
Uint8List? decodeClipboardImageBase64(String? value) {
  if (value == null || value.isEmpty) return null;
  var payload = value.trim();
  if (payload.startsWith('data:')) {
    final commaIndex = payload.indexOf(',');
    if (commaIndex == -1) return null;
    final header = payload.substring(0, commaIndex).toLowerCase();
    if (!header.contains(';base64')) return null;
    payload = payload.substring(commaIndex + 1);
  }
  if (payload.isEmpty) return null;
  // On Windows, nativeapi (up to 0.6.4) cuts the last character. The image is
  // always a PNG, whose last bytes are fixed, so that character is known.
  if (payload.length % 4 == 3) {
    payload += payload.endsWith('QmC') ? 'C' : '=';
  }
  try {
    return base64Decode(payload);
  } on FormatException {
    return null;
  }
}

/// `nativeapi`-backed [AttachmentInputSource] for Windows, Linux, and macOS.
final class NativeAttachmentInputSource implements AttachmentInputSource {
  /// Creates a source reading [_clipboard].
  new({this._clipboard = na.Clipboard.instance});

  final na.Clipboard _clipboard;

  late final StreamController<AttachmentDropEvent> _controller =
      StreamController<AttachmentDropEvent>.broadcast(
        onListen: _ensureDropTarget,
      );

  na.DropTarget? _dropTarget;
  na.ListenerId? _listenerId;
  bool _dropInitAttempted = false;
  bool _disposed = false;

  @override
  Future<Result<List<RunAttachmentCandidate>>> readClipboard({
    required String Function() imageName,
  }) async {
    const nothing = Success(<RunAttachmentCandidate>[]);
    if (_disposed) return nothing;
    na.Image? image;
    try {
      if (!_clipboard.isSupported()) return nothing;
      // Before the text: file managers on Linux and macOS also copy the names.
      if (_clipboard.hasFilePaths()) {
        final paths = await _clipboard.readFilePathsAsync();
        if (paths.isNotEmpty) return Success(await readCandidates(paths));
      }
      if (_clipboard.hasText() || !_clipboard.hasImage()) return nothing;
      image = await _clipboard.readImageAsync();
      final bytes = decodeClipboardImageBase64(image?.toBase64());
      if (bytes == null) {
        return const FailureResult(
          UnexpectedFailure('The clipboard image could not be decoded.'),
        );
      }
      return Success(<RunAttachmentCandidate>[
        RunAttachmentCandidate(
          fileName: imageName(),
          sizeBytes: bytes.length,
          bytes: bytes,
        ),
      ]);
    } on Object catch (error) {
      return FailureResult(
        UnexpectedFailure('The clipboard could not be read.', cause: error),
      );
    } finally {
      image?.dispose();
    }
  }

  @override
  Future<List<RunAttachmentCandidate>> pickFiles() async {
    if (_disposed) return const <RunAttachmentCandidate>[];
    final files = await openFiles();
    if (files.isEmpty) return const <RunAttachmentCandidate>[];
    return await readCandidates([for (final file in files) file.path]);
  }

  @override
  Stream<AttachmentDropEvent> get drops => _controller.stream;

  void _ensureDropTarget() {
    if (_disposed || _dropTarget != null || _dropInitAttempted) return;
    _dropInitAttempted = true;
    try {
      if (!na.DropTarget.isSupported()) return;
      final window = na.WindowManager.instance.getCurrent();
      final target = na.DropTarget.create(window);
      if (target == null) return;
      _dropTarget = target;
      _listenerId = target.addListener(_onDropEvent);
    } on Object {
      // Native drop target unavailable (e.g. headless environment).
    }
  }

  void _onDropEvent(na.DropTargetEvent event) {
    if (_disposed || _controller.isClosed) return;
    switch (event) {
      case na.DropTargetEnteredEvent():
        _controller.add(AttachmentDragEntered());
      case na.DropTargetExitedEvent():
        _controller.add(AttachmentDragExited());
      case na.DropTargetDroppedEvent(:final filePaths):
        unawaited(_handleDropped(filePaths));
      case na.DropTargetMovedEvent():
        break;
    }
  }

  Future<void> _handleDropped(List<String> filePaths) async {
    final candidates = await readCandidates(filePaths);
    if (_disposed || _controller.isClosed) return;
    _controller.add(AttachmentFilesDropped(candidates));
  }

  /// Reads [filePaths] into [RunAttachmentCandidate]s, recording `path` for
  /// every readable file and skipping `bytes` when a file exceeds
  /// [RunAttachmentLimits.maxBytesEach] or cannot be read.
  @visibleForTesting
  Future<List<RunAttachmentCandidate>> readCandidates(
    List<String> filePaths,
  ) async {
    final candidates = <RunAttachmentCandidate>[];
    for (final path in filePaths) {
      final fileName = p.basename(path);
      try {
        final file = File(path);
        final sizeBytes = await file.length();
        final bytes = sizeBytes <= RunAttachmentLimits.maxBytesEach
            ? await file.readAsBytes()
            : null;
        candidates.add(
          RunAttachmentCandidate(
            fileName: fileName,
            sizeBytes: sizeBytes,
            bytes: bytes,
            path: path,
          ),
        );
      } on Object {
        candidates.add(
          RunAttachmentCandidate(fileName: fileName, sizeBytes: 0, bytes: null),
        );
      }
    }
    return candidates;
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final listenerId = _listenerId;
    _listenerId = null;
    if (listenerId != null) {
      _dropTarget?.removeListener(listenerId);
    }
    _dropTarget?.dispose();
    _dropTarget = null;
    await _controller.close();
  }
}
