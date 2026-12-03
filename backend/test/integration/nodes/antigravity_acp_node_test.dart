@Timeout(Duration(seconds: 60))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_session_gate.dart';
import 'package:agentic_hive_backend/src/domain/nodes/antigravity_node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/cancel_signal.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_execution_context.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_outcome.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../../support/fake_acp_support.dart';

const Map<String, Object?> _report = {
  'report': {'status': 'success'},
};
const Map<String, Object?> _respond = {
  'respond': {'stopReason': 'end_turn'},
};

Map<String, Object?> _permission(String title, String kind) => {
  'request': {
    'method': 'session/request_permission',
    'params': {
      'sessionId': 'sess-1',
      'toolCall': {'toolCallId': 'c', 'title': title, 'kind': kind},
      'options': [
        {'optionId': 'once', 'name': 'Once', 'kind': 'allow_once'},
        {'optionId': 'always', 'name': 'Always', 'kind': 'allow_always'},
        {'optionId': 'no', 'name': 'No', 'kind': 'reject_once'},
      ],
    },
  },
};

const List<Map<String, Object?>> _modeOptions = [
  {
    'id': 'model',
    'name': 'Model',
    'category': 'model',
    'options': [
      {'value': 'yolo', 'name': 'A model named like the mode'},
    ],
  },
  {
    'id': 'mode',
    'name': 'Mode',
    'category': 'mode',
    'options': [
      {'value': 'default', 'name': 'Default'},
      {'value': 'yolo', 'name': 'YOLO'},
    ],
  },
];

Map<String, Object?> _option(String category, List<String> values) => {
  'id': category,
  'name': category,
  'category': category,
  'options': [
    for (final value in values) {'value': value, 'name': value},
  ],
};

final Map<String, Object?> _modelOption = _option('model', [
  'model-a',
  'model-b',
]);

/// `model-b` offers no reasoning levels and `model-c` only two.
final Map<String, Object?> _modelScenario = {
  'configOptions': [
    _modelOption,
    _option('thought_level', ['low', 'medium', 'high']),
  ],
  'configOptionsAfter': {
    'model-b': [_modelOption],
    'model-c': [
      _modelOption,
      _option('thought_level', ['low', 'high']),
    ],
  },
};

/// A launcher that cannot start anything.
final class _FailingLauncher implements DuplexProcessLauncher {
  const new();

  @override
  Future<Result<DuplexProcess>> start(ProcessInvocation invocation) async =>
      const FailureResult(NodeExecutionFailure('no launch'));
}

/// Kills for real but never confirms the exit.
final class _UnconfirmedLauncher implements DuplexProcessLauncher {
  new(this._inner);

  final DuplexProcessLauncher _inner;

  @override
  Future<Result<DuplexProcess>> start(ProcessInvocation invocation) async {
    final process = (await _inner.start(invocation)).valueOrNull!;
    return Success(_UnconfirmedProcess(process));
  }
}

final class _UnconfirmedProcess implements DuplexProcess {
  new(this._inner);

  final DuplexProcess _inner;

  @override
  Stream<List<int>> get stdout => _inner.stdout;

  @override
  Stream<List<int>> get stderr => _inner.stderr;

  @override
  StreamSink<List<int>> get stdin => _inner.stdin;

  @override
  Future<int> get exitCode => _inner.exitCode;

  @override
  Future<Result<void>> killTree() async {
    await _inner.killTree();
    return const FailureResult(NodeExecutionFailure('not confirmed'));
  }
}

