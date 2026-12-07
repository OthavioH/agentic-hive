import 'dart:convert';
import 'dart:typed_data';

import 'package:agentic_hive_frontend/domain/chats/chat_attachment_drafts.dart';
import 'package:agentic_hive_frontend/domain/runs/run_attachment_drafts.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_test/flutter_test.dart';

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
  final pdfBytes = Uint8List.fromList(utf8.encode('%PDF-1.7\nhello'));
  final txtBytes = Uint8List.fromList(utf8.encode('hello world'));
  final bomTxtBytes = Uint8List.fromList([
    0xEF,
    0xBB,
    0xBF,
    ...utf8.encode('bom'),
  ]);

  group('sniffChatAttachmentMimeType', () {
    test('detects images, PDF, and strict UTF-8 text', () {
      expect(sniffChatAttachmentMimeType(pngBytes), 'image/png');
      expect(sniffChatAttachmentMimeType(pdfBytes), 'application/pdf');
      expect(sniffChatAttachmentMimeType(txtBytes), 'text/plain');
      expect(sniffChatAttachmentMimeType(bomTxtBytes), 'text/plain');
    });

    test('returns null for empty, binary zip/exe, or invalid UTF-8', () {
      expect(sniffChatAttachmentMimeType(Uint8List(0)), isNull);
      expect(
        sniffChatAttachmentMimeType(Uint8List.fromList([0x50, 0x4B, 0xFF])),
        isNull,
      );
      expect(
        sniffChatAttachmentMimeType(Uint8List.fromList([0xC3, 0x28])),
        isNull,
      );
    });
  });

  group('addChatAttachments', () {
    test('enforces tooLarge, unsupported, and count/total limits', () {
      final exact10Mib = Uint8List(ChatAttachmentLimits.maxBytesEach)
        ..fillRange(0, ChatAttachmentLimits.maxBytesEach, 0x61);
      final over10Mib = Uint8List(ChatAttachmentLimits.maxBytesEach + 1)
        ..fillRange(0, ChatAttachmentLimits.maxBytesEach + 1, 0x61);

      final resTooLarge = addChatAttachments(const [], [
        const RunAttachmentCandidate(
          fileName: 'null.png',
          sizeBytes: 100,
          bytes: null,
        ),
        RunAttachmentCandidate(
          fileName: 'big.txt',
          sizeBytes: over10Mib.length,
          bytes: over10Mib,
        ),
        RunAttachmentCandidate(
          fileName: 'exact.txt',
          sizeBytes: exact10Mib.length,
          bytes: exact10Mib,
        ),
      ]);
      expect(resTooLarge.accepted, hasLength(1));
      expect(resTooLarge.rejected, [
        ('null.png', ChatAttachmentRejection.tooLarge),
        ('big.txt', ChatAttachmentRejection.tooLarge),
      ]);

      final resUnsupported = addChatAttachments(const [], [
        RunAttachmentCandidate(
          fileName: 'bad.bin',
          sizeBytes: 2,
          bytes: Uint8List.fromList([0xC3, 0x28]),
        ),
      ]);
      expect(resUnsupported.accepted, isEmpty);
      expect(resUnsupported.rejected, [
        ('bad.bin', ChatAttachmentRejection.unsupported),
      ]);

      // Count > 10 across current + new.
      final staged9 = [
        for (var i = 0; i < 9; i++)
          ChatAttachmentDraft(
            fileName: '$i.txt',
            mimeType: 'text/plain',
            bytes: txtBytes,
          ),
      ];
      final resCount = addChatAttachments(staged9, [
        RunAttachmentCandidate(
          fileName: '10.txt',
          sizeBytes: txtBytes.length,
          bytes: txtBytes,
        ),
        RunAttachmentCandidate(
          fileName: '11.txt',
          sizeBytes: txtBytes.length,
          bytes: txtBytes,
        ),
      ]);
      expect(resCount.accepted, hasLength(1));
      expect(resCount.rejected, [('11.txt', ChatAttachmentRejection.limits)]);

      // Total > 25 MiB across current + new.
      final nineMib = Uint8List(9 * 1024 * 1024)
        ..fillRange(0, 9 * 1024 * 1024, 0x61);
      final staged18 = [
        ChatAttachmentDraft(
          fileName: 'a.txt',
          mimeType: 'text/plain',
          bytes: nineMib,
        ),
        ChatAttachmentDraft(
          fileName: 'b.txt',
          mimeType: 'text/plain',
          bytes: nineMib,
        ),
      ];
      final resTotal = addChatAttachments(staged18, [
        RunAttachmentCandidate(
          fileName: 'c.txt',
          sizeBytes: nineMib.length,
          bytes: nineMib,
        ),
      ]);
      expect(resTotal.accepted, isEmpty);
      expect(resTotal.rejected, [('c.txt', ChatAttachmentRejection.limits)]);
    });
  });
}
