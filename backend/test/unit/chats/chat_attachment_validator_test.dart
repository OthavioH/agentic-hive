import 'dart:convert';
import 'dart:typed_data';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_attachment_validator.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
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
}
