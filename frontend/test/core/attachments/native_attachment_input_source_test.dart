import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_frontend/core/attachments/native_attachment_input_source.dart';
import 'package:flutter_test/flutter_test.dart';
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

    test('returns null on null, empty, or invalid base64', () {
      expect(decodeClipboardImageBase64(null), isNull);
      expect(decodeClipboardImageBase64(''), isNull);
      expect(decodeClipboardImageBase64('not-valid-base64!!!'), isNull);
    });
  });

  group('NativeAttachmentInputSource.readCandidates', () {
    test(
      'reads valid files and returns null bytes for missing files',
      () async {
        final dir = Directory.systemTemp.createTempSync('hive_native_att_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final txtPath = p.join(dir.path, 'note.txt');
        File(txtPath).writeAsStringSync('hello');
        final missingPath = p.join(dir.path, 'missing.txt');

        final source = NativeAttachmentInputSource();
        addTearDown(source.dispose);

        final candidates = await source.readCandidates([txtPath, missingPath]);
        expect(candidates, hasLength(2));
        expect(candidates[0].fileName, 'note.txt');
        expect(candidates[0].sizeBytes, 5);
        expect(candidates[0].bytes, utf8.encode('hello'));
        expect(candidates[1].fileName, 'missing.txt');
        expect(candidates[1].bytes, isNull);
      },
    );
  });
}
