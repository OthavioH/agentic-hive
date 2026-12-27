// Isolates textContrastGuideline and font loading from bundled tests.
@Tags(<String>['skip_very_good_optimization'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:agentic_hive_frontend/domain/chats/use_cases/get_chat_attachment.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/get_tool_call_image.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_transcript.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_chat_repository.dart';
import '../../support/reduced_motion.dart';

const String _captureDir = String.fromEnvironment('HIVE_CAPTURE_DIR');
const ValueKey<String> _boundaryKey = ValueKey<String>('t600_boundary');
final DateTime _now = DateTime.utc(2026, 12, 27, 10);

/// A small crisp PNG image used for tool-call thumbnails and previews.
final Uint8List _samplePng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAJAAAABgAgMAAACPuhMyAAAADFBMVEX29/cfJiLG707IzcpU'
  '1JBVAAAAQ0lEQVR42mMMZSAMmBhGFY0qGgWDEjAimOh5+fWB0ZQ5CsgF/7GAA6PF4WgaH01P'
  'o+lpWNWcq7BIXmsYTSqjyXfIAwA9nC4XMZP9/wAAAABJRU5ErkJggg==',
);

Future<void> _loadFonts() async {
  if (_captureDir.isEmpty) return;
  const fonts = <String, String>{
    'BricolageGrotesque':
        'assets/fonts/bricolage_grotesque/BricolageGrotesque-Variable.ttf',
    'Geist': 'assets/fonts/geist/Geist-Variable.ttf',
    'GeistMono': 'assets/fonts/geist_mono/GeistMono-Variable.ttf',
  };
  for (final entry in fonts.entries) {
    final file = File('../design_system/${entry.value}');
    if (!file.existsSync()) continue;
    final bytes = await file.readAsBytes();
    final loader = FontLoader('packages/design_system/${entry.key}')
      ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    await loader.load();
  }
}

Future<void> _settleImages(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(Durations.short4));
  await tester.pump();
  await tester.pump();
  await tester.pump(HiveMotionTokens.standard.short);
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (_captureDir.isEmpty) return;
  Directory(_captureDir).createSync(recursive: true);
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_boundaryKey),
  );
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  });
  File(p.join(_captureDir, '$name.png')).writeAsBytesSync(bytes!);
}

void main() {
  setUpAll(_loadFonts);

  late FakeChatRepository repo;
  setUp(() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    repo = FakeChatRepository();
    repo.toolCallImageBytes['c1/b1/img-inline'] = _samplePng;
    repo.toolCallImageBytes['c1/b1/img-file'] = _samplePng;
  });
  tearDown(() => repo.dispose());

  Future<void> pump(
    WidgetTester tester, {
    required ThemeData theme,
    List<ChatBlock>? blocks,
  }) async {
    tester.view.physicalSize = const Size(960, 640);
    tester.view.devicePixelRatio = 1.0;
    reduceMotion(tester);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      RepaintBoundary(
        key: _boundaryKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme,
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Padding(
              padding: EdgeInsets.all(HiveSpacing.standard.space3),
              child: ChatTranscript(
                detail: ChatDetail(
                  chat: Chat(
                    id: 'c1',
                    title: 'Chat',
                    targetKind: ChatTargetKind.scratch,
                    targetPath: '/tmp/c1',
                    harnessId: HarnessId.claudeCode,
                    fullPermissions: false,
                    createdAt: _now,
                    updatedAt: _now,
                    lastUsedAt: _now,
                  ),
                  turns: <ChatTurn>[
                    ChatTurn(
                      id: 't1',
                      chatId: 'c1',
                      sequence: 1,
                      status: ChatTurnStatus.completed,
                      startedAt: _now,
                      finishedAt: _now,
                    ),
                  ],
                  blocks:
                      blocks ??
                      <ChatBlock>[
                        ChatBlock.toolCall(
                          id: 'b1',
                          sequence: 1,
                          turnId: 't1',
                          createdAt: _now,
                          toolCallId: 'tc-1',
                          title: 'Read mockups',
                          kind: 'read',
                          status: 'completed',
                          paths: const <String>[
                            '/tmp/c1/login.png',
                            '/tmp/c1/missing.png',
                          ],
                          images: const <ChatToolImage>[
                            ChatToolImage(
                              id: 'img-inline',
                              fileName: 'mockup.png',
                              mimeType: 'image/png',
                            ),
                            ChatToolImage(
                              id: 'img-file',
                              fileName: 'login.png',
                              path: '/tmp/c1/login.png',
                            ),
                            ChatToolImage(
                              id: 'img-missing',
                              fileName: 'missing.png',
                              path: '/tmp/c1/missing.png',
                            ),
                          ],
                        ),
                      ],
                  attachments: const <ChatAttachment>[],
                ),
                pendingPermissions:
                    const <String, ChatEventPermissionRequested>{},
                pendingQuestions: const <String, ChatEventQuestionRequested>{},
                getAttachment: GetChatAttachment(repo),
                getToolCallImage: GetToolCallImage(repo),
                onRetry: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await _settleImages(tester);
  }

  for (final entry in <String, ThemeData>{
    'dark': HiveTheme.dark(),
    'light': HiveTheme.light(),
  }.entries) {
    testWidgets(
      'renders thumbnails under tool line, falls back to file name, opens '
      'larger, and passes accessibility (${entry.key})',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          await pump(tester, theme: entry.value);

          // Inline and workspace-file images show as thumbnails; missing image
          // falls back to its file name.
          expect(find.bySemanticsLabel('Open mockup.png'), findsOneWidget);
          expect(find.bySemanticsLabel('Open login.png'), findsOneWidget);
          expect(find.text('missing.png'), findsOneWidget);
          expect(
            find.bySemanticsLabel('Image unavailable: missing.png'),
            findsOneWidget,
          );
          expect(repo.getToolCallImageCalls, hasLength(3));

          await _capture(tester, 'tool_call_thumbnails_${entry.key}');
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          if (_captureDir.isEmpty) {
            await expectLater(tester, meetsGuideline(textContrastGuideline));
          }

          // Tapping the missing fallback does not open a preview dialog.
          await tester.tap(find.text('missing.png'));
          await tester.pump();
          expect(find.byType(InteractiveViewer), findsNothing);

          // Tapping a loaded thumbnail opens the larger preview modal.
          await tester.tap(find.bySemanticsLabel('Open mockup.png'));
          await tester.pump();
          await tester.pump(HiveMotionTokens.standard.medium);
          await _settleImages(tester);
          expect(find.byType(InteractiveViewer), findsOneWidget);
          expect(find.text('mockup.png'), findsOneWidget);
          expect(find.bySemanticsLabel('Close image preview'), findsOneWidget);

          await _capture(tester, 'tool_call_preview_${entry.key}');
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          if (_captureDir.isEmpty) {
            await expectLater(tester, meetsGuideline(textContrastGuideline));
          }

          // Escape dismisses the preview dialog.
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pump();
          await tester.pump(HiveMotionTokens.standard.medium);
          expect(find.byType(InteractiveViewer), findsNothing);
        } finally {
          semantics.dispose();
        }
      },
    );
  }
}
