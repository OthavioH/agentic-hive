// Isolates textContrastGuideline from FontLoader calls in other bundled tests.
@Tags(<String>['skip_very_good_optimization'])
library;

import 'dart:ui' show Tristate;

import 'package:agentic_hive_frontend/domain/chats/use_cases/get_chat_attachment.dart';
import 'package:agentic_hive_frontend/domain/chats/use_cases/get_tool_call_image.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_transcript.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_chat_repository.dart';

final DateTime _now = DateTime.utc(2026, 12, 27, 10);
int _sequence = 0;

ChatBlockToolCall _call(
  String title, {
  String kind = 'execute',
  String status = 'completed',
  String? id,
  String? toolName,
  String? mcpServer,
  String? mcpTool,
  String? parent,
  int? exitCode,
  String? input,
  bool inputTruncated = false,
  String? output = '',
  bool truncated = false,
  List<String> paths = const <String>[],
  List<ChatFileDiff> diffs = const <ChatFileDiff>[],
}) {
  final sequence = ++_sequence;
  return ChatBlockToolCall(
    id: 'b$sequence',
    sequence: sequence,
    turnId: 't1',
    createdAt: _now,
    toolCallId: id ?? 'tc$sequence',
    title: title,
    kind: kind,
    status: status,
    toolName: toolName,
    mcpServer: mcpServer,
    mcpTool: mcpTool,
    parentToolCallId: parent,
    exitCode: exitCode,
    input: input,
    inputTruncated: inputTruncated,
    output: output,
    outputTruncated: truncated,
    paths: paths,
    diffs: diffs,
  );
}

ChatBlock _message(String text) => ChatBlockAgentMessage(
  id: 'b${++_sequence}',
  sequence: _sequence,
  turnId: 't1',
  createdAt: _now,
  markdown: text,
);

