import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/chats/tool_image_files.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

final Uint8List _pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
  'WjR9awAAAABJRU5ErkJggg==',
);

void main() {
  late Directory tempDir;
  late Directory workspaceDir;
  late Directory outsideDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('tool_image_files_');
    workspaceDir = Directory(p.join(tempDir.path, 'workspace'))..createSync();
    outsideDir = Directory(p.join(tempDir.path, 'outside'))..createSync();
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('normalizeToolFilePath', () {
    test('normalizes file URIs, Windows /drive paths, and relative paths', () {
      final win = p.Context(style: p.Style.windows);
      expect(
        normalizeToolFilePath(
          '/C:/repo/pic.png',
          rootDir: r'C:\repo',
          pathContext: win,
        ),
        'C:/repo/pic.png',
      );
      expect(
        normalizeToolFilePath(
          'sub/pic.png',
          rootDir: r'C:\repo',
          pathContext: win,
        ),
        r'C:\repo\sub/pic.png',
      );
      final fileUri = Uri.file(p.join(workspaceDir.path, 'shot.png'))
          .toString();
      expect(
        normalizeToolFilePath(
          fileUri,
          rootDir: workspaceDir.path,
          pathContext: p.context,
        ),
        p.join(workspaceDir.path, 'shot.png'),
      );
      expect(
        normalizeToolFilePath(
          'https://example.com/a.png',
          rootDir: workspaceDir.path,
          pathContext: p.context,
        ),
        isNull,
      );
      expect(
        normalizeToolFilePath(
          r'\\.\pipe\foo.png',
          rootDir: workspaceDir.path,
          pathContext: win,
        ),
        isNull,
      );
      expect(
        normalizeToolFilePath(
          'bad\x00.png',
          rootDir: workspaceDir.path,
          pathContext: p.context,
        ),
        isNull,
      );
    });

    test('preserves literal backslashes on POSIX contexts', () {
      final posix = p.Context(style: p.Style.posix);
      final normalized = normalizeToolFilePath(
        r'a\b.png',
        rootDir: '/tmp/ws',
        pathContext: posix,
      );
      expect(normalized, r'/tmp/ws/a\b.png');
      expect(posix.basename(normalized!), r'a\b.png');
      expect(posix.isWithin('/tmp/ws', normalized), isTrue);
      expect(
        normalizeToolFilePath(
          '/C:/repo/pic.png',
          rootDir: '/tmp/ws',
          pathContext: posix,
        ),
        '/C:/repo/pic.png',
      );
    });
  });

  group('decodeInlineToolImage', () {
    test('decodes valid image bytes and sniffs real MIME type', () {
      final decoded = decodeInlineToolImage(base64Encode(_pngBytes));
      expect(decoded, isNotNull);
      expect(decoded!.mimeType, 'image/png');
      expect(decoded.extension, 'png');
      expect(decoded.bytes, _pngBytes);
      expect(decoded.sha256, hasLength(64));

      // Whitespace-wrapped base64 still decodes.
      final wrapped =
          '${base64Encode(_pngBytes).substring(0, 12)}\n'
          '${base64Encode(_pngBytes).substring(12)}';
      expect(decodeInlineToolImage(wrapped)?.sha256, decoded.sha256);
    });

    test('rejects invalid base64, non-image bytes, and oversized images', () {
      expect(decodeInlineToolImage(''), isNull);
      expect(decodeInlineToolImage('not!valid!base64'), isNull);
      expect(decodeInlineToolImage(base64Encode(utf8.encode('hello'))), isNull);
      final tooLarge = Uint8List(ChatAttachmentLimits.maxBytesEach + 1)
        ..setRange(0, _pngBytes.length, _pngBytes);
      expect(decodeInlineToolImage(base64Encode(tooLarge)), isNull);
    });
  });

  group('isToolImagePathInRoot and readValidatedToolImageFile', () {
    test(
      'accepts valid image inside root and missing syntactic path',
      () async {
        final pic = File(p.join(workspaceDir.path, 'pic.png'))
          ..writeAsBytesSync(_pngBytes);
        expect(
          isToolImagePathInRoot(
            pic.path,
            rootDir: workspaceDir.path,
            pathContext: p.context,
          ),
          isTrue,
        );
        expect(
          isToolImagePathInRoot(
            p.join(workspaceDir.path, 'missing.png'),
            rootDir: workspaceDir.path,
            pathContext: p.context,
          ),
          isTrue,
        );

        final read = await readValidatedToolImageFile(
          pic.path,
          allowedRoot: workspaceDir.path,
          pathContext: p.context,
        );
        expect(read.isSuccess, isTrue);
        expect(read.valueOrNull!.mimeType, 'image/png');
        expect(read.valueOrNull!.bytes, _pngBytes);
      },
    );

    test(
      'rejects traversal, directory, non-image, and oversized files',
      () async {
        final outside = File(p.join(outsideDir.path, 'secret.png'))
          ..writeAsBytesSync(_pngBytes);
        final traversal = p.join(
          workspaceDir.path,
          '..',
          'outside',
          'secret.png',
        );
        expect(
          isToolImagePathInRoot(
            traversal,
            rootDir: workspaceDir.path,
            pathContext: p.context,
          ),
          isFalse,
        );
        final travResult = await readValidatedToolImageFile(
          traversal,
          allowedRoot: workspaceDir.path,
          pathContext: p.context,
        );
        expect(travResult, isA<FailureResult<ServedToolImage>>());
        final travFailure =
            (travResult as FailureResult<ServedToolImage>).failure;
        expect(travFailure, isA<NotFoundFailure>());
        expect(travFailure.message, isNot(contains(outsideDir.path)));

        final outsideResult = await readValidatedToolImageFile(
          outside.path,
          allowedRoot: workspaceDir.path,
          pathContext: p.context,
        );
        expect(
          (outsideResult as FailureResult<ServedToolImage>).failure,
          isA<NotFoundFailure>(),
        );

        final fakeDir = Directory(p.join(workspaceDir.path, 'dir.png'))
          ..createSync();
        expect(
          isToolImagePathInRoot(
            fakeDir.path,
            rootDir: workspaceDir.path,
            pathContext: p.context,
          ),
          isFalse,
        );
        expect(
          (await readValidatedToolImageFile(
            fakeDir.path,
            allowedRoot: workspaceDir.path,
            pathContext: p.context,
          ) as FailureResult<ServedToolImage>).failure,
          isA<NotFoundFailure>(),
        );

        final textDisguised = File(p.join(workspaceDir.path, 'fake.png'))
          ..writeAsStringSync('definitely not an image');
        expect(
          (await readValidatedToolImageFile(
            textDisguised.path,
            allowedRoot: workspaceDir.path,
            pathContext: p.context,
          ) as FailureResult<ServedToolImage>).failure,
          isA<ValidationFailure>(),
        );

        final oversized = File(p.join(workspaceDir.path, 'huge.png'));
        oversized.openSync(mode: FileMode.write)
          ..truncateSync(ChatAttachmentLimits.maxBytesEach + 1)
          ..closeSync();
        expect(
          (await readValidatedToolImageFile(
            oversized.path,
            allowedRoot: workspaceDir.path,
            pathContext: p.context,
          ) as FailureResult<ServedToolImage>).failure,
          isA<ValidationFailure>(),
        );
      },
    );

    test('rejects symlink escaping root without leaking target path', () async {
      final outside = File(p.join(outsideDir.path, 'secret.png'))
        ..writeAsBytesSync(_pngBytes);
      final linkPath = p.join(workspaceDir.path, 'escape.png');
      final link = Link(linkPath);
      try {
        link.createSync(outside.path);
      } on FileSystemException {
        // Windows without Developer Mode / elevated symlink privilege.
        return;
      }

      expect(
        isToolImagePathInRoot(
          linkPath,
          rootDir: workspaceDir.path,
          pathContext: p.context,
        ),
        isFalse,
      );
      final result = await readValidatedToolImageFile(
        linkPath,
        allowedRoot: workspaceDir.path,
        pathContext: p.context,
      );
      expect(result, isA<FailureResult<ServedToolImage>>());
      final failure = (result as FailureResult<ServedToolImage>).failure;
      expect(failure, isA<NotFoundFailure>());
      expect(failure.message, isNot(contains(outsideDir.path)));
    });
  });

  group('readStoredInlineToolImage', () {
    test('rejects unsafe image ids and serves valid stored files', () async {
      final dir = Directory(p.join(tempDir.path, 'tool_images'))..createSync();
      File(p.join(dir.path, 'img_1.png')).writeAsBytesSync(_pngBytes);

      final ok = await readStoredInlineToolImage(
        dir.path,
        'img_1',
        pathContext: p.context,
      );
      expect(ok.valueOrNull?.mimeType, 'image/png');
      expect(ok.valueOrNull?.bytes, _pngBytes);

      for (final bad in <String>['../secret', r'..\secret', 'a/b', 'missing']) {
        final res = await readStoredInlineToolImage(
          dir.path,
          bad,
          pathContext: p.context,
        );
        expect(
          (res as FailureResult<ServedToolImage>).failure,
          isA<NotFoundFailure>(),
        );
      }
    });
  });
}
