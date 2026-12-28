@Timeout(Duration(seconds: 60))
library;

import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/data/chats/drift_chat_repository.dart';
import 'package:agentic_hive_backend/src/data/chats/file_chat_folder_store.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_session_manager.dart';
import 'package:agentic_hive_backend/src/domain/nodes/claude_code_node.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  final now = DateTime.utc(2026, 12, 27, 12);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('chat_bg_shells_');
    db = AppDatabase.open(File(p.join(tempDir.path, 'app.db')));
  });

  tearDown(() async {
    await db.close();
    await deleteFolder(tempDir);
  });

  Future<(ChatSessionManager, DriftChatRepository, Chat)> createManager(
    Map<String, Object?> scenario, {
    Duration idleTimeout = const Duration(minutes: 30),
  }) async {
    final chats = DriftChatRepository(db);
    final folders = FileChatFolderStore(chatsDir: p.join(tempDir.path, 'c'));
    final manager = ChatSessionManager(
      chats: chats,
      folders: folders,
      idleTimeout: idleTimeout,
      profiles: [
        ClaudeCodeAcpNode(
          processLauncher: RedirectingDuplexLauncher(
            writeScenario(tempDir, scenario),
          ),
          resultContract: const FileResultContract(),
          agentPromptResolver: const ToolAgentResolver(),
        ),
      ],
      now: () => now,
    );
    addTearDown(manager.dispose);
    final targetPath = (await folders.createScratch('c-1')).valueOrNull!;
    final chat = Chat(
      id: 'c-1',
      title: '',
      targetKind: ChatTargetKind.scratch,
      targetPath: targetPath,
      harnessId: HarnessId.claudeCode,
      fullPermissions: true,
      createdAt: now,
      updatedAt: now,
      lastUsedAt: now,
    );
    await chats.create(chat);
    return (manager, chats, chat);
  }

  Future<void> waitUntil(Future<bool> Function() condition) async {
    while (!await condition()) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  test(
    'streams outputFilePath, ignores turn tasks, and emits finish divider',
    () async {
      final outputFile = File(p.join(tempDir.path, 'task-1.output'))
        ..writeAsStringSync('tick 1\ntick 2\n');

      final (manager, chats, chat) = await createManager({
        'initializeMeta': {
          'jetbrains': {
            'air': {
              'version': 1,
              'capabilities': ['asyncTasks'],
            },
          },
        },
        'steps': [
          {
            'update': {
              'sessionUpdate': 'tool_call',
              'toolCallId': 'call-1',
              'name': 'Bash',
              'kind': 'execute',
              'status': 'pending',
              'title': 'Terminal',
            },
          },
          {
            'update': {
              'sessionUpdate': 'tool_call_update',
              'toolCallId': 'call-1',
              'title': 'node ticker.js',
              'rawInput': {
                'command': 'node ticker.js --count=12',
                'description': 'Run interval timer',
                'run_in_background': true,
              },
            },
          },
          {
            'update': {
              'sessionUpdate': 'async_task_spawned',
              'asyncTaskId': 'task-1',
              'name': 'Run interval timer',
              'taskType': 'shell',
              'description': 'Run interval timer',
              'canStop': true,
              'toolCallId': 'call-1',
            },
          },
          {
            'update': {
              'sessionUpdate': 'async_task_progress',
              'asyncTaskId': 'task-1',
              'outputFilePath': outputFile.path,
            },
          },
          {
            'update': {
              'sessionUpdate': 'tool_call_update',
              'toolCallId': 'call-1',
              '_meta': {
                'terminal_output_delta': {
                  'terminal_id': 'call-1',
                  'data': 'Command running in background with ID: task-1.',
                },
                'jetbrains': {
                  'air': {
                    'asyncTasks': {'backgrounded': true},
                  },
                },
              },
            },
          },
          {
            'update': {
              'sessionUpdate': 'tool_call_update',
              'toolCallId': 'call-1',
              'status': 'completed',
              '_meta': {
                'terminal_exit': {'terminal_id': 'call-1', 'exit_code': 0},
              },
            },
          },
          // Claude Code spawns a turn task when a background shell finishes;
          // it must NOT appear in backgroundShells.
          {
            'update': {
              'sessionUpdate': 'async_task_spawned',
              'asyncTaskId': 'task-turn',
              'name': 'Claude is working',
              'taskType': 'turn',
              'canStop': true,
            },
          },
          {
            'update': {
              'sessionUpdate': 'async_task_state_update',
              'asyncTaskId': 'task-1',
              'state': 'completed',
            },
          },
          {
            'respond': {'stopReason': 'end_turn'},
          },
        ],
      });

      final events = <ChatEventPayload>[];
      final sub = manager.events.listen(events.add);
      addTearDown(sub.cancel);
      manager.viewed(chat.id, 'v1');

      final done = manager.events.firstWhere((e) => e is ChatEventTurnFinished);
      await manager.send(chat, 'Start timer');
      await done;
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final shells = manager.backgroundShells(chat.id);
      expect(shells, hasLength(1));
      final shell = shells.single;
      expect(shell.id, 'task-1');
      expect(shell.name, 'Run interval timer');
      expect(shell.command, 'node ticker.js --count=12');
      expect(shell.status, ChatBackgroundShellStatus.completed);
      expect(shell.output, 'tick 1\ntick 2\n');
      expect(shell.canStop, isFalse);

      // Output delta emitted from outputFilePath (and NOT the detach message).
      final deltas = events
          .whereType<ChatEventBackgroundShellOutputDelta>()
          .toList();
      expect(deltas.map((d) => d.text).join(), 'tick 1\ntick 2\n');

      // Conversation contains the persisted finish divider.
      final detail = (await chats.getDetail(chat.id)).valueOrNull!;
      final dividers = detail.blocks.whereType<ChatBlockDivider>().toList();
      expect(
        dividers.any(
          (d) =>
              d.kind == ChatDividerKind.backgroundShellCompleted &&
              d.label == 'Run interval timer',
        ),
        isTrue,
      );

      // Initialize declared terminal_output_delta and asyncTasks.
      final initLines = File(p.join(chat.targetPath, 'initialize.jsonl'))
          .readAsLinesSync();
      final initParams = jsonDecode(initLines.first) as Map<String, Object?>;
      expect(
        initParams['clientCapabilities'],
        containsPair('_meta', {
          'terminal_output_delta': true,
          'jetbrains': {
            'air': {
              'version': 1,
              'capabilities': ['asyncTasks'],
            },
          },
        }),
      );
    },
  );

  test(
    'streams terminal_output_delta and stops running shell via ACP',
    () async {
      final (manager, chats, chat) = await createManager({
        'steps': [
          {
            'update': {
              'sessionUpdate': 'tool_call',
              'toolCallId': 'call-1',
              'name': 'exec_command',
              'kind': 'execute',
              'status': 'in_progress',
              'rawInput': {'command': 'npm run watch'},
            },
          },
          {
            'update': {
              'sessionUpdate': 'async_task_spawned',
              'asyncTaskId': 'task-1',
              'name': 'Watch build',
              'taskType': 'shell',
              'canStop': true,
              'toolCallId': 'call-1',
            },
          },
          {
            'update': {
              'sessionUpdate': 'tool_call_update',
              'toolCallId': 'call-1',
              '_meta': {
                'terminal_output_delta': {
                  'terminal_id': 'call-1',
                  'data': 'watching...\n',
                },
              },
            },
          },
          {
            'respond': {'stopReason': 'end_turn'},
          },
        ],
      });

      final events = <ChatEventPayload>[];
      final sub = manager.events.listen(events.add);
      addTearDown(sub.cancel);
      // Do NOT add a viewer: the running background shell must keep the
      // session alive after the turn ends!
      final done = manager.events.firstWhere((e) => e is ChatEventTurnFinished);
      await manager.send(chat, 'Watch');
      await done;
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(manager.isLive(chat.id), isTrue);
      final running = manager.backgroundShells(chat.id).single;
      expect(running.status, ChatBackgroundShellStatus.running);
      expect(running.output, 'watching...\n');
      expect(running.command, 'npm run watch');

      final stopped = await manager.stopBackgroundShell(chat.id, 'task-1');
      expect(stopped.isSuccess, isTrue);
      expect(stopped.valueOrNull!.status, ChatBackgroundShellStatus.stopped);
      expect(stopped.valueOrNull!.canStop, isFalse);

      // Verify _session/async_task/stop was sent to the adapter.
      final stopLines = File(p.join(chat.targetPath, 'async_task_stop.jsonl'))
          .readAsLinesSync();
      expect(jsonDecode(stopLines.single), {
        'sessionId': 'sess-1',
        'asyncTaskId': 'task-1',
      });

      // The stopped divider is saved asynchronously after stop returns.
      Future<bool> hasStoppedDivider() async {
        final detail = (await chats.getDetail(chat.id)).valueOrNull!;
        return detail.blocks.whereType<ChatBlockDivider>().any(
          (d) =>
              d.kind == ChatDividerKind.backgroundShellStopped &&
              d.label == 'Watch build',
        );
      }

      await waitUntil(hasStoppedDivider);
      expect(await hasStoppedDivider(), isTrue);
    },
  );

  test('harness without asyncTasks shows ordinary tool calls only', () async {
    final (manager, chats, chat) = await createManager({
      'steps': [
        {
          'update': {
            'sessionUpdate': 'tool_call',
            'toolCallId': 'call-1',
            'name': 'run_command',
            'kind': 'execute',
            'status': 'completed',
            'title': 'echo hi',
            'rawOutput': {'output': 'hi\n', 'exit_code': 0},
          },
        },
        {
          'respond': {'stopReason': 'end_turn'},
        },
      ],
    });

    manager.viewed(chat.id, 'v1');
    final done = manager.events.firstWhere((e) => e is ChatEventTurnFinished);
    await manager.send(chat, 'Say hi');
    await done;

    expect(manager.backgroundShells(chat.id), isEmpty);
    // The command stays an ordinary tool call row in the conversation.
    final detail = (await chats.getDetail(chat.id)).valueOrNull!;
    final row = detail.blocks.whereType<ChatBlockToolCall>().single;
    expect(row.title, 'echo hi');
    expect(row.output, 'hi\n');
    final missing = await manager.stopBackgroundShell(chat.id, 'unknown');
    expect(missing.failureOrNull, isA<NotFoundFailure>());
  });
}
