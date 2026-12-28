@Timeout(Duration(seconds: 60))
library;

import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/data/chats/drift_chat_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/file_chat_folder_store.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_session_manager.dart';
import 'package:agentic_hive_backend/src/domain/chats/tool_input.dart';
import 'package:agentic_hive_backend/src/domain/chats/tool_output.dart';
import 'package:agentic_hive_backend/src/domain/nodes/claude_code_node.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late List<ChatEventPayload> events;
  final now = DateTime.utc(2026, 12, 27);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('chat_tool_calls_');
    db = AppDatabase.open(File(p.join(tempDir.path, 'app.db')));
    events = [];
  });

  tearDown(() async {
    await db.close();
    await deleteFolder(tempDir);
  });

  /// Plays [steps] as one turn and returns every stored block.
  Future<List<ChatBlock>> playBlocks(
    List<Object?> steps, {
    String? scratchPath,
  }) async {
    final chats = DriftChatRepository(db);
    final folders = FileChatFolderStore(chatsDir: p.join(tempDir.path, 'c'));
    final manager = ChatSessionManager(
      chats: chats,
      folders: folders,
      profiles: [
        ClaudeCodeAcpNode(
          processLauncher: RedirectingDuplexLauncher(
            writeScenario(tempDir, {
              'steps': [
                ...steps,
                {
                  'respond': {'stopReason': 'end_turn'},
                },
              ],
            }),
          ),
          resultContract: const FileResultContract(),
          agentPromptResolver: const ToolAgentResolver(),
        ),
      ],
      now: () => now,
    );
    addTearDown(manager.dispose);
    final sub = manager.events.listen(events.add);
    addTearDown(sub.cancel);
    final targetPath =
        scratchPath ?? (await folders.createScratch('c-1')).valueOrNull!;
    final chat = Chat(
      id: 'c-1',
      title: '',
      targetKind: ChatTargetKind.scratch,
      targetPath: targetPath,
      harnessId: HarnessId.claudeCode,
      fullPermissions: false,
      createdAt: now,
      updatedAt: now,
      lastUsedAt: now,
    );
    await chats.create(chat);
    final done = manager.events.firstWhere((e) => e is ChatEventTurnFinished);
    await manager.send(chat, 'Go');
    final turn = (await done as ChatEventTurnFinished).turn;
    expect(turn.status, ChatTurnStatus.completed);
    final detail = (await chats.getDetail(chat.id)).valueOrNull!;
    return detail.blocks;
  }

  /// Plays [steps] as one turn and returns the stored tool calls.
  Future<List<ChatBlockToolCall>> play(
    List<Object?> steps, {
    String? scratchPath,
  }) async => (await playBlocks(
    steps,
    scratchPath: scratchPath,
  )).whereType<ChatBlockToolCall>().toList();

  /// The session updates of a real capture, as scenario steps.
  List<Object?> capture(String name) => [
    for (final line in File(
      p.join('test', 'fixtures', 'acp', 'captures', '$name.jsonl'),
    ).readAsLinesSync())
      if (jsonDecode(line) case {
        'message': {
          'method': 'session/update',
          'params': {'update': final Object? update},
        },
      })
        {'update': update},
  ];

  Map<String, Object?> toolUpdate(Map<String, Object?> fields) => {
    'update': {
      'sessionUpdate': 'tool_call_update',
      'toolCallId': 'tc-1',
      ...fields,
    },
  };

  Map<String, Object?> liveOutput(String data) => toolUpdate({
    '_meta': {
      'terminal_output_delta': {'data': data},
    },
  });

  test('Claude Code: text, errors, images and MCP', () async {
    final calls = await play(capture('claude_code_tools'));

    expect(
      [for (final c in calls) (c.toolName, c.status, c.exitCode)],
      [
        ('Write', 'completed', null),
        ('Read', 'completed', null),
        ('Edit', 'completed', null),
        ('Bash', 'completed', null),
        ('Bash', 'failed', 3),
        ('Read', 'completed', null),
        ('mcp__probe__echo', 'completed', null),
        ('mcp__probe__fail', 'failed', null),
        ('Bash', 'completed', null),
      ],
    );
    expect(calls[1].output, '1\talpha\n2\tbeta\n3\t');
    expect(calls[2].diffs.single.newText, 'alpha\ngamma');
    expect(calls[3].output, 'out-1\nerr-1');
    expect(calls[4].output, 'Exit code 3\nbefore');
    expect(calls[5].output, '[image/png]');
    expect(calls[5].images, hasLength(1));
    // Capture fixtures were recorded on Windows; on POSIX '\' is literal.
    expect(calls[5].images.single.fileName, p.basename(r'<workspace>\pic.png'));
    expect(calls[5].images.single.mimeType, 'image/png');
    expect(calls[5].images.single.path, isNull);
    expect((calls[6].mcpServer, calls[6].mcpTool), ('probe', 'echo'));
    expect(calls[6].output, startsWith('echo:hi\n[image/png]\n'));
    expect(calls[6].images, hasLength(1));
    expect(calls[6].images.single.fileName, 'image.png');
    expect(calls[6].images.single.mimeType, 'image/png');
    expect(calls[6].images.single.path, isNull);
    expect(calls[1].images, isEmpty);
    expect(calls[7].output, startsWith('stub failure'));
    // Only the MCP call says something its row does not already show.
    expect(
      [for (final c in calls) c.input],
      [null, null, null, null, null, null, 'text: hi', null, null],
    );
    expect(calls.any((c) => c.outputTruncated), isFalse);
    expect(jsonEncode(calls), isNot(contains('iVBOR')));
  });

  test('Codex: live output, exit codes and MCP results', () async {
    final calls = await play(capture('codex_tools'));

    expect([for (final c in calls) (c.status, c.exitCode, c.output)].take(7), [
      ('completed', 0, ''),
      ('completed', 0, 'alpha\nbeta\n'),
      ('completed', 0, ''),
      ('completed', 0, 'out-1\nerr-1\n'),
      ('failed', 1, 'before\n'),
      ('completed', null, r'<workspace>\pic.png'),
      ('completed', null, 'echo:hi\n[image/png]'),
    ]);
    expect((calls[6].mcpServer, calls[6].mcpTool), ('probe', 'echo'));
    expect(calls[5].images, hasLength(1));
    expect(calls[5].images.single.fileName, p.basename(r'<workspace>\pic.png'));
    expect(calls[5].images.single.path, isNotNull);
    expect(calls[6].images, hasLength(1));
    expect(calls[6].images.single.fileName, 'image.png');
    expect(calls[6].images.single.mimeType, 'image/png');
    expect(calls[6].images.single.path, isNull);
    expect(calls[1].images, isEmpty);
    expect(jsonEncode(calls), isNot(contains('iVBOR')));
    expect(
      [for (final c in calls.take(7)) c.input],
      [...List<String?>.filled(6, null), 'text: hi'],
    );
    final failed = calls.singleWhere((c) => c.mcpTool == 'fail');
    expect(failed.input, isNull);
    expect((failed.status, failed.output), ('failed', 'stub failure'));
  });

  test('Codex: terminal escape sequences are not stored', () async {
    final calls = await play(capture('codex_session'));

    expect(calls[1].output, startsWith('tick 1\ntick 2\n'));
    expect((calls[1].status, calls[1].exitCode), ('failed', -1));
  });

  test('Antigravity: a non-zero exit code is a failed call', () async {
    final calls = await play(capture('antigravity_tools'));

    expect(
      [for (final c in calls) (c.toolName, c.status, c.exitCode)],
      [
        ('write_file', 'completed', null),
        ('read_file', 'completed', null),
        ('edit_file', 'completed', null),
        ('run_command', 'completed', 0),
        ('run_command', 'failed', 1),
        ('read_file', 'completed', null),
        ('call_mcp_tool', 'completed', null),
        ('call_mcp_tool', 'failed', null),
        ('run_command', 'completed', 0),
      ],
    );
    expect(calls[1].output, startsWith('Showing lines 1-2 of 2'));
    expect(calls[1].images, isEmpty);
    // Antigravity repeats pic.png with '\' then '/' in the Windows capture.
    // On POSIX, '\' is a valid filename character so both paths are distinct.
    expect(
      calls[5].images.map((i) => i.fileName).toList(),
      p.style == p.Style.windows
          ? <String>['pic.png']
          : <String>[r'<workspace>\pic.png', 'pic.png'],
    );
    expect(calls[5].images.every((i) => i.path != null), isTrue);
    // Antigravity offloaded MCP images live outside the chat's folder.
    expect(calls[6].images, isEmpty);
    expect(calls[4].output, contains('before'));
    expect((calls[7].mcpServer, calls[7].mcpTool), ('probe', 'fail'));
    expect(calls[7].output, 'stub failure');
    expect(
      [for (final c in calls) c.input],
      [null, null, null, null, null, null, 'text: hi', null, null],
    );
  });

  group('Antigravity update_steps is the task list', () {
    // Reads an update_steps call's steps as the plan's statuses.
    Map<String, Object?> steps(List<(String, String)> list) => {
      'steps': [
        for (final (status, title) in list) {'status': status, 'title': title},
      ],
    };

    Map<String, Object?> stepsCall(Map<String, Object?> rawInput) => {
      'update': {
        'sessionUpdate': 'tool_call',
        'toolCallId': 'st-1',
        'name': 'update_steps',
        'kind': 'other',
        'title': 'Run update_steps',
        'status': 'in_progress',
        'rawInput': rawInput,
      },
    };

    Map<String, Object?> stepsFollowUp(Map<String, Object?> fields) => {
      'update': {
        'sessionUpdate': 'tool_call_update',
        'toolCallId': 'st-1',
        ...fields,
      },
    };

    test('the latest steps become the plan, not tool calls', () async {
      final blocks = await playBlocks([
        stepsCall(steps([('in_progress', 'Read'), ('pending', 'Edit')])),
        stepsFollowUp({
          'status': 'completed',
          'rawInput': steps([('done', 'Read'), ('in_progress', 'Edit')]),
        }),
      ]);

      expect(blocks.whereType<ChatBlockToolCall>(), isEmpty);
      final plans = blocks.whereType<ChatBlockPlan>().toList();
      expect(plans, hasLength(1));
      expect(
        [for (final i in plans.single.items) (i.content, i.status)],
        [
          ('Read', ChatPlanItemStatus.completed),
          ('Edit', ChatPlanItemStatus.inProgress),
        ],
      );
    });

    test('steps that arrive in a later update still form the plan', () async {
      final blocks = await playBlocks([
        // No arguments yet, so nothing is shown.
        {
          'update': {
            'sessionUpdate': 'tool_call',
            'toolCallId': 'st-1',
            'name': 'update_steps',
            'status': 'pending',
          },
        },
        stepsFollowUp({
          'rawInput': steps([('pending', 'Read')]),
        }),
      ]);

      expect(blocks.whereType<ChatBlockToolCall>(), isEmpty);
      expect(blocks.whereType<ChatBlockPlan>(), hasLength(1));
    });

    test('steps that never read stay a tool call', () async {
      final blocks = await playBlocks([
        stepsCall({
          'steps': [
            {'status': 'maybe', 'title': 'Read'},
          ],
        }),
        stepsFollowUp({'status': 'completed'}),
      ]);

      expect(blocks.whereType<ChatBlockPlan>(), isEmpty);
      final calls = blocks.whereType<ChatBlockToolCall>().toList();
      expect(calls, hasLength(1));
      expect(
        (calls.single.toolName, calls.single.status),
        ('update_steps', 'completed'),
      );
    });

    test(
      'a call still waiting for its steps is shown when the turn ends',
      () async {
        final blocks = await playBlocks([
          {
            'update': {
              'sessionUpdate': 'tool_call',
              'toolCallId': 'st-1',
              'name': 'update_steps',
              'status': 'in_progress',
            },
          },
        ]);

        expect(blocks.whereType<ChatBlockPlan>(), isEmpty);
        final calls = blocks.whereType<ChatBlockToolCall>().toList();
        expect(
          (calls.single.toolName, calls.single.status),
          ('update_steps', 'in_progress'),
        );
      },
    );
  });

  test('a subagent call links the calls it made', () async {
    final calls = await play(capture('claude_code_subagent'));

    expect(calls, hasLength(2));
    expect(calls.first.toolName, 'Agent');
    expect(calls.first.parentToolCallId, isNull);
    expect(calls.last.parentToolCallId, calls.first.toolCallId);
    expect(calls.last.output, 'nested-1');
    expect(
      calls.first.input,
      'prompt: Run the shell command: echo nested-1. Reply with its output.\n'
      'model: haiku\n'
      'run_in_background: false',
    );
    expect(calls.last.input, isNull);
  });

  test('the whole output replaces the live output before it', () async {
    final calls = await play(capture('claude_code_shell_delta'));

    expect(calls.single.output, startsWith('Exit code 3\ntick 1\n'));
    expect('tick 1\n'.allMatches(calls.single.output!), hasLength(1));
  });

  test(
    'a failed Claude command shows the code its output starts with',
    () async {
      final calls = await play([
        toolUpdate({
          'title': 'python',
          'kind': 'execute',
          '_meta': {
            'claudeCode': {'toolName': 'Bash'},
          },
        }),
        liveOutput('Exit code 3\nboom'),
        toolUpdate({
          'status': 'failed',
          '_meta': {
            'terminal_exit': {'exit_code': 1},
          },
        }),
      ]);

      expect(
        (calls.single.status, calls.single.exitCode, calls.single.output),
        ('failed', 3, 'Exit code 3\nboom'),
      );
    },
  );

  test('a completed Claude command keeps its exit code', () async {
    final calls = await play([
      toolUpdate({
        'title': 'python',
        'kind': 'execute',
        '_meta': {
          'claudeCode': {'toolName': 'Bash'},
        },
      }),
      liveOutput('Exit code 3\nboom'),
      toolUpdate({
        'status': 'completed',
        '_meta': {
          'terminal_exit': {'exit_code': 0},
        },
      }),
    ]);

    expect((calls.single.status, calls.single.exitCode), ('completed', 0));
  });

  test('live output is stored once, when the call ends', () async {
    final calls = await play([
      toolUpdate({'title': 'build', 'kind': 'execute'}),
      for (var i = 0; i < 50; i++) liveOutput('line $i\n'),
      toolUpdate({'status': 'completed'}),
    ]);

    expect(
      events.whereType<ChatEventBlockUpserted>().where(
        (e) => e.block is ChatBlockToolCall,
      ),
      hasLength(2),
    );
    expect(calls.single.output, endsWith('line 49\n'));
  });

  test('live output does not split a message written meanwhile', () async {
    Map<String, Object?> text(String value) => {
      'update': {
        'sessionUpdate': 'agent_message_chunk',
        'content': {'type': 'text', 'text': value},
      },
    };
    await play([
      toolUpdate({'title': 'serve', 'kind': 'execute'}),
      text('Star'),
      liveOutput('up\n'),
      text('ted'),
    ]);

    expect(events.whereType<ChatEventMarkdownDelta>().single.text, 'ted');
  });

  test('a call still open when the turn ends keeps its output', () async {
    final calls = await play([
      toolUpdate({'title': 'serve', 'status': 'in_progress'}),
      liveOutput('listening\n'),
    ]);

    expect(calls.single.status, 'in_progress');
    expect(calls.single.output, 'listening\n');
  });

  test('a description sent before the call ends is not output', () async {
    final calls = await play([
      toolUpdate({
        'status': 'in_progress',
        'content': [
          {
            'type': 'content',
            'content': {'type': 'text', 'text': 'Runs the tests'},
          },
        ],
      }),
    ]);

    expect(calls.single.output, isNull);
  });

  test('an empty input neither shows nor erases one', () async {
    final calls = await play([
      toolUpdate({'title': 'Look', 'rawInput': <String, Object?>{}}),
      toolUpdate({
        'rawInput': {
          'query': 'x',
          'filters': ['a'],
        },
      }),
      toolUpdate({'status': 'completed', 'rawInput': <String, Object?>{}}),
    ]);

    expect(calls.single.input, 'query: x\nfilters: [\n  "a"\n]');
    final first = events
        .whereType<ChatEventBlockUpserted>()
        .map((e) => e.block)
        .whereType<ChatBlockToolCall>()
        .first;
    expect(first.input, isNull);
  });

  test('a command its title does not show whole is kept', () async {
    final calls = await play([
      toolUpdate({
        'title': 'Terminal',
        'kind': 'execute',
        'rawInput': {'command': 'npm test'},
      }),
    ]);

    expect(calls.single.input, 'command: npm test');
  });

  test('input over the limit keeps its start and says so', () async {
    final calls = await play([
      toolUpdate({
        'rawInput': {'prompt': 'a' * (toolInputMaxChars * 2)},
      }),
    ]);

    expect(calls.single.inputTruncated, isTrue);
    expect(calls.single.input, startsWith('prompt: aaa'));
    expect(calls.single.input, hasLength(toolInputMaxChars));
  });

  test('output over the limit keeps its end and says so', () async {
    final calls = await play([
      toolUpdate({
        'status': 'completed',
        'rawOutput': [for (var i = 0; i < 5000; i++) 'line $i of the log']
            .join('\n'),
      }),
    ]);

    final output = calls.single.output!;
    expect(calls.single.outputTruncated, isTrue);
    expect(output.length, lessThanOrEqualTo(toolOutputMaxChars));
    expect(output, startsWith('line '));
    expect(output, endsWith('line 4999 of the log'));
  });

  test('deduplicates host-separator image paths across location and '
      'resource_link updates', () async {
    final scratch = Directory(p.join(tempDir.path, 'scratch'))..createSync();
    final imagePath = p.join(scratch.path, 'pic.png');
    final calls = await play([
      toolUpdate({
        'toolCallId': 'img-1',
        'kind': 'read',
        'status': 'in_progress',
        'locations': [
          {'path': imagePath},
        ],
      }),
      toolUpdate({
        'toolCallId': 'img-1',
        'kind': 'read',
        'status': 'completed',
        'locations': [
          {'path': imagePath},
        ],
        'content': [
          {
            'type': 'content',
            'content': {'type': 'resource_link', 'uri': imagePath},
          },
        ],
      }),
    ], scratchPath: scratch.path);

    expect(calls.single.images, hasLength(1));
    expect(calls.single.images.single.fileName, 'pic.png');
    expect(calls.single.images.single.path, imagePath);
  });
}
