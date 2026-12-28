import 'package:acp_client/acp_client.dart';
import 'package:test/test.dart';

import 'support/in_memory_pipe.dart';

void main() {
  late InMemoryPipe pipe;
  late AcpClient client;

  setUp(() {
    pipe = InMemoryPipe();
    client = AcpClient(
      input: pipe.input,
      output: pipe.output,
      onAgentRequest: (request) =>
          throw AcpRpcError.methodNotFound(request.method),
    );
  });

  tearDown(() async {
    await client.close();
    pipe.dispose();
  });

  test('initialize declares terminal_output_delta and asyncTasks', () async {
    final result = client.initialize(
      clientName: 'agentic-hive',
      clientVersion: '1.2.3',
      terminalOutputDelta: true,
      asyncTasks: true,
    );

    final request = await pipe.nextMessage();
    expect(request['params'], {
      'protocolVersion': 1,
      'clientCapabilities': {
        'fs': {'readTextFile': false, 'writeTextFile': false},
        'terminal': false,
        '_meta': {
          'terminal_output_delta': true,
          'jetbrains': {
            'air': {
              'version': 1,
              'capabilities': ['asyncTasks'],
            },
          },
        },
      },
      'clientInfo': {'name': 'agentic-hive', 'version': '1.2.3'},
    });

    pipe.reply(request['id']! as int, {
      'protocolVersion': 1,
      'agentCapabilities': <String, Object?>{},
      '_meta': {
        'jetbrains': {
          'air': {
            'version': 1,
            'capabilities': ['asyncTasks'],
          },
        },
      },
    });

    final parsed = await result;
    expect(parsed.capabilities.asyncTasks, isTrue);
  });

  test('initialize parses asyncTasks from agentCapabilities._meta', () async {
    final result = client.initialize(
      clientName: 'agentic-hive',
      clientVersion: '1.2.3',
    );

    final request = await pipe.nextMessage();
    pipe.reply(request['id']! as int, {
      'protocolVersion': 1,
      'agentCapabilities': {
        '_meta': {
          'jetbrains': {
            'air': {
              'version': 1,
              'capabilities': ['asyncTasks'],
            },
          },
        },
      },
    });

    final parsed = await result;
    expect(parsed.capabilities.asyncTasks, isTrue);
  });

  test('parses async_task_spawned, progress, and state_update', () async {
    final updates = <AcpSessionUpdate>[];
    final sub = client.updates.listen(updates.add);
    addTearDown(sub.cancel);

    pipe
      ..notify('session/update', {
        'sessionId': 'sess-1',
        'update': {
          'sessionUpdate': 'async_task_spawned',
          'asyncTaskId': 'task-1',
          'name': 'Run timer',
          'taskType': 'shell',
          'description': 'Run timer in background',
          'canStop': true,
          'toolCallId': 'call-1',
        },
      })
      ..notify('session/update', {
        'sessionId': 'sess-1',
        'update': {
          'sessionUpdate': 'async_task_progress',
          'asyncTaskId': 'task-1',
          'outputFilePath': '/tmp/task-1.output',
        },
      })
      ..notify('session/update', {
        'sessionId': 'sess-1',
        'update': {
          'sessionUpdate': 'async_task_state_update',
          'asyncTaskId': 'task-1',
          'state': 'completed',
        },
      });

    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(updates, hasLength(3));

    final spawned = updates[0] as AcpAsyncTaskSpawned;
    expect(spawned.asyncTaskId, 'task-1');
    expect(spawned.name, 'Run timer');
    expect(spawned.taskType, 'shell');
    expect(spawned.description, 'Run timer in background');
    expect(spawned.canStop, isTrue);
    expect(spawned.toolCallId, 'call-1');

    final progress = updates[1] as AcpAsyncTaskProgress;
    expect(progress.asyncTaskId, 'task-1');
    expect(progress.outputFilePath, '/tmp/task-1.output');

    final state = updates[2] as AcpAsyncTaskStateUpdate;
    expect(state.asyncTaskId, 'task-1');
    expect(state.state, 'completed');
  });

  test('stopAsyncTask calls _session/async_task/stop', () async {
    final first = client.stopAsyncTask(
      sessionId: 'sess-1',
      asyncTaskId: 'task-1',
    );
    final req1 = await pipe.nextMessage();
    expect(req1['method'], '_session/async_task/stop');
    expect(req1['params'], {'sessionId': 'sess-1', 'asyncTaskId': 'task-1'});
    pipe.reply(req1['id']! as int, {'stopped': true});
    expect(await first, isTrue);

    final second = client.stopAsyncTask(
      sessionId: 'sess-1',
      asyncTaskId: 'task-1',
    );
    final req2 = await pipe.nextMessage();
    pipe.reply(req2['id']! as int, {'stopped': false});
    expect(await second, isFalse);
  });

  test('AcpToolCallFields reads isBackgrounded and commandText', () {
    final update = AcpSessionUpdate.fromParams({
      'sessionId': 'sess-1',
      'update': {
        'sessionUpdate': 'tool_call_update',
        'toolCallId': 'call-1',
        'rawInput': {'command': 'npm run dev'},
        '_meta': {
          'jetbrains': {
            'air': {
              'asyncTasks': {'backgrounded': true},
            },
          },
        },
      },
    }) as AcpToolCallUpdate;

    expect(update.isBackgrounded, isTrue);
    expect(update.commandText, 'npm run dev');
  });
}
