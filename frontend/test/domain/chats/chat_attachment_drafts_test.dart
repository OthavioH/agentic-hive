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
    test('accepts any file type and enforces ADR 0050 limits', () {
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
        ('null.png', ChatAttachmentRejection.unreadable),
        ('big.txt', ChatAttachmentRejection.tooLarge),
      ]);

      // Arbitrary binary and 0-byte disk files are accepted.
      final resAnyType = addChatAttachments(const [], [
        RunAttachmentCandidate(
          fileName: 'archive.zip',
          sizeBytes: 3,
          bytes: Uint8List.fromList([0x50, 0x4B, 0xFF]),
          path: '/tmp/archive.zip',
        ),
        RunAttachmentCandidate(
          fileName: 'empty.gitkeep',
          sizeBytes: 0,
          bytes: Uint8List(0),
          path: '/tmp/empty.gitkeep',
        ),
        const RunAttachmentCandidate(
          fileName: 'clip.mp4',
          sizeBytes: ChatAttachmentLimits.maxOtherFileBytesEach,
          bytes: null,
          path: '/tmp/clip.mp4',
        ),
        const RunAttachmentCandidate(
          fileName: 'too-big.mp4',
          sizeBytes: ChatAttachmentLimits.maxOtherFileBytesEach + 1,
          bytes: null,
          path: '/tmp/too-big.mp4',
        ),
      ]);
      expect(resAnyType.accepted, hasLength(3));
      expect(resAnyType.accepted[0].mimeType, 'application/zip');
      expect(resAnyType.accepted[0].bytes, isNull);
      expect(resAnyType.accepted[0].path, '/tmp/archive.zip');
      expect(
        resAnyType.accepted[1].mimeType,
        ChatAttachmentLimits.octetStreamMimeType,
      );
      expect(resAnyType.accepted[2].mimeType, 'video/mp4');
      expect(
        resAnyType.accepted[2].sizeBytes,
        ChatAttachmentLimits.maxOtherFileBytesEach,
      );
      expect(resAnyType.rejected, [
        ('too-big.mp4', ChatAttachmentRejection.otherTooLarge),
      ]);

      // Other files do not count toward the 25 MiB block total.
      final nineMib = Uint8List(9 * 1024 * 1024)
        ..fillRange(0, 9 * 1024 * 1024, 0x61);
      final stagedWithVideo = [
        const ChatAttachmentDraft(
          fileName: 'big.mp4',
          mimeType: 'video/mp4',
          path: '/tmp/big.mp4',
          sizeBytes: 80 * 1024 * 1024,
        ),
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
      final resBlockBudget = addChatAttachments(stagedWithVideo, [
        RunAttachmentCandidate(
          fileName: 'ok.txt',
          sizeBytes: 7 * 1024 * 1024,
          bytes: Uint8List(7 * 1024 * 1024)
            ..fillRange(0, 7 * 1024 * 1024, 0x62),
          path: '/tmp/ok.txt',
        ),
        RunAttachmentCandidate(
          fileName: 'c.txt',
          sizeBytes: 1,
          bytes: Uint8List.fromList([0x63]),
        ),
      ]);
      expect(resBlockBudget.accepted, hasLength(1));
      expect(resBlockBudget.accepted.single.bytes, isNull);
      expect(
        resBlockBudget.accepted.single.toPayload(),
        const ChatAttachmentPayload(fileName: 'ok.txt', path: '/tmp/ok.txt'),
      );
      expect(resBlockBudget.rejected, [
        ('c.txt', ChatAttachmentRejection.limits),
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
    });

    test('toPayload sends disk files as path and clipboard images inline', () {
      final diskPng = ChatAttachmentDraft(
        fileName: 'shot.png',
        mimeType: 'image/png',
        bytes: pngBytes,
        path: '/tmp/shot.png',
      );
      expect(
        diskPng.toPayload(),
        const ChatAttachmentPayload(
          fileName: 'shot.png',
          path: '/tmp/shot.png',
        ),
      );

      final clipPng = ChatAttachmentDraft(
        fileName: 'Pasted image 1.png',
        mimeType: 'image/png',
        bytes: pngBytes,
      );
      expect(
        clipPng.toPayload(),
        ChatAttachmentPayload(
          fileName: 'Pasted image 1.png',
          mimeType: 'image/png',
          data: base64Encode(pngBytes),
        ),
      );
    });
  });
}
