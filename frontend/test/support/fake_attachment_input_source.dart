import 'dart:async';
import 'dart:typed_data';

import 'package:agentic_hive_frontend/core/attachments/attachment_input_source.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/runs/run_attachment_drafts.dart';

/// In-memory [AttachmentInputSource] fake for widget tests.
final class FakeAttachmentInputSource implements AttachmentInputSource {
  final StreamController<AttachmentDropEvent> _controller =
      StreamController<AttachmentDropEvent>.broadcast();

  /// Image returned by [readClipboard] when there are no [clipboardFiles].
  Uint8List? clipboardImage;

  /// Copied files returned by [readClipboard].
  List<RunAttachmentCandidate> clipboardFiles =
      const <RunAttachmentCandidate>[];

  /// Failure returned by [readClipboard] instead of any content.
  Failure? clipboardFailure;

  /// Candidates returned by [pickFiles].
  List<RunAttachmentCandidate> pickedFiles = const <RunAttachmentCandidate>[];

  /// Emits [event] onto [drops].
  void emit(AttachmentDropEvent event) {
    if (!_controller.isClosed) {
      _controller.add(event);
    }
  }

  @override
  Future<Result<List<RunAttachmentCandidate>>> readClipboard({
    required String Function() imageName,
  }) async {
    if (clipboardFailure case final failure?) return FailureResult(failure);
    final image = clipboardImage;
    return Success(<RunAttachmentCandidate>[
      ...clipboardFiles,
      if (clipboardFiles.isEmpty && image != null)
        RunAttachmentCandidate(
          fileName: imageName(),
          sizeBytes: image.length,
          bytes: image,
        ),
    ]);
  }

  @override
  Future<List<RunAttachmentCandidate>> pickFiles() async => pickedFiles;

  @override
  Stream<AttachmentDropEvent> get drops => _controller.stream;

  @override
  Future<void> dispose() => _controller.close();
}