void main() {
  late FakeChatRepository repo;
  setUp(() {
    _sequence = 0;
    repo = FakeChatRepository();
  });
  tearDown(() => repo.dispose());

  Future<void> pump(
    WidgetTester tester,
    List<ChatBlock> blocks, {
    ChatTurnStatus status = ChatTurnStatus.completed,
    ThemeData? theme,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? HiveTheme.dark(),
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
                  status: status,
                  startedAt: _now,
                  finishedAt: status.isActive ? null : _now,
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
    await tester.pump();
  }

  Future<void> open(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pump(HiveMotionTokens.standard.long);
  }

  Finder redIcons(WidgetTester tester) => find.byWidgetPredicate(
    (widget) =>
        widget is HiveIcon &&
        widget.color == HiveTheme.dark().extension<HiveColors>()!.danger,
  );

  testWidgets('consecutive calls take one line that sums them up', (
    tester,
  ) async {
    await pump(tester, <ChatBlock>[
      _call('Edit a', kind: 'edit', paths: <String>['/w/a.dart']),
      _call('Edit a', kind: 'edit', paths: <String>['/w/a.dart']),
      _call('Edit b', kind: 'edit', paths: <String>['/w/b.dart', '/w/c.dart']),
      _call('npm test'),
      _call('npm run lint'),
      _call('Read d', kind: 'read', paths: <String>['/w/d.dart']),
      _call('grep x', kind: 'search'),
      _call('https://dart.dev', kind: 'fetch'),
      _call('probe: echo', mcpServer: 'probe', mcpTool: 'echo'),
      _call('Plan', kind: 'think', toolName: 'Agent'),
    ]);

    expect(
      find.text(
        'Edited 3 files · Ran 2 commands · Read 1 file · Searched once · '
        'Fetched 1 page · Called 1 MCP tool · Used 1 other tool',
      ),
      findsOneWidget,
    );
    expect(find.text('npm test'), findsNothing);
  });

  testWidgets('text and other blocks break a group; one call has no group', (
    tester,
  ) async {
    await pump(tester, <ChatBlock>[
      _call('npm ci'),
      _call('npm test'),
      _message('Tests pass.'),
      _call('git status'),
      ChatBlockThought(
        id: 'th',
        sequence: ++_sequence,
        turnId: 't1',
        createdAt: _now,
        text: 'Considering',
      ),
      _call('Read a', kind: 'read', paths: <String>['/w/a.dart']),
    ]);

    expect(find.text('Ran 2 commands'), findsOneWidget);
    expect(find.text('Run'), findsOneWidget);
    expect(find.text('git status'), findsOneWidget);
    expect(find.text('Read'), findsOneWidget);
    expect(find.text('a.dart'), findsOneWidget);
  });

  testWidgets('an open group shows each call with its target and result', (
    tester,
  ) async {
    await pump(tester, <ChatBlock>[
      _call('npm test', output: '12 passing\n'),
      _call(
        'probe: echo',
        kind: 'other',
        mcpServer: 'probe',
        mcpTool: 'echo',
        output: 'echo:hi',
      ),
      _call('Look around', kind: 'think', toolName: 'Agent', id: 'agent'),
      _call('npm run build', output: 'built'),
      _call('echo nested', parent: 'agent', output: 'nested'),
    ]);
    await open(
      tester,
      'Ran 3 commands · Called 1 MCP tool · Used 1 other tool',
    );

    expect(find.text('Run'), findsNWidgets(3));
    expect(find.text('MCP tool'), findsOneWidget);
    expect(find.text('probe · echo'), findsOneWidget);
    expect(find.text('Agent'), findsOneWidget);
    // The nested call sits under the subagent's own call, further in.
    final agent = tester.getTopLeft(find.text('Agent'));
    final nested = tester.getTopLeft(find.text('echo nested'));
    final next = tester.getTopLeft(find.text('npm run build'));
    expect(nested.dy, inExclusiveRange(agent.dy, next.dy));
    expect(nested.dx, greaterThan(next.dx));

    expect(find.text('12 passing'), findsNothing);
    await open(tester, 'npm test');
    expect(find.text('12 passing'), findsOneWidget);
    await open(tester, 'probe · echo');
    expect(find.text('echo:hi'), findsOneWidget);
  });

  testWidgets('only the failed call has a red icon, with its exit code badge', (
    tester,
  ) async {
    await pump(tester, <ChatBlock>[
      _call('npm ci', exitCode: 0),
      _call('npm test', status: 'failed', exitCode: 3, output: '1 failing'),
      _call('probe: fail', status: 'failed', mcpServer: 'p', mcpTool: 'fail'),
      _call('bad launch', status: 'failed', exitCode: 0, output: 'not found'),
    ]);
    expect(find.text('3 failed'), findsOneWidget);
    expect(redIcons(tester), findsNothing);

    await open(tester, 'Ran 3 commands · Called 1 MCP tool');
    expect(redIcons(tester), findsNWidgets(3));
    final badge = tester.widget<HiveBadge>(find.byType(HiveBadge));
    expect(badge.label, 'Exit 3');
    expect(badge.tone, HiveBadgeTone.danger);
    expect(find.text('Exit 0'), findsNothing);
    expect(find.text('Failed'), findsNWidgets(2));
  });

  testWidgets(
    'succeeded command is monospaced, collapsed until opened, and uncolored',
    (tester) async {
      await pump(tester, <ChatBlock>[
        _call('git status --short', exitCode: 0, output: 'M lib/app.dart'),
      ]);

      final commandText = tester.widget<Text>(find.text('git status --short'));
      expect(commandText.style?.fontFamily, endsWith(HiveFontFamilies.mono));
      expect(find.text('M lib/app.dart'), findsNothing);
      expect(find.byType(HiveBadge), findsNothing);
      expect(redIcons(tester), findsNothing);

      await open(tester, 'git status --short');
      expect(find.text('M lib/app.dart'), findsOneWidget);
    },
  );

  testWidgets('failed command shows output even with diffs and strips ANSI', (
    tester,
  ) async {
    await pump(tester, <ChatBlock>[
      _call(
        'dart test',
        status: 'failed',
        exitCode: 2,
        input: '\x1b[32mdart test\x1b[0m',
        output:
            '\x1b[31mFAIL\x1b[0m \x9b33mwarn\x9b0m\r\n'
            '\x1b]0;shell title\x07done',
        diffs: const <ChatFileDiff>[
          ChatFileDiff(path: 'a.dart', oldText: 'a', newText: 'b'),
        ],
      ),
    ]);

    expect(find.widgetWithText(HiveBadge, 'Exit 2'), findsOneWidget);
    await open(tester, 'dart test');
    expect(find.text('FAIL warn\ndone'), findsOneWidget);
    expect(find.textContaining('\x1b'), findsNothing);
    expect(find.textContaining('31m'), findsNothing);
    expect(find.textContaining('33m'), findsNothing);
    expect(find.textContaining('shell title'), findsNothing);
  });

  testWidgets('long command output scrolls inside its card', (tester) async {
    final longOutput = <String>[
      for (var i = 1; i <= 40; i++) 'line $i of command output',
    ].join('\n');
    await pump(tester, <ChatBlock>[
      _call(
        'dart test --reporter expanded',
        status: 'failed',
        exitCode: 1,
        output: longOutput,
      ),
    ]);

    expect(find.textContaining('line 1 of command output'), findsNothing);
    await open(tester, 'dart test --reporter expanded');

    final innerScroll = find.byType(SingleChildScrollView);
    expect(innerScroll, findsOneWidget);
    expect(
      tester.getRect(innerScroll).height,
      lessThanOrEqualTo(HiveSpacing.standard.space8 * 4),
    );
    final innerPosition = tester
        .state<ScrollableState>(
          find.descendant(of: innerScroll, matching: find.byType(Scrollable)),
        )
        .position;
    final outerPosition = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(HiveTranscriptView),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    expect(innerPosition.maxScrollExtent, greaterThan(0));
    final outerBefore = outerPosition.pixels;

    await tester.drag(innerScroll, const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(innerPosition.pixels, greaterThan(0));
    expect(outerPosition.pixels, outerBefore);
  });

  for (final entry in <String, ThemeData>{
    'dark': HiveTheme.dark(),
    'light': HiveTheme.light(),
  }.entries) {
    testWidgets('command states meet accessibility (${entry.key})', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        await pump(tester, <ChatBlock>[
          _call('git status', exitCode: 0, output: 'clean'),
          _call(
            'dart test',
            status: 'failed',
            exitCode: 1,
            output: '1 failing',
          ),
        ], theme: entry.value);
        await open(tester, 'Ran 2 commands');
        await open(tester, 'dart test');
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      } finally {
        handle.dispose();
      }
    });
  }

  testWidgets('an open row shows its input above the result', (tester) async {
    await pump(tester, <ChatBlock>[
      _call(
        'probe: echo',
        mcpServer: 'probe',
        mcpTool: 'echo',
        input: 'text: hi',
        output: 'echo:hi',
      ),
      _call(
        'Look around',
        kind: 'think',
        toolName: 'Agent',
        input: 'prompt: Find',
        inputTruncated: true,
      ),
      _call('npm test', output: '12 passing'),
    ]);
    await open(tester, 'Ran 1 command · Called 1 MCP tool · Used 1 other tool');

    await open(tester, 'npm test');
    expect(find.text('12 passing'), findsOneWidget);
    expect(find.textContaining('Input'), findsNothing);

    await open(tester, 'probe · echo');
    final label = tester.getTopLeft(find.text('Input')).dy;
    final input = tester.getTopLeft(find.text('text: hi')).dy;
    expect(input, greaterThan(label));
    expect(tester.getTopLeft(find.text('echo:hi')).dy, greaterThan(input));

    await open(tester, 'Look around');
    expect(
      find.text('Input · too long to keep whole, this is the start of it'),
      findsOneWidget,
    );
  });

  testWidgets('says when the result is missing, empty or cut', (tester) async {
    await pump(tester, <ChatBlock>[
      _call('old', output: null),
      _call('quiet'),
      _call('loud', output: 'the end', truncated: true),
    ]);
    await open(tester, 'Ran 3 commands');
    await open(tester, 'old');
    expect(find.text('Output not recorded'), findsOneWidget);
    await open(tester, 'quiet');
    expect(find.text('No output'), findsOneWidget);
    await open(tester, 'loud');
    expect(find.text('the end'), findsOneWidget);
    expect(
      find.text(
        'The output was too long to keep whole. This is the end of it.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('an edit shows its diff, and its error when it failed', (
    tester,
  ) async {
    await pump(tester, <ChatBlock>[
      _call(
        'Edit a',
        kind: 'edit',
        output: 'The file was updated.',
        paths: <String>['/w/a.dart'],
        diffs: const <ChatFileDiff>[
          ChatFileDiff(path: '/w/a.dart', oldText: 'x', newText: 'y'),
        ],
      ),
      _call(
        'Edit b',
        kind: 'edit',
        status: 'failed',
        output: 'No match found.',
        paths: <String>['/w/b.dart'],
      ),
    ]);
    await open(tester, 'Edited 2 files');
    await open(tester, 'a.dart');
    expect(find.text('- x'), findsOneWidget);
    expect(find.text('+ y'), findsOneWidget);
    expect(find.text('/w/a.dart'), findsOneWidget);
    expect(find.text('The file was updated.'), findsNothing);
    await open(tester, 'b.dart');
    expect(find.text('No match found.'), findsOneWidget);
  });

  testWidgets('a call runs only while its turn does', (tester) async {
    final calls = <ChatBlock>[
      _call('npm ci'),
      _call('npm test', status: 'in_progress', output: null),
    ];
    await pump(tester, calls, status: ChatTurnStatus.running);
    expect(find.text('Running'), findsOneWidget);
    await open(tester, 'Ran 2 commands');
    expect(find.text('Running'), findsNWidgets(2));
    await open(tester, 'npm test');
    expect(find.text('No output yet'), findsOneWidget);

    await pump(tester, calls, status: ChatTurnStatus.cancelled);
    expect(find.text('Running'), findsNothing);
    expect(find.text('Not finished'), findsOneWidget);
    expect(redIcons(tester), findsNothing);
  });

  testWidgets('a running thought stays outside the group and Working is last', (
    tester,
  ) async {
    final calls = <ChatBlock>[_call('npm ci'), _call('npm test')];
    ChatBlock thought() => ChatBlockThought(
      id: 'th',
      sequence: ++_sequence,
      turnId: 't1',
      createdAt: _now,
      text: '**Reading the log**',
    );
    await pump(tester, <ChatBlock>[
      ...calls,
      thought(),
    ], status: ChatTurnStatus.running);
    expect(find.text('Ran 2 commands'), findsOneWidget);
    expect(find.text('Thinking'), findsOneWidget);
    expect(find.text('Reading the log'), findsOneWidget);

    await pump(tester, <ChatBlock>[
      ...calls,
      _call('npm run lint', status: 'in_progress', output: null),
    ], status: ChatTurnStatus.running);
    expect(
      tester.getTopLeft(find.text('Working')).dy,
      greaterThan(tester.getTopLeft(find.text('Ran 3 commands')).dy),
    );
  });

  testWidgets('the keyboard and a screen reader reach groups and rows', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(tester, <ChatBlock>[
      _call('npm ci'),
      _call(
        'npm test',
        parent: 'tc1',
        status: 'failed',
        exitCode: 1,
        output: '1 failing',
      ),
    ]);

    Finder node(String label) => find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == label,
    );
    Future<void> tabTo(String text) async {
      final row = find.ancestor(
        of: find.text(text),
        matching: find.byType(HiveFocusRing),
      );
      for (var i = 0; i < 9; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        if (tester.widget<HiveFocusRing>(row.first).focused) return;
      }
      fail('Tab never reached "$text"');
    }

    var group = tester.getSemantics(node('Ran 2 commands'));
    expect(group.value, '1 failed');
    expect(group.flagsCollection.isExpanded, Tristate.isFalse);

    await tabTo('Ran 2 commands');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(HiveMotionTokens.standard.long);
    group = tester.getSemantics(node('Ran 2 commands'));
    expect(group.flagsCollection.isExpanded, Tristate.isTrue);
    expect(
      tester.getSemantics(node('Run').last).value,
      'Called by a subagent, npm test, Failed · exit code 1',
    );

    await tabTo('npm test');
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump(HiveMotionTokens.standard.long);
    expect(find.text('1 failing'), findsOneWidget);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });
}
