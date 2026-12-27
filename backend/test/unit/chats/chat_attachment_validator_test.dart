import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_attachment_validator.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  final pngBytes = Uint8List.fromList([
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    0x00,
    0x00,
    0x00,
    0x0D,
  ]);
  final jpegBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);
  final gifBytes = Uint8List.fromList(utf8.encode('GIF89a\x01\x00\x01\x00'));
  final webpBytes = Uint8List.fromList([
    ...utf8.encode('RIFF'),
    0x00,
    0x00,
    0x00,
    0x00,
    ...utf8.encode('WEBP'),
    0x56,
    0x50,
    0x38,
    0x20,
  ]);
  final pdfBytes = Uint8List.fromList([
    ...utf8.encode('%PDF-1.7\n'),
    0x25,
    0xE2,
    0xE3,
    0xCF,
    0xD3,
  ]);
  final txtBytes = Uint8List.fromList(utf8.encode('hello chat\nline 2'));
  final bomTxtBytes = Uint8List.fromList([
    0xEF,
    0xBB,
    0xBF,
    ...utf8.encode('bom text'),
  ]);

  ChatAttachmentPayload payload(
    String fileName,
    String mimeType,
    Uint8List bytes,
  ) => ChatAttachmentPayload(
    fileName: fileName,
    mimeType: mimeType,
    data: base64Encode(bytes),
  );

  group('decodeChatAttachments', () {
    test('returns empty list for empty payloads', () {
      expect(decodeChatAttachments(const []).valueOrNull, isEmpty);
    });

    test('accepts png, jpeg, webp, gif, pdf, and utf8 text '
        '(including odd ext & BOM)', () {
      final result = decodeChatAttachments([
        payload('a.png', 'image/png', pngBytes),
        payload('b.jpg', 'image/jpeg', jpegBytes),
        payload('c.webp', 'image/webp', webpBytes),
        payload('d.gif', 'image/gif', gifBytes),
        payload('doc.pdf', 'application/pdf', pdfBytes),
        payload('app.log', 'text/plain', txtBytes),
        payload('notes.md', 'text/plain', bomTxtBytes),
      ]);

      expect(result, isA<Success<List<DecodedChatAttachment>>>());
      final decoded = result.valueOrNull!;
      expect(decoded, hasLength(7));
      expect(decoded[0].kind, ChatAttachmentKind.image);
      expect(decoded[0].extension, 'png');
      expect(decoded[1].kind, ChatAttachmentKind.image);
      expect(decoded[1].extension, 'jpg');
      expect(decoded[2].kind, ChatAttachmentKind.image);
      expect(decoded[2].extension, 'webp');
      expect(decoded[3].kind, ChatAttachmentKind.image);
      expect(decoded[3].extension, 'gif');
      expect(decoded[4].kind, ChatAttachmentKind.document);
      expect(decoded[4].extension, 'pdf');
      expect(decoded[5].kind, ChatAttachmentKind.document);
      expect(decoded[5].extension, 'txt');
      expect(decoded[6].kind, ChatAttachmentKind.document);
      expect(decoded[6].extension, 'txt');
    });

    test('rejects unsupported declared mimeType', () {
      final result = decodeChatAttachments([
        payload('a.zip', 'application/zip', Uint8List.fromList([0x50, 0x4B])),
      ]);
      expect(
        result,
        isA<FailureResult<List<DecodedChatAttachment>>>().having(
          (f) => f.failure,
          'failure',
          isA<ValidationFailure>(),
        ),
      );
    });

    test('rejects invalid base64 and empty bytes', () {
      final badB64 = decodeChatAttachments([
        const ChatAttachmentPayload(
          fileName: 'a.txt',
          mimeType: 'text/plain',
          data: 'not-valid-base64!!!',
        ),
      ]);
      expect(badB64, isA<FailureResult<List<DecodedChatAttachment>>>());

      final empty = decodeChatAttachments([
        payload('empty.txt', 'text/plain', Uint8List(0)),
      ]);
      expect(empty, isA<FailureResult<List<DecodedChatAttachment>>>());
    });

    test(
      'rejects zip/exe/invalid UTF-8 bytes even when declared text/plain',
      () {
        final zipBytes = Uint8List.fromList([
          0x50,
          0x4B,
          0x03,
          0x04,
          0xFF,
          0xFE,
        ]);
        final invalidUtf8 = Uint8List.fromList([0xC3, 0x28]);
        final exeBytes = Uint8List.fromList([0x4D, 0x5A, 0x90, 0x00, 0xFF]);

        for (final bytes in [zipBytes, invalidUtf8, exeBytes]) {
          final result = decodeChatAttachments([
            payload('bad.txt', 'text/plain', bytes),
          ]);
          expect(
            result,
            isA<FailureResult<List<DecodedChatAttachment>>>().having(
              (f) => f.failure,
              'failure',
              isA<ValidationFailure>(),
            ),
          );
        }
      },
    );

    test('rejects when detected mime differs from declared mime', () {
      final pngAsText = decodeChatAttachments([
        payload('disguised.txt', 'text/plain', pngBytes),
      ]);
      expect(
        pngAsText,
        isA<FailureResult<List<DecodedChatAttachment>>>().having(
          (f) => f.failure.message,
          'message',
          contains('does not match its declared type'),
        ),
      );

      final txtAsPng = decodeChatAttachments([
        payload('fake.png', 'image/png', txtBytes),
      ]);
      expect(
        txtAsPng,
        isA<FailureResult<List<DecodedChatAttachment>>>().having(
          (f) => f.failure.message,
          'message',
          contains('does not match its declared type'),
        ),
      );
    });

    test('enforces count > 10, each > 10 MiB, and total > 25 MiB', () {
      final overCount = decodeChatAttachments([
        for (var i = 0; i < 11; i++) payload('$i.txt', 'text/plain', txtBytes),
      ]);
      expect(overCount, isA<FailureResult<List<DecodedChatAttachment>>>());

      final exact10Mib = Uint8List(ChatAttachmentLimits.maxBytesEach)
        ..fillRange(0, ChatAttachmentLimits.maxBytesEach, 0x61);
      expect(
        decodeChatAttachments([payload('exact.txt', 'text/plain', exact10Mib)]),
        isA<Success<List<DecodedChatAttachment>>>(),
      );

      final over10Mib = Uint8List(ChatAttachmentLimits.maxBytesEach + 1)
        ..fillRange(0, ChatAttachmentLimits.maxBytesEach + 1, 0x61);
      expect(
        decodeChatAttachments([payload('big.txt', 'text/plain', over10Mib)]),
        isA<FailureResult<List<DecodedChatAttachment>>>(),
      );

      final nineMib = Uint8List(9 * 1024 * 1024)
        ..fillRange(0, 9 * 1024 * 1024, 0x61);
      final overTotal = decodeChatAttachments([
        payload('1.txt', 'text/plain', nineMib),
        payload('2.txt', 'text/plain', nineMib),
        payload('3.txt', 'text/plain', nineMib),
      ]);
      expect(overTotal, isA<FailureResult<List<DecodedChatAttachment>>>());
    });
  });

  group('prepareChatAttachments and disk validation', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('hive_chat_att_val_');
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('rejects missing mimeType on inline payload, both data and path, '
        'neither data nor path, and null bytes', () {
      expect(
        prepareChatAttachments([
          ChatAttachmentPayload(
            fileName: 'a.txt',
            data: base64Encode(txtBytes),
          ),
        ]).failureOrNull,
        isA<ValidationFailure>(),
      );
      expect(
        prepareChatAttachments([
          ChatAttachmentPayload(
            fileName: 'a.txt',
            mimeType: 'text/plain',
            data: base64Encode(txtBytes),
            path: p.join(tempDir.path, 'a.txt'),
          ),
        ]).failureOrNull,
        isA<ValidationFailure>(),
      );
      expect(
        prepareChatAttachments(const [ChatAttachmentPayload(fileName: 'a.txt')])
            .failureOrNull,
        isA<ValidationFailure>(),
      );
      expect(
        prepareChatAttachments([
          ChatAttachmentPayload(
            fileName: 'bad\x00.txt',
            mimeType: 'text/plain',
            data: base64Encode(txtBytes),
          ),
        ]).failureOrNull,
        isA<ValidationFailure>(),
      );
    });

    test('validates disk paths and rejects relative, traversal, device, '
        'missing, directory, and symlink paths', () {
      final filePath = p.join(tempDir.path, 'clip.mp4');
      File(filePath).writeAsBytesSync([0x00, 0x00, 0x00, 0x18, 0xFF]);

      final ok = prepareChatAttachments([
        ChatAttachmentPayload(fileName: '', path: filePath),
      ]);
      final diskItem = ok.valueOrNull!.single as DiskChatAttachment;
      expect(diskItem.fileName, 'clip.mp4');
      expect(diskItem.path, filePath);

      expect(
        validateChatAttachmentPath('', index: 1).failureOrNull,
        isA<ValidationFailure>(),
      );
      expect(
        validateChatAttachmentPath('relative/file.txt', index: 1).failureOrNull,
        isA<ValidationFailure>(),
      );
      expect(
        validateChatAttachmentPath(
          p.join(tempDir.path, '..', 'escape.txt'),
          index: 1,
        ).failureOrNull,
        isA<ValidationFailure>(),
      );
      expect(
        validateChatAttachmentPath(
          r'\\.\CON',
          index: 1,
          pathContext: p.Context(style: p.Style.windows),
        ).failureOrNull,
        isA<ValidationFailure>(),
      );
      expect(
        validateChatAttachmentPath(
          p.join(tempDir.path, 'missing.mp4'),
          index: 1,
        ).failureOrNull,
        isA<ValidationFailure>(),
      );
      expect(
        validateChatAttachmentPath(tempDir.path, index: 1).failureOrNull,
        isA<ValidationFailure>(),
      );

      final linkPath = p.join(tempDir.path, 'sym.mp4');
      var symlinkCreated = false;
      try {
        Link(linkPath).createSync(filePath);
        symlinkCreated = true;
      } on FileSystemException {
        // Windows without Developer Mode or elevation cannot create symlinks.
      }
      if (symlinkCreated) {
        expect(
          validateChatAttachmentPath(linkPath, index: 1).failureOrNull,
          isA<ValidationFailure>().having(
            (f) => f.message,
            'message',
            contains('symbolic link'),
          ),
        );
      }
    });

    test('enforces max count across mixed inline and disk payloads', () {
      final filePath = p.join(tempDir.path, 'extra.bin');
      File(filePath).writeAsBytesSync([0xFF, 0xFE]);

      final res = prepareChatAttachments([
        for (var i = 0; i < 6; i++) payload('$i.txt', 'text/plain', txtBytes),
        for (var i = 0; i < 5; i++)
          ChatAttachmentPayload(fileName: '$i.bin', path: filePath),
      ]);
      expect(res.failureOrNull, isA<ValidationFailure>());
    });

    test('StreamingUtf8Validator handles split multibyte, truncation, invalid '
        'bytes, and NUL bytes', () {
      final emoji = utf8.encode('hello 😀 world');
      final split = StreamingUtf8Validator()
        ..add(emoji.sublist(0, 8)) // mid-emoji
        ..add(emoji.sublist(8));
      expect(split.finish(), isTrue);

      final truncated = StreamingUtf8Validator()..add(emoji.sublist(0, 8));
      expect(truncated.finish(), isFalse);

      final invalid = StreamingUtf8Validator()..add([0xC3, 0x28]);
      expect(invalid.finish(), isFalse);

      final withNul = StreamingUtf8Validator()..add([0x61, 0x00, 0x62]);
      expect(withNul.finish(), isFalse);
    });

    test('classifyDiskChatAttachment and extensionForOtherFile prevent block '
        'extension spoofing', () {
      final binaryHeader = Uint8List.fromList([0x50, 0x4B, 0x03, 0x04, 0xFF]);

      final spoofed = classifyDiskChatAttachment(
        header: binaryHeader,
        sizeBytes: binaryHeader.length,
        isValidUtf8: false,
        fileName: 'fake.png',
      );
      expect(spoofed.kind, ChatAttachmentKind.file);
      expect(spoofed.mimeType, ChatAttachmentLimits.octetStreamMimeType);
      expect(spoofed.extension, 'bin');

      final video = classifyDiskChatAttachment(
        header: binaryHeader,
        sizeBytes: binaryHeader.length,
        isValidUtf8: false,
        fileName: 'demo.MP4',
      );
      expect(video.kind, ChatAttachmentKind.file);
      expect(video.mimeType, 'video/mp4');
      expect(video.extension, 'mp4');

      final empty = classifyDiskChatAttachment(
        header: Uint8List(0),
        sizeBytes: 0,
        isValidUtf8: true,
        fileName: '.gitkeep',
      );
      expect(empty.kind, ChatAttachmentKind.file);
      expect(empty.mimeType, ChatAttachmentLimits.octetStreamMimeType);
      expect(empty.extension, 'gitkeep');

      expect(extensionForOtherFile('archive.tar.gz'), 'gz');
      expect(extensionForOtherFile('noext'), 'bin');
      expect(extensionForOtherFile('bad.a/b'), 'bin');
      expect(extensionForOtherFile('fake.pdf'), 'bin');
    });
  });
}