void main() {
  late Directory workspace;
  late Directory side;
  late RedirectingDuplexLauncher launcher;
  late List<(String, String)> output;
  var runs = 0;
  var runId = '';

  setUp(() {
    workspace = Directory.systemTemp.createTempSync('hive_acp_ws_');
    side = Directory.systemTemp.createTempSync('hive_acp_side_');
    output = <(String, String)>[];
  });

  tearDown(() async {
    await deleteFolder(workspace);
    await deleteFolder(side);
  });

  Future<Result<NodeOutcome>> run(
    List<Map<String, Object?>> steps, {
    Map<String, Object?> scenario = const {},
    JsonMap config = const {},
    bool fullPermissions = false,
    List<RunAttachmentFile> attachments = const [],
    List<String> allowed = const [],
    List<String> denied = const [],
    CancelSignal? cancelSignal,
    AcpSessionGate? gate,
    Future<Result<String>> Function(PermissionRequest)? requestPermission,
  }) {
    launcher = RedirectingDuplexLauncher(
      writeScenario(side, {...scenario, 'steps': steps}),
    );
    final node = AntigravityNode(
      sessionGate: gate ?? AcpSessionGate(),
      processLauncher: launcher,
      resultContract: const FileResultContract(),
      agentPromptResolver: ToolAgentResolver(allowed: allowed, denied: denied),
    );
    runId = 'acp-run-${runs++}';
    return node
        .execute(
          NodeExecutionContext(
            runId: runId,
            nodeId: 'node-1',
            targetFolder: workspace.path,
            resultJsonPath: p.join(side.path, 'results', 'r.json'),
            fullPermissions: fullPermissions,
            runAttachments: attachments,
            cancelSignal: cancelSignal,
            requestPermission: requestPermission,
            config: {
              'agentId': 'dev',
              'additionalInstructions': 'PROMPT MARKER',
              ...config,
            },
            onOutput: (stream, line) => output.add((stream, line)),
          ),
        )
        .then((result) {
          // Shown only when the test fails, so a CI flake names its cause.
          printOnFailure(
            'run $runId: ${result.failureOrNull?.message ?? 'succeeded'}\n'
            '${output.map((o) => '${o.$1}: ${o.$2}').join('\n')}',
          );
          return result;
        });
  }

  Object? recorded(String name) =>
      jsonDecode(File(p.join(workspace.path, name)).readAsStringSync());

  List<Map<String, Object?>> recordedLines(String name) =>
      File(p.join(workspace.path, name))
          .readAsLinesSync()
          .map((line) => jsonDecode(line) as Map<String, Object?>)
          .toList();

  List<Object?> chosenOptions() => [
    for (final reply in recordedLines('replies.jsonl'))
      ((reply['result']! as Map)['outcome'] as Map)['optionId'],
  ];

  String stored(String stream) =>
      output.where((o) => o.$1 == stream).map((o) => o.$2).join('\n');

  void expectSucceeded(Result<NodeOutcome> result) => expect(
    result.valueOrNull?.outputLabel,
    NodeOutput.onSuccess,
    reason: 'run failed: ${result.failureOrNull?.message}\n${stored('stderr')}',
  );

  bool exists(String name) => File(p.join(workspace.path, name)).existsSync();

  test('handshake, updates and a report succeed over agy acp', () async {
    final attachment = p.join(side.path, 'attachments', 'a.txt');

    final result = await run(
      [
        {
          'update': {
            'sessionUpdate': 'available_commands_update',
            'availableCommands': <Object?>[],
          },
        },
        {
          'update': {'sessionUpdate': 'usage_update', 'used': 1, 'size': 2},
        },
        {
          'update': {
            'sessionUpdate': 'agent_message_chunk',
            'content': {'type': 'text', 'text': 'VISIBLE'},
          },
        },
        _report,
        _respond,
      ],
      config: {
        'extraArgs': ['--extra'],
      },
      attachments: [RunAttachmentFile(path: attachment, fileName: 'a.txt')],
    );

    expect(result.valueOrNull?.outputLabel, NodeOutput.onSuccess);
    expect(launcher.invocations.single.executable, 'agy');
    expect(recorded('argv.json'), [
      'acp',
      '--add-dir',
      p.join(side.path, 'results'),
      '--add-dir',
      p.dirname(attachment),
      '--extra',
    ]);
    expect(
      launcher.invocations.single.arguments.join(' '),
      isNot(contains('PROMPT MARKER')),
    );
    final prompt = jsonEncode(recorded('prompt.json'));
    expect(prompt, contains('PROMPT MARKER'));
    expect(prompt, contains('Do not use native question tools'));
    expect(prompt, contains('`questions: [{question, suggestions?}]`'));
    expect(
      (recorded('session_new.json')! as Map).containsKey(
        'additionalDirectories',
      ),
      isFalse,
    );
    expect((recorded('session_new.json')! as Map)['mcpServers'], [
      {
        'name': 'hive',
        'command': 'hive-mcp',
        'args': ['--run-id', 'r'],
        'env': [
          {'name': 'HIVE_TEST_RUN_ID', 'value': runId},
        ],
      },
    ]);
    expect(recorded('env.json'), {'HIVE_TEST_RUN_ID': runId});
    final stdout = stored('stdout');
    expect(stdout, contains('VISIBLE'));
    expect(stdout, contains('end_turn'));
    for (final hidden in [
      'PROMPT MARKER',
      'tier',
      'available_commands_update',
      'usage_update',
    ]) {
      expect(stdout, isNot(contains(hidden)));
    }
  });

  test('every attempt starts a new process', () async {
    await run([_report, _respond]);
    final first = launcher;
    await run([_respond]);

    expect(first.invocations, hasLength(1));
    expect(launcher.invocations, hasLength(1));
    expect(recorded('argv.json'), contains('acp'));
  });

  test('answers permissions with Full permissions off', () async {
    final result = await run(
      [
        _permission('shell', 'execute'),
        _permission('report_result', 'other'),
        _permission('Read file', 'read'),
        _report,
        _respond,
      ],
      scenario: {'configOptions': _modeOptions},
      allowed: ['read'],
    );

    expectSucceeded(result);
    expect(chosenOptions(), ['no', 'once', 'once']);
    expect(
      File(p.join(workspace.path, 'set_config.jsonl')).existsSync(),
      isFalse,
    );
  });

  group('permission request pause', () {
    final edit = _permission('Edit a.txt', 'edit')['request'];
    final ask = {'request': edit};
    const timeout = {'timeoutSeconds': 3};

    Future<void> waitFor(bool Function() condition) async {
      for (var i = 0; !condition() && i < 200; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }

    test('sends the human choice back and asks nothing else', () async {
      final asked = <PermissionRequest>[];

      final result = await run(
        [
          _permission('report_result', 'other'),
          _permission('Read file', 'read'),
          ask,
          _report,
          _respond,
        ],
        allowed: ['read'],
        requestPermission: (request) async {
          asked.add(request);
          return const Success('always');
        },
      );

      expectSucceeded(result);
      expect(chosenOptions(), ['once', 'once', 'always']);
      expect(asked.single.toolTitle, 'Edit a.txt');
      expect(asked.single.harness, HarnessId.antigravity);
    });

    test('Full permissions never asks', () async {
      var asked = 0;

      final result = await run(
        [ask, _report, _respond],
        fullPermissions: true,
        requestPermission: (_) async {
          asked++;
          return const Success('no');
        },
      );

      expectSucceeded(result);
      expect(asked, 0);
      expect(chosenOptions(), ['once']);
    });

    test('answers cancelled when the pause was cancelled', () async {
      final result = await run(
        [ask, _report, _respond],
        requestPermission: (_) async =>
            const FailureResult(ConflictFailure('cancelled')),
      );

      expectSucceeded(result);
      expect(
        (recordedLines('replies.jsonl').single['result']! as Map)['outcome'],
        {'outcome': 'cancelled'},
      );
    });

    test('time waiting for the human does not count toward the timeout, even '
        'with overlapping requests', () async {
      var asked = 0;

      final result = await run(
        [
          {
            'requests': [edit, edit],
          },
          _report,
          _respond,
        ],
        config: timeout,
        requestPermission: (_) async {
          // The first answer arrives while the second is still pending.
          final wait = asked++ == 0 ? 0 : 5;
          await Future<void>.delayed(Duration(seconds: wait));
          return const Success('once');
        },
      );

      expect(result.valueOrNull?.outputLabel, NodeOutput.onSuccess);
      expect(chosenOptions(), ['once', 'once']);
    });

    test('the timeout runs again after the answer', () async {
      final result = await run(
        [
          ask,
          {'ignoreCancel': true},
        ],
        config: timeout,
        requestPermission: (_) async => const Success('once'),
      );

      expect(result.failureOrNull?.message, contains('timed out after 3s'));
    });

    test('a cancel answers the pending request cancelled', () async {
      final signal = CancelSignal();
      final asked = Completer<void>();
      final result = run(
        [
          {
            'requests': [edit],
          },
          {
            'respond': {'stopReason': 'cancelled'},
          },
        ],
        cancelSignal: signal,
        requestPermission: (_) {
          asked.complete();
          return Completer<Result<String>>().future;
        },
      );
      await asked.future;
      final turn = Stopwatch()..start();

      await signal.request();

      // Answered at once, so the turn ends without using up the cancel grace.
      expect(turn.elapsed, lessThan(const Duration(seconds: 2)));
      expect((await result).failureOrNull?.message, 'ACP session cancelled.');
      expect(recorded('cancel.json'), {'sessionId': 'sess-1'});
      expect(
        (recordedLines('replies.jsonl').single['result']! as Map)['outcome'],
        {'outcome': 'cancelled'},
      );
    });

    test('a request that arrives after the cancel is not asked', () async {
      final signal = CancelSignal();
      var asked = 0;
      final result = run(
        [
          {'spawnChild': true},
          {'requestAfterCancel': edit},
          {
            'respond': {'stopReason': 'cancelled'},
          },
        ],
        cancelSignal: signal,
        requestPermission: (_) {
          asked++;
          return Completer<Result<String>>().future;
        },
      );
      await waitFor(() => exists('child.pid'));

      await signal.request();
      await result;

      expect(asked, 0);
      expect(
        (recordedLines('replies.jsonl').single['result']! as Map)['outcome'],
        {'outcome': 'cancelled'},
      );
    });

    test('a crash while a request is pending ends the attempt', () async {
      final result = await run([
        {'unansweredRequest': edit},
        {'sleep': 500},
        {'crash': true},
      ], requestPermission: (_) => Completer<Result<String>>().future);

      expect(result.failureOrNull, isA<NodeExecutionFailure>());
    });

    test('keeps the Antigravity slot while paused', () async {
      final gate = AcpSessionGate();
      final answer = Completer<Result<String>>();
      var asked = false;
      final paused = run(
        [ask, _report, _respond],
        gate: gate,
        requestPermission: (_) {
          asked = true;
          return answer.future;
        },
      );
      await waitFor(() => asked);
      final pausedLauncher = launcher;

      var acquired = false;
      final next = gate.acquire().then((release) {
        acquired = true;
        return release;
      });
      await pumpEventQueue();
      expect(acquired, isFalse);

      answer.complete(const Success('once'));
      await paused;
      (await next)!();
      expect(pausedLauncher.invocations, hasLength(1));
    });
  });

  test('Full permissions sets the bypass mode, allows once and still rejects '
      'denied tools', () async {
    await run(
      [
        _permission('shell', 'execute'),
        _permission('Read file', 'read'),
        _report,
        _respond,
      ],
      scenario: {'configOptions': _modeOptions},
      fullPermissions: true,
      denied: ['read'],
    );

    expect(chosenOptions(), ['once', 'no']);
    expect(recordedLines('set_config.jsonl').single, {
      'sessionId': 'sess-1',
      'configId': 'mode',
      'value': 'yolo',
      'type': 'id',
    });
  });

  test('declines native questions and answers -32601 to unknown requests, '
      'including a malformed permission', () async {
    final result = await run([
      {
        'request': {
          'method': 'elicitation/create',
          'params': {'sessionId': 'sess-1', 'message': 'Which one?'},
        },
      },
      {
        'request': {
          'method': 'fs/read_text_file',
          'params': <String, Object?>{},
        },
      },
      {
        'request': {
          'method': 'session/request_permission',
          'params': <String, Object?>{},
        },
      },
      _report,
      _respond,
    ]);

    expect(result.isSuccess, isTrue);
    final replies = recordedLines('replies.jsonl');
    expect(replies[0]['result'], {'action': 'decline'});
    expect((replies[1]['error']! as Map)['code'], -32601);
    expect((replies[2]['error']! as Map)['code'], -32601);
  });

  for (final error in [
    {'code': -32000, 'message': 'login needed'},
    {'code': -32603, 'message': 'Not authenticated'},
  ]) {
    test('maps "${error['message']}" to an authentication failure', () async {
      final result = await run([
        {'errorResponse': error},
      ]);

      expect(result.failureOrNull, isA<HarnessAuthenticationFailure>());
    });
  }

  test('maps an error during initialize too', () async {
    final result = await run(
      [],
      scenario: {
        'initializeError': {'code': -32000, 'message': 'login needed'},
      },
    );

    expect(result.failureOrNull, isA<HarnessAuthenticationFailure>());
  });

  const quota = <String, Object?>{
    'errorResponse': {
      'code': -32603,
      'message': 'Internal error',
      'data': {'reason': 'RESOURCE_EXHAUSTED'},
    },
  };

  test('maps a rate limit without a report to a rate limit failure', () async {
    final result = await run([quota]);

    expect(result.failureOrNull, isA<HarnessRateLimitFailure>());
  });

  test('classifies by the ACP error, not by noise on stderr', () async {
    final result = await run([
      {'stderr': 'telemetry upload: unauthorized'},
      quota,
    ]);

    expect(result.failureOrNull, isA<HarnessRateLimitFailure>());
  });

  test('ignores a rate limit after an accepted report', () async {
    final result = await run([_report, quota]);

    expect(result.valueOrNull?.outputLabel, NodeOutput.onSuccess);
  });

  test('any other ACP error is an infrastructure failure shown in the log', () {
    return run([
      _report,
      {
        'errorResponse': {'code': -32603, 'message': 'boom'},
      },
    ]).then((result) {
      expect(result.failureOrNull, isA<NodeExecutionFailure>());
      expect(stored('stderr'), contains('ACP error -32603: boom'));
    });
  });

  test('kills the whole tree of an agent that stays alive after its '
      'response', () async {
    final result = await run([
      {'spawnChild': true},
      _report,
      {'hangAfterResponse': true},
      _respond,
    ]);

    expect(result.valueOrNull?.outputLabel, NodeOutput.onSuccess);
    expect(isProcessAlive(recorded('child.pid')! as int), isFalse);
  });

  test('a crash before the response fails even with a report, and shows the '
      'CLI error', () async {
    final result = await run([
      {'stderr': 'agy: kaboom'},
      _report,
      {'crash': true},
    ]);

    expect(
      result.failureOrNull,
      isA<NodeExecutionFailure>().having((f) => f.exitCode, 'exitCode', 3),
    );
    expect(stored('stderr'), contains('agy: kaboom'));
    expect(stored('stderr'), contains('exited before the prompt response'));
  });

  test('exit 0 before the response is a failure', () async {
    final result = await run([
      _report,
      {'exitZeroNoResponse': true},
    ]);

    expect(
      result.failureOrNull,
      isA<NodeExecutionFailure>().having((f) => f.exitCode, 'exitCode', 1),
    );
  });

  AntigravityNode nodeWith(
    DuplexProcessLauncher processLauncher, {
    AcpSessionGate? gate,
  }) => AntigravityNode(
    sessionGate: gate ?? AcpSessionGate(),
    processLauncher: processLauncher,
    resultContract: const FileResultContract(),
    agentPromptResolver: const ToolAgentResolver(),
  );

  NodeExecutionContext plainContext() => NodeExecutionContext(
    runId: 'acp-plain',
    nodeId: 'node-1',
    targetFolder: workspace.path,
    config: const {'additionalInstructions': 'x'},
  );

  test('returns the launch failure', () async {
    final result = await nodeWith(const _FailingLauncher())
        .execute(plainContext());

    expect(result.failureOrNull?.message, 'no launch');
  });

  test('is not done when the tree kill is not confirmed', () async {
    final result = await nodeWith(
      _UnconfirmedLauncher(
        RedirectingDuplexLauncher(
          writeScenario(side, {
            'steps': [_report, _respond],
          }),
        ),
      ),
    ).execute(plainContext());

    expect(result.failureOrNull?.message, 'not confirmed');
  });

  test('passes no MCP server without a hive-mcp command', () async {
    final result = await nodeWith(
      RedirectingDuplexLauncher(
        writeScenario(side, {
          'steps': [_respond],
        }),
      ),
    ).runHarness(plainContext(), workingDirectory: workspace.path, prompt: 'p');

    expect(result.valueOrNull?.exitCode, 0);
    expect((recorded('session_new.json')! as Map)['mcpServers'], isEmpty);
  });

  test('notices a crash while a child still holds stdout open', () async {
    addTearDown(
      () =>
          Process.killPid(recorded('child.pid')! as int, ProcessSignal.sigkill),
    );

    final result = await run([
      {'spawnStdoutHolder': true},
      {'crash': true},
    ]).timeout(const Duration(seconds: 30));

    expect(
      result.failureOrNull,
      isA<NodeExecutionFailure>().having((f) => f.exitCode, 'exitCode', 3),
    );
  });

  test('fails when the agent closes stdout but stays alive', () async {
    final result = await run([
      _report,
      {'closeStdout': true},
      {'hang': true},
    ]);

    expect(
      result.failureOrNull,
      isA<NodeExecutionFailure>().having((f) => f.exitCode, 'exitCode', 1),
    );
  });

  test('keeps at most 1 MiB of stderr, while logging every line', () async {
    final line = 'x' * (600 * 1024);

    final result = await nodeWith(
      RedirectingDuplexLauncher(
        writeScenario(side, {
          'steps': [
            {'stderr': line},
            {'stderr': line},
            _respond,
          ],
        }),
      ),
    ).runHarness(plainContext(), workingDirectory: workspace.path, prompt: 'p');

    expect(result.valueOrNull!.stderr.trim(), line);
  });

  test('a response without a report is a failure', () async {
    final result = await run([_respond]);

    expect(result.failureOrNull?.message, contains('without submitting'));
  });

  test('the node timeout kills the tree', () async {
    final result = await run(
      [
        {'spawnChild': true},
        {'ignoreCancel': true},
      ],
      config: {'timeoutSeconds': 5},
    );

    expect(result.failureOrNull?.message, contains('timed out after 5s'));
    expect(recorded('cancel.json'), {'sessionId': 'sess-1'});
    expect(isProcessAlive(recorded('child.pid')! as int), isFalse);
  });

  test('a timeout ends a turn that honors session/cancel', () async {
    final result = await run(
      [
        {'hangUntilCancel': true},
      ],
      config: {'timeoutSeconds': 5},
    );

    expect(result.failureOrNull?.message, contains('timed out after 5s'));
    expect(recorded('cancel.json'), {'sessionId': 'sess-1'});
  });

  test('a timeout during the handshake sends no cancel', () async {
    final result = await run(
      [],
      scenario: {'hangOnSessionNew': true},
      config: {'timeoutSeconds': 5},
    );

    expect(result.failureOrNull?.message, contains('timed out after 5s'));
    expect(exists('cancel.json'), isFalse);
  });

  test('an already cancelled attempt launches nothing', () async {
    final signal = CancelSignal();
    await signal.request();

    final result = await run([_respond], cancelSignal: signal);

    expect(result.failureOrNull?.message, contains('cancelled before'));
    expect(launcher.invocations, isEmpty);
  });

  test('a cancel before the prompt never starts a turn', () async {
    final signal = CancelSignal();
    final result = run(
      [_report, _respond],
      scenario: {..._modelScenario, 'answerConfigAfterCancel': true},
      config: {'model': 'model-a'},
      cancelSignal: signal,
    );
    for (var i = 0; !exists('set_config.jsonl') && i < 200; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }

    await signal.request();

    expect((await result).failureOrNull?.message, 'ACP session cancelled.');
    expect(recorded('cancel.json'), {'sessionId': 'sess-1'});
    expect(exists('prompt.json'), isFalse);
  });

  group('model and effort', () {
    Future<Result<NodeOutcome>> apply(
      JsonMap config, {
      Map<String, Object?>? scenario,
      bool fullPermissions = false,
    }) => run(
      [_report, _respond],
      scenario: scenario ?? _modelScenario,
      config: config,
      fullPermissions: fullPermissions,
    );

    List<String> sent() => [
      for (final line in recordedLines('set_config.jsonl'))
        '${line['configId']}=${line['value']}',
    ];

    test('sets the model first, then the effort', () async {
      final result = await apply({'model': ' model-a ', 'effort': 'high'});

      expect(result.valueOrNull?.outputLabel, NodeOutput.onSuccess);
      expect(sent(), ['model=model-a', 'thought_level=high']);
      expect(stored('stderr'), isNot(contains('Warning')));
    });

    test('migrated family and effort apply model and thought_level', () async {
      final result = await apply(
        {'model': 'gemini-4-neon', 'effort': 'medium'},
        scenario: {
          'configOptions': [
            _option('model', ['gemini-4-neon']),
            _option('thought_level', ['low', 'medium', 'high']),
          ],
        },
      );

      expect(result.valueOrNull?.outputLabel, NodeOutput.onSuccess);
      expect(sent(), ['model=gemini-4-neon', 'thought_level=medium']);
    });

    test('an unknown model fails with the harness message and the offered '
        'values, before the prompt', () async {
      final result = await apply(
        {'model': 'nope', 'effort': 'high'},
        scenario: {
          ..._modelScenario,
          'setConfigErrors': {
            'nope': {'code': -32602, 'message': 'Unknown model nope'},
          },
        },
      );

      expect(result.failureOrNull, isA<NodeExecutionFailure>());
      expect(
        result.failureOrNull?.message,
        allOf(
          contains('Unknown model nope'),
          contains('Offered models: model-a, model-b.'),
        ),
      );
      expect(sent(), ['model=nope']);
      expect(exists('prompt.json'), isFalse);
      expect(stored('stderr'), contains('Unknown model nope'));
    });

    test('a rejected model lists none when none are offered', () async {
      final result = await apply(
        {'model': 'nope'},
        scenario: {
          'configOptions': [_option('model', [])],
          'setConfigErrors': {
            'nope': {'code': -32602, 'message': 'bad'},
          },
        },
      );

      expect(result.failureOrNull?.message, contains('Offered models: none.'));
    });

    test('an unoffered effort is ignored with a warning', () async {
      final result = await apply({'effort': 'max'});

      expect(result.isSuccess, isTrue);
      expect(exists('set_config.jsonl'), isFalse);
      expect(stored('stderr'), contains('Effort "max" is not offered'));
    });

    test('a harness-specific level is sent unchanged', () async {
      await apply(
        {'effort': 'xhigh'},
        scenario: {
          'configOptions': [
            _option('thought_level', ['low', 'xhigh']),
          ],
        },
      );

      expect(sent(), ['thought_level=xhigh']);
      expect(stored('stderr'), isNot(contains('Warning')));
    });

    test('max offered is sent without a warning', () async {
      await apply(
        {'effort': 'max'},
        scenario: {
          'configOptions': [
            _option('thought_level', ['low', 'max', 'high']),
          ],
        },
      );

      expect(sent(), ['thought_level=max']);
      expect(stored('stderr'), isNot(contains('Warning')));
    });

    test('a model without levels ignores the effort with a warning', () async {
      final result = await apply({'model': 'model-b', 'effort': 'low'});

      expect(result.isSuccess, isTrue);
      expect(sent(), ['model=model-b']);
      expect(
        stored('stderr'),
        contains(
          'Warning: Effort "low" ignored: the model offers no reasoning '
          'levels.',
        ),
      );
    });

    test('an empty level list counts as no levels', () async {
      final result = await apply(
        {'effort': 'max'},
        scenario: {
          'configOptions': [_option('thought_level', [])],
        },
      );

      expect(result.isSuccess, isTrue);
      expect(exists('set_config.jsonl'), isFalse);
      expect(stored('stderr'), contains('no reasoning levels'));
    });

    test('reads the levels again after setting the model', () async {
      await apply(
        {'model': 'model-c', 'effort': 'high'},
        scenario: {
          ..._modelScenario,
          'configOptions': [
            _modelOption,
            _option('thought_level', ['low', 'medium']),
          ],
        },
      );

      expect(sent(), ['model=model-c', 'thought_level=high']);
    });

    test('an unoffered effort below max is ignored with a warning', () async {
      final result = await apply({'model': 'model-c', 'effort': 'medium'});

      expect(result.isSuccess, isTrue);
      expect(sent(), ['model=model-c']);
      expect(
        stored('stderr'),
        contains(
          'Warning: Effort "medium" is not offered (offered: low, high); '
          'Effort ignored.',
        ),
      );
    });

    test('sets the effort without a model', () async {
      await apply({'effort': 'low'});

      expect(sent(), ['thought_level=low']);
    });

    for (final config in <JsonMap>[
      {},
      {'model': '  '},
      {'effort': ''},
      {'effort': '  '},
    ]) {
      test('sets nothing for $config', () async {
        final result = await apply(config);

        expect(result.isSuccess, isTrue);
        expect(exists('set_config.jsonl'), isFalse);
      });
    }

    test('warns when the harness offers no model option', () async {
      final result = await apply({'model': 'x'}, scenario: {});

      expect(result.isSuccess, isTrue);
      expect(exists('set_config.jsonl'), isFalse);
      expect(
        stored('stderr'),
        contains(
          'Warning: Model "x" ignored: the harness offers no model option.',
        ),
      );
    });

    for (final (code, message, matcher) in [
      (-32000, 'login needed', isA<HarnessAuthenticationFailure>()),
      (-32603, 'Not authenticated', isA<HarnessAuthenticationFailure>()),
      (-32603, 'rate limit', isA<HarnessRateLimitFailure>()),
    ]) {
      test('keeps the classification of "$message" on the model set', () async {
        final result = await apply(
          {'model': 'm'},
          scenario: {
            'configOptions': [_modelOption],
            'setConfigErrors': {
              'm': {'code': code, 'message': message},
            },
          },
        );

        expect(result.failureOrNull, matcher);
      });
    }

    test('an error on the effort set is an infrastructure failure', () async {
      final result = await apply(
        {'effort': 'low'},
        scenario: {
          ..._modelScenario,
          'setConfigErrors': {
            'low': {'code': -32603, 'message': 'boom'},
          },
        },
      );

      expect(result.failureOrNull, isA<NodeExecutionFailure>());
      expect(stored('stderr'), contains('ACP error -32603: boom'));
    });

    test('sets the model before the bypass mode', () async {
      await apply(
        {'model': 'yolo'},
        scenario: {'configOptions': _modeOptions},
        fullPermissions: true,
      );

      expect(sent(), ['model=yolo', 'mode=yolo']);
    });
  });

  group('session gate', () {
    Future<void> waitUntil(bool Function() condition) async {
      for (var i = 0; !condition() && i < 200; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }

    test('queued attempt waits without spawning and logs to stderr', () async {
      final gate = AcpSessionGate();
      final release = (await gate.acquire())!;

      final future = run([_report, _respond], gate: gate);
      await waitUntil(
        () => output.any(
          (e) =>
              e.$1 == 'stderr' &&
              e.$2 == 'Waiting for Antigravity: another session is active.',
        ),
      );
      expect(
        output,
        contains((
          'stderr',
          'Waiting for Antigravity: another session is active.',
        )),
      );
      expect(launcher.invocations, isEmpty);

      release();
      final result = await future;
      expect(result.valueOrNull?.outputLabel, NodeOutput.onSuccess);
      expect(launcher.invocations, hasLength(1));
    });

    test('queue time is excluded from the node timeout', () async {
      final gate = AcpSessionGate();
      final release = (await gate.acquire())!;

      final future = run(
        [_report, _respond],
        config: const {'timeoutSeconds': 5},
        gate: gate,
      );
      await Future<void>.delayed(const Duration(seconds: 6));
      release();

      final result = await future;
      expect(result.valueOrNull?.outputLabel, NodeOutput.onSuccess);
    });

    test('cancel while queued removes waiter without spawning', () async {
      final gate = AcpSessionGate();
      final release = (await gate.acquire())!;
      final signal = CancelSignal();

      final future = run([_report, _respond], cancelSignal: signal, gate: gate);
      await waitUntil(
        () => output.any(
          (e) =>
              e.$1 == 'stderr' &&
              e.$2 == 'Waiting for Antigravity: another session is active.',
        ),
      );

      await signal.request();
      final result = await future;
      expect(result.failureOrNull?.message, contains('cancelled before'));
      expect(launcher.invocations, isEmpty);

      release();
      var acquiredImmediately = false;
      final next = gate.acquire().then((r) {
        acquiredImmediately = true;
        return r;
      });
      await pumpEventQueue();
      expect(acquiredImmediately, isTrue);
      (await next)!();
    });

    test('slot stays held during a long turn until cancel finishes', () async {
      final gate = AcpSessionGate();
      final signal = CancelSignal();

      final future = run(
        [
          {'hangUntilCancel': true},
        ],
        cancelSignal: signal,
        gate: gate,
      );
      final promptFile = File(p.join(workspace.path, 'prompt.json'));
      await waitUntil(promptFile.existsSync);
      expect(promptFile.existsSync(), isTrue);

      var secondAcquired = false;
      final second = gate.acquire().then((r) {
        secondAcquired = true;
        return r;
      });
      await pumpEventQueue();
      expect(secondAcquired, isFalse);

      await signal.request();
      await future;
      (await second)!();
      expect(secondAcquired, isTrue);
    });

    final outcomes = <String, List<Map<String, Object?>>>{
      'success': [_report, _respond],
      'failure without report': [_respond],
      'acp error': [
        {
          'errorResponse': {'code': -32603, 'message': 'boom'},
        },
      ],
      'timeout': [
        {'spawnChild': true},
        {'ignoreCancel': true},
      ],
      'crash': [
        _report,
        {'crash': true},
      ],
    };

    for (final entry in outcomes.entries) {
      test('releases gate after ${entry.key} and tree exit', () async {
        final gate = AcpSessionGate();
        final childFile = File(p.join(workspace.path, 'child.pid'));
        if (childFile.existsSync()) childFile.deleteSync();

        await run(
          entry.value,
          config: entry.key == 'timeout'
              ? const {'timeoutSeconds': 5}
              : const {},
          gate: gate,
        );

        if (childFile.existsSync()) {
          expect(isProcessAlive(recorded('child.pid')! as int), isFalse);
        }
        final release = await gate.acquire().timeout(
          const Duration(seconds: 1),
        );
        expect(release, isNotNull);
        release!();
      });
    }

    test('releases gate after cancel and tree exit', () async {
      final gate = AcpSessionGate();
      final signal = CancelSignal();
      final future = run(
        [
          {'spawnChild': true},
          {'ignoreCancel': true},
        ],
        cancelSignal: signal,
        gate: gate,
      );
      final promptFile = File(p.join(workspace.path, 'prompt.json'));
      final childFile = File(p.join(workspace.path, 'child.pid'));
      await waitUntil(() => promptFile.existsSync() && childFile.existsSync());

      await signal.request();
      await future;

      expect(isProcessAlive(recorded('child.pid')! as int), isFalse);
      final release = await gate.acquire().timeout(const Duration(seconds: 1));
      expect(release, isNotNull);
      release!();
    });

    test('releases gate on launch failure and unconfirmed kill', () async {
      final gate = AcpSessionGate();

      final launchFail = await nodeWith(
        const _FailingLauncher(),
        gate: gate,
      ).execute(plainContext());
      expect(launchFail.failureOrNull?.message, 'no launch');
      final r1 = await gate.acquire().timeout(const Duration(seconds: 1));
      r1!();

      final unconfirmed = await nodeWith(
        _UnconfirmedLauncher(
          RedirectingDuplexLauncher(
            writeScenario(side, {
              'steps': [_report, _respond],
            }),
          ),
        ),
        gate: gate,
      ).execute(plainContext());
      expect(unconfirmed.failureOrNull?.message, 'not confirmed');
      final r2 = await gate.acquire().timeout(const Duration(seconds: 1));
      r2!();
    });
  });
}
