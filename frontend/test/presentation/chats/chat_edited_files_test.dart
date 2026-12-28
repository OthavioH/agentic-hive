import 'package:agentic_hive_frontend/domain/chats/use_cases/get_chat_attachment.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/get_tool_call_image.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_transcript.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_chat_repository.dart';

final DateTime _now = DateTime.utc(2026, 12, 27, 10);

void main() {
  late FakeChatRepository repo;
  setUp(() => repo = FakeChatRepository());
  tearDown(() => repo.dispose());

  Future<void> pump(WidgetTester tester, List<ChatBlock> blocks) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: HiveTheme.dark(),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ChatTranscript(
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
              blocks: blocks,
              attachments: const <ChatAttachment>[],
            ),
            pendingPermissions: const <String, ChatEventPermissionRequested>{},
            pendingQuestions: const <String, ChatEventQuestionRequested>{},
            getAttachment: GetChatAttachment(repo),
            getToolCallImage: GetToolCallImage(repo),
            onRetry: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'shows line counts and Created/Deleted labels and expands inline diff '
    'with line numbers, language colors, context, and word highlights',
    (tester) async {
      await pump(tester, <ChatBlock>[
        ChatBlock.toolCall(
          id: 'tc-1',
          sequence: 1,
          turnId: 't1',
          createdAt: _now,
          toolCallId: 'c1',
          title: 'Edit app.dart',
          kind: 'edit',
          status: 'completed',
          paths: const <String>['lib/app.dart'],
          diffs: const <ChatFileDiff>[
            ChatFileDiff(
              path: 'lib/app.dart',
              oldText:
                  "import 'dart:core';\n\n"
                  "final greeting = 'hello';\n"
                  'final keep = true;\n',
              newText:
                  "import 'dart:core';\n\n"
                  "final greeting = 'welcome';\n"
                  'final keep = true;\n'
                  'final extra = 1;\n',
            ),
          ],
        ),
        ChatBlock.toolCall(
          id: 'tc-2',
          sequence: 2,
          turnId: 't1',
          createdAt: _now,
          toolCallId: 'c2',
          title: 'Write new.dart',
          kind: 'edit',
          status: 'completed',
          paths: const <String>['lib/new.dart'],
          diffs: const <ChatFileDiff>[
            ChatFileDiff(
              path: 'lib/new.dart',
              newText: 'bool isReady() => true;\n',
            ),
          ],
        ),
        ChatBlock.toolCall(
          id: 'tc-3',
          sequence: 3,
          turnId: 't1',
          createdAt: _now,
          toolCallId: 'c3',
          title: 'Delete old.dart',
          kind: 'edit',
          status: 'completed',
          paths: const <String>['lib/old.dart'],
          diffs: const <ChatFileDiff>[
            ChatFileDiff(
              path: 'lib/old.dart',
              oldText: 'void unused() {}\n',
              newText: '',
            ),
          ],
        ),
        ChatBlock.editedFiles(
          id: 'ef-1',
          sequence: 4,
          turnId: 't1',
          createdAt: _now,
          paths: const <String>[
            'lib/app.dart',
            'lib/new.dart',
            'lib/old.dart',
            'lib/legacy.dart',
          ],
        ),
      ]);

      expect(find.text('Edited files'), findsOneWidget);
      expect(find.text('+2'), findsOneWidget);
      expect(find.text('-1'), findsNWidgets(2));
      expect(find.text('Created'), findsOneWidget);
      expect(find.text('Deleted'), findsOneWidget);
      expect(find.text('lib/legacy.dart'), findsOneWidget);
      expect(find.byType(HiveDiffView), findsNothing);

      await tester.tap(find.text('lib/app.dart'));
      await tester.pumpAndSettle();

      expect(find.byType(HiveDiffView), findsOneWidget);
      expect(find.text('@@ -1,4 +1,5 @@'), findsOneWidget);

      final syntax = HiveSyntaxColors.from(HiveColors.dark);
      final diffColors = HiveDiffColors.from(HiveColors.dark);
      final spans = <TextSpan>[];
      void collect(InlineSpan span) {
        if (span is TextSpan) {
          if (span.text != null) spans.add(span);
          span.children?.forEach(collect);
        }
      }

      for (final widget in tester.widgetList<Text>(
        find.descendant(
          of: find.byType(HiveDiffView),
          matching: find.byWidgetPredicate(
            (w) => w is Text && w.textSpan != null,
          ),
        ),
      )) {
        collect(widget.textSpan!);
      }

      expect(
        spans.any(
          (s) =>
              s.text?.contains('final') == true &&
              s.style?.color == syntax.keyword,
        ),
        isTrue,
      );
      expect(
        spans.any(
          (s) =>
              s.text == 'hello' &&
              s.style?.backgroundColor == diffColors.removedWordBackground,
        ),
        isTrue,
      );
      expect(
        spans.any(
          (s) =>
              s.text == 'welcome' &&
              s.style?.backgroundColor == diffColors.addedWordBackground,
        ),
        isTrue,
      );
    },
  );

  testWidgets('excludes failed edit calls from edited file diff data', (
    tester,
  ) async {
    await pump(tester, <ChatBlock>[
      ChatBlock.toolCall(
        id: 'tc-fail',
        sequence: 1,
        turnId: 't1',
        createdAt: _now,
        toolCallId: 'c-fail',
        title: 'Edit rejected.dart',
        kind: 'edit',
        status: 'failed',
        paths: const <String>['lib/rejected.dart'],
        diffs: const <ChatFileDiff>[
          ChatFileDiff(
            path: 'lib/rejected.dart',
            oldText: 'old\n',
            newText: 'new\n',
          ),
        ],
      ),
      ChatBlock.editedFiles(
        id: 'ef-1',
        sequence: 2,
        turnId: 't1',
        createdAt: _now,
        paths: const <String>['lib/rejected.dart'],
      ),
    ]);

    expect(find.text('lib/rejected.dart'), findsOneWidget);
    expect(find.text('+1'), findsNothing);
    expect(find.text('-1'), findsNothing);
    await tester.tap(find.text('lib/rejected.dart'));
    await tester.pumpAndSettle();
    expect(find.byType(HiveDiffView), findsNothing);
  });

  testWidgets('collapses chained create and edit diffs for the same file', (
    tester,
  ) async {
    await pump(tester, <ChatBlock>[
      ChatBlock.toolCall(
        id: 'tc-1',
        sequence: 1,
        turnId: 't1',
        createdAt: _now,
        toolCallId: 'c1',
        title: 'Write notes.txt',
        kind: 'edit',
        status: 'completed',
        paths: const <String>['notes.txt'],
        diffs: const <ChatFileDiff>[
          ChatFileDiff(path: 'notes.txt', newText: 'alpha\nbeta\n'),
        ],
      ),
      ChatBlock.toolCall(
        id: 'tc-2',
        sequence: 2,
        turnId: 't1',
        createdAt: _now,
        toolCallId: 'c2',
        title: 'Edit notes.txt',
        kind: 'edit',
        status: 'completed',
        paths: const <String>['notes.txt'],
        diffs: const <ChatFileDiff>[
          ChatFileDiff(
            path: 'notes.txt',
            oldText: 'alpha\nbeta',
            newText: 'alpha\ngamma\n',
          ),
        ],
      ),
      ChatBlock.editedFiles(
        id: 'ef-1',
        sequence: 3,
        turnId: 't1',
        createdAt: _now,
        paths: const <String>['notes.txt'],
      ),
    ]);

    expect(find.text('Created'), findsOneWidget);
    expect(find.text('+2'), findsOneWidget);
    await tester.tap(find.text('notes.txt'));
    await tester.pumpAndSettle();
    expect(find.text('gamma', findRichText: true), findsOneWidget);
    expect(find.text('beta', findRichText: true), findsNothing);
  });

  testWidgets('very large edited file diff opens lazily without freezing', (
    tester,
  ) async {
    final huge = <String>[for (var i = 1; i <= 8000; i++) 'final line$i = $i;']
        .join('\n');
    await pump(tester, <ChatBlock>[
      ChatBlock.toolCall(
        id: 'tc-big',
        sequence: 1,
        turnId: 't1',
        createdAt: _now,
        toolCallId: 'c-big',
        title: 'Write generated.dart',
        kind: 'edit',
        status: 'completed',
        paths: const <String>['lib/generated.dart'],
        diffs: <ChatFileDiff>[
          ChatFileDiff(path: 'lib/generated.dart', newText: huge),
        ],
      ),
      ChatBlock.editedFiles(
        id: 'ef-big',
        sequence: 2,
        turnId: 't1',
        createdAt: _now,
        paths: const <String>['lib/generated.dart'],
      ),
    ]);

    expect(find.text('Created'), findsOneWidget);
    expect(find.text('+8000'), findsOneWidget);

    await tester.tap(find.text('lib/generated.dart'));
    await tester.pumpAndSettle();

    expect(find.byType(HiveDiffView), findsOneWidget);
    expect(find.text('final line1 = 1;', findRichText: true), findsOneWidget);
    expect(find.text('final line500 = 500;', findRichText: true), findsNothing);
  });
}
