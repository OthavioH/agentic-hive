import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_frontend/core/attachments/native_attachment_input_source.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/runs/run_attachment_drafts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nativeapi/nativeapi.dart' as na;
import 'package:path/path.dart' as p;

void main() {
  group('decodeClipboardImageBase64', () {
    test('decodes a data URL with base64 prefix', () {
      final bytes = <int>[0x89, 0x50, 0x4E, 0x47];
      final encoded = 'data:image/png;base64,${base64Encode(bytes)}';

      expect(decodeClipboardImageBase64(encoded), bytes);
    });

    test('decodes raw base64 without data URL prefix', () {
      final bytes = <int>[0xFF, 0xD8, 0xFF, 0xE0];
      final encoded = base64Encode(bytes);

      expect(decodeClipboardImageBase64(encoded), bytes);
    });

    test('restores the last character the Windows library cuts', () {
      for (final head in <List<int>>[
        <int>[],
        <int>[1],
        <int>[1, 2],
      ]) {
        final bytes = <int>[...head, 0xAE, 0x42, 0x60, 0x82];
        final encoded = base64Encode(bytes);

        expect(
          decodeClipboardImageBase64(encoded.substring(0, encoded.length - 1)),
          bytes,
        );
      }
    });

    test('returns null on null, empty, or invalid base64', () {
      expect(decodeClipboardImageBase64(null), isNull);
      expect(decodeClipboardImageBase64(''), isNull);
      expect(decodeClipboardImageBase64('not-valid-base64!!!'), isNull);
    });
  });

  group('NativeAttachmentInputSource.readClipboard', () {
    const png =
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwAD'
        'hgGAWjR9awAAAABJRU5ErkJggg==';

    Future<Result<List<RunAttachmentCandidate>>> read(na.Clipboard clipboard) {
      final source = NativeAttachmentInputSource(clipboard: clipboard);
      addTearDown(source.dispose);
      return source.readClipboard(imageName: () => 'Pasted image 1.png');
    }

    List<RunAttachmentCandidate> filesOf(
      Result<List<RunAttachmentCandidate>> result,
    ) => (result as Success<List<RunAttachmentCandidate>>).value;

    test('attaches an image encoded by the native library', () async {
      final files = filesOf(
        await read(_FakeClipboard(image: na.Image.fromBase64(png))),
      );

      expect(files.single.fileName, 'Pasted image 1.png');
      expect(sniffImageMimeType(files.single.bytes!), 'image/png');
    });

    test('leaves the clipboard to the text field when it has text', () async {
      final result = await read(
        _FakeClipboard(text: true, image: na.Image.fromBase64(png)),
      );

      expect(filesOf(result), isEmpty);
    });

    test('attaches copied files even when their names come as text', () async {
      final dir = Directory.systemTemp.createTempSync('hive_native_clip_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final paths = <String>[
        for (final name in <String>['a.txt', 'b.txt'])
          (File(p.join(dir.path, name))..writeAsStringSync(name)).path,
      ];

      final files = filesOf(
        await read(_FakeClipboard(text: true, paths: paths)),
      );

      expect(files.map((f) => f.fileName), <String>['a.txt', 'b.txt']);
    });

    test('fails when the image cannot be read', () async {
      expect(
        await read(_FakeClipboard(imageError: StateError('busy'))),
        isA<FailureResult<List<RunAttachmentCandidate>>>(),
      );
    });
  });

  group('NativeAttachmentInputSource.readCandidates', () {
    test(
      'reads valid files with path, skips bytes over 10 MiB, and clears path '
      'for missing files',
      () async {
        final dir = Directory.systemTemp.createTempSync('hive_native_att_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final txtPath = p.join(dir.path, 'note.txt');
        File(txtPath).writeAsStringSync('hello');
        final bigPath = p.join(dir.path, 'big.mp4');
        File(bigPath).openSync(mode: FileMode.write)
          ..truncateSync(11 * 1024 * 1024)
          ..closeSync();
        final missingPath = p.join(dir.path, 'missing.txt');

        final source = NativeAttachmentInputSource();
        addTearDown(source.dispose);

        final candidates = await source.readCandidates([
          txtPath,
          bigPath,
          missingPath,
        ]);
        expect(candidates, hasLength(3));
        expect(candidates[0].fileName, 'note.txt');
        expect(candidates[0].sizeBytes, 5);
        expect(candidates[0].bytes, utf8.encode('hello'));
        expect(candidates[0].path, txtPath);
        expect(candidates[1].fileName, 'big.mp4');
        expect(candidates[1].sizeBytes, 11 * 1024 * 1024);
        expect(candidates[1].bytes, isNull);
        expect(candidates[1].path, bigPath);
        expect(candidates[2].fileName, 'missing.txt');
        expect(candidates[2].bytes, isNull);
        expect(candidates[2].path, isNull);
      },
    );
  });
}

final class _FakeClipboard implements na.Clipboard {
  new({
    this.text = false,
    this.image,
    this.imageError,
    this.paths = const <String>[],
  });

  final bool text;
  final na.Image? image;
  final Error? imageError;
  final List<String> paths;

  @override
  bool isSupported() => true;

  @override
  bool hasText() => text;

  @override
  bool hasImage() => image != null || imageError != null;

  @override
  bool hasFilePaths() => paths.isNotEmpty;

  @override
  Future<na.Image?> readImageAsync() async {
    if (imageError case final error?) throw error;
    return image;
  }

  @override
  Future<List<String>> readFilePathsAsync() async => paths;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
