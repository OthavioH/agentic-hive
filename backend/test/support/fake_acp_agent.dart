// Scripted ACP agent for tests. Standalone on purpose: only `dart:` imports.
//
// Usage: dart fake_acp_agent.dart <scenario.json> [agent arguments...]
// It records what it receives as files in its working directory.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  if (args.first == '--sleep') {
    await Future<void>.delayed(const Duration(minutes: 10));
    return;
  }
  if (args.length > 1 && args[1] == 'models') {
    exit(1);
  }
  final scenario =
      jsonDecode(File(args.first).readAsStringSync()) as Map<String, Object?>;
  _record('argv.json', args.sublist(1));
  _record('agent.pid', pid);
  _record('env.json', <String, String>{
    for (final entry in Platform.environment.entries)
      if (entry.key.startsWith('HIVE_TEST_')) entry.key: entry.value,
  });
  final lines = StreamIterator<String>(
    stdin.transform(utf8.decoder).transform(const LineSplitter()),
  );
  var promptIndex = 0;
  var messagesRead = 0;
  while (await lines.moveNext()) {
    messagesRead++;
    final message = jsonDecode(lines.current) as Map<String, Object?>;
    final id = message['id'];
    final params = message['params'];
    switch (message['method']) {
      case 'initialize':
        _append('initialize.jsonl', params);
        final error = scenario['initializeError'];
        if (error != null) {
          await _send(<String, Object?>{'id': id, 'error': error});
          break;
        }
        final steeringSupported = scenario['steeringSupported'] == true;
        await _send(<String, Object?>{
          'id': id,
          'result': <String, Object?>{
            'protocolVersion': 1,
            'agentCapabilities':
                scenario['agentCapabilities'] ?? <String, Object?>{},
            '_meta':
                scenario['initializeMeta'] ??
                <String, Object?>{
                  'tier': 'pro',
                  if (steeringSupported)
                    'steering': <String, Object?>{'supported': true},
                },
          },
        });
      case 'session/new':
        _record('session_new.json', params);
        if (scenario['exitOnSessionNew'] == true) {
          await _quit(1, 'exited on session/new');
        }
        // Never answers, but records a `session/cancel` sent meanwhile.
        if (scenario['hangOnSessionNew'] == true) {
          await _awaitCancel(lines);
          await Future<void>.delayed(const Duration(minutes: 10));
        }
        final sessionId = (scenario['sessionId'] as String?) ?? 'sess-1';
        final beforeCommands =
            scenario['commandsBeforeSessionNew'] as List<Object?>?;
        if (beforeCommands != null) {
          await _send(<String, Object?>{
            'method': 'session/update',
            'params': <String, Object?>{
              'sessionId': sessionId,
              'update': <String, Object?>{
                'sessionUpdate': 'available_commands_update',
                'availableCommands': beforeCommands,
              },
            },
          });
        }
        await _send(<String, Object?>{
          'id': id,
          'result': <String, Object?>{
            'sessionId': sessionId,
            'configOptions': scenario['configOptions'] ?? <Object?>[],
          },
        });
        final afterCommands =
            scenario['commandsAfterSessionNew'] as List<Object?>?;
        if (afterCommands != null) {
          final delayMs =
              (scenario['commandsAfterSessionNewDelayMs'] as int?) ?? 0;
          if (delayMs > 0) {
            await Future<void>.delayed(Duration(milliseconds: delayMs));
          }
          for (final commands in afterCommands) {
            await _send(<String, Object?>{
              'method': 'session/update',
              'params': <String, Object?>{
                'sessionId': sessionId,
                'update': <String, Object?>{
                  'sessionUpdate': 'available_commands_update',
                  'availableCommands': commands,
                },
              },
            });
          }
        }
      case 'session/resume':
        _append('session_resume.jsonl', params);
        final resumeError = scenario['resumeError'];
        if (resumeError != null) {
          await _send(<String, Object?>{'id': id, 'error': resumeError});
          break;
        }
        await _send(<String, Object?>{
          'id': id,
          'result': <String, Object?>{
            'configOptions': scenario['configOptions'] ?? <Object?>[],
          },
        });
      case 'session/load':
        _append('session_load.jsonl', params);
        final loadError = scenario['loadError'];
        if (loadError != null) {
          await _send(<String, Object?>{'id': id, 'error': loadError});
          break;
        }
        final loadSessionId =
            (params! as Map<String, Object?>)['sessionId'] ?? 'sess-1';
        for (final item
            in (scenario['loadHistory'] as List<Object?>?) ?? const []) {
          await _send(<String, Object?>{
            'method': 'session/update',
            'params': <String, Object?>{
              'sessionId': loadSessionId,
              'update': item,
            },
          });
        }
        await _send(<String, Object?>{
          'id': id,
          'result': <String, Object?>{
            'configOptions': scenario['configOptions'] ?? <Object?>[],
          },
        });
      case 'session/set_config_option':
        _append('set_config.jsonl', params);
        // Answers only once the client has sent `session/cancel`.
        if (scenario['answerConfigAfterCancel'] == true) {
          await _awaitCancel(lines);
        }
        final value = (params! as Map<String, Object?>)['value'];
        final error = (scenario['setConfigErrors'] as Map?)?[value];
        if (error != null) {
          await _send(<String, Object?>{'id': id, 'error': error});
          break;
        }
        await _send(<String, Object?>{
          'id': id,
          'result': <String, Object?>{
            'configOptions':
                (scenario['configOptionsAfter'] as Map?)?[value] ??
                scenario['configOptions'] ??
                <Object?>[],
          },
        });
      case '_session/steering':
        _append('steering.jsonl', params);
        if (scenario['steeringSupported'] != true) {
          await _send(<String, Object?>{
            'id': id,
            'error': <String, Object?>{
              'code': -32601,
              'message': 'Method not found: _session/steering',
            },
          });
          break;
        }
        await _send(<String, Object?>{
          'id': id,
          'result': <String, Object?>{
            'outcome': 'promptRequired',
            'reason': 'noRunningTurn',
          },
        });
      case 'session/prompt':
        _record('prompt.json', params);
        _append('prompts.jsonl', params);
        final turns = scenario['turns'] as List<Object?>?;
        final steps = turns != null
            ? turns[promptIndex]! as List<Object?>
            : scenario['steps']! as List<Object?>;
        promptIndex++;
        await _runSteps(steps, id, lines);
      case '_session/async_task/stop':
        _append('async_task_stop.jsonl', params);
        final stopError = scenario['asyncTaskStopError'];
        if (stopError != null) {
          await _send(<String, Object?>{'id': id, 'error': stopError});
          break;
        }
        final stopParams = params! as Map<String, Object?>;
        final sessionId = stopParams['sessionId'] as String? ?? 'sess-1';
        final asyncTaskId = stopParams['asyncTaskId'] as String? ?? '';
        final emitState = scenario['asyncTaskStopEmitState'] != false;
        final stopped = scenario['asyncTaskStopResult'] != false;
        if (stopped && emitState) {
          await _send(<String, Object?>{
            'method': 'session/update',
            'params': <String, Object?>{
              'sessionId': sessionId,
              'update': <String, Object?>{
                'sessionUpdate': 'async_task_state_update',
                'asyncTaskId': asyncTaskId,
                'state': 'stopped',
              },
            },
          });
        }
        await _send(<String, Object?>{
          'id': id,
          'result': <String, Object?>{'stopped': stopped},
        });
    }
  }
  stderr.writeln(
    'fake agent exit 0: stdin closed '
    '(pid=$pid, messages=$messagesRead)',
  );
  await stderr.flush();
}

Future<void> _runSteps(
  List<Object?> steps,
  Object? promptId,
  StreamIterator<String> lines,
) async {
  var requestId = 100;
  var hangAfterResponse = false;
  for (final raw in steps) {
    final step = (raw! as Map<String, Object?>).entries.single;
    final value = step.value;
    switch (step.key) {
      case 'update':
        await _send(<String, Object?>{
          'method': 'session/update',
          'params': <String, Object?>{'sessionId': 'sess-1', 'update': value},
        });
      case 'request':
        final request = value! as Map<String, Object?>;
        await _send(<String, Object?>{'id': requestId++, ...request});
        if (!await lines.moveNext()) {
          await _quit(
            4,
            'stdin closed waiting for the reply to request ${requestId - 1}',
          );
        }
        _append('replies.jsonl', jsonDecode(lines.current));
      // Sends every request at once, then waits for all the replies and
      // records a `session/cancel` seen meanwhile.
      case 'requests':
        final waiting = <Object?>{};
        for (final request in value! as List<Object?>) {
          waiting.add(requestId);
          await _send(<String, Object?>{
            'id': requestId++,
            ...request! as Map<String, Object?>,
          });
        }
        while (waiting.isNotEmpty) {
          if (!await lines.moveNext()) {
            await _quit(
              4,
              'stdin closed while waiting for replies to requests $waiting',
            );
          }
          final reply = jsonDecode(lines.current) as Map<String, Object?>;
          if (reply['method'] == 'session/cancel') {
            _record('cancel.json', reply['params']);
          } else if (waiting.remove(reply['id'])) {
            _append('replies.jsonl', reply);
          }
        }
      // Asks only once the client has cancelled the turn.
      case 'requestAfterCancel':
        await _awaitCancel(lines);
        await _send(<String, Object?>{
          'id': requestId++,
          ...value! as Map<String, Object?>,
        });
        if (!await lines.moveNext()) {
          await _quit(
            4,
            'stdin closed waiting for the reply to request ${requestId - 1}',
          );
        }
        _append('replies.jsonl', jsonDecode(lines.current));
      case 'unansweredRequest':
        await _send(<String, Object?>{
          'id': requestId++,
          ...value! as Map<String, Object?>,
        });
      case 'sleep':
        await Future<void>.delayed(Duration(milliseconds: value! as int));
      // Holds the turn until the test creates this file in the target folder.
      case 'waitForFile':
        while (!File(value! as String).existsSync()) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      // Waits for `_session/steering`, records its params, and answers with
      // the configured map (or `{"outcome": "injected"}` when true/empty).
      case 'waitForSteer':
        await _awaitSteer(
          lines,
          response: value is Map<String, Object?>
              ? value
              : const <String, Object?>{'outcome': 'injected'},
        );
      case 'report':
        _record('report.json', value);
      case 'stderr':
        stderr.writeln(value);
        await stderr.flush();
      case 'spawnChild':
        final child = await Process.start(Platform.resolvedExecutable, <String>[
          Platform.script.toFilePath(),
          '--sleep',
        ]);
        _record('child.pid', child.pid);
      case 'spawnStdoutHolder':
        // The child shares this process' pipes and outlives it.
        final holder = await Process.start(
          Platform.resolvedExecutable,
          <String>[Platform.script.toFilePath(), '--sleep'],
          mode: ProcessStartMode.inheritStdio,
        );
        _record('child.pid', holder.pid);
      case 'closeStdout':
        await stdout.close();
      case 'hang':
        await Future<void>.delayed(const Duration(minutes: 10));
      case 'hangUntilCancel':
        await _awaitCancel(lines);
        await _send(<String, Object?>{
          'id': promptId,
          'result': <String, Object?>{'stopReason': 'cancelled'},
        });
        return;
      case 'ignoreCancel':
        await _awaitCancel(lines);
        await Future<void>.delayed(const Duration(minutes: 10));
      case 'crash':
        exit(3);
      case 'exitZeroNoResponse':
        exit(0);
      case 'errorResponse':
        await _send(<String, Object?>{'id': promptId, 'error': value});
      case 'hangAfterResponse':
        hangAfterResponse = true;
      case 'respond':
        await _send(<String, Object?>{'id': promptId, 'result': value});
    }
  }
  // Ignores stdin from here on, so only a process tree kill ends the agent.
  if (hangAfterResponse) {
    await Future<void>.delayed(const Duration(minutes: 10));
  }
}

/// Reads until `session/cancel` and records its params.
Future<void> _awaitCancel(StreamIterator<String> lines) async {
  while (await lines.moveNext()) {
    final message = jsonDecode(lines.current) as Map<String, Object?>;
    if (message['method'] != 'session/cancel') continue;
    _record('cancel.json', message['params']);
    return;
  }
  await _quit(4, 'stdin closed before session/cancel');
}

/// Reads until `_session/steering`, records its params, and replies with
/// [response] (or an error when [response] contains an `error` key).
Future<void> _awaitSteer(
  StreamIterator<String> lines, {
  required Map<String, Object?> response,
}) async {
  while (await lines.moveNext()) {
    final message = jsonDecode(lines.current) as Map<String, Object?>;
    if (message['method'] == 'session/cancel') {
      _record('cancel.json', message['params']);
      return;
    }
    if (message['method'] != '_session/steering') continue;
    _append('steering.jsonl', message['params']);
    if (response.containsKey('error')) {
      await _send(<String, Object?>{
        'id': message['id'],
        'error': response['error'],
      });
    } else {
      await _send(<String, Object?>{'id': message['id'], 'result': response});
    }
    return;
  }
  await _quit(4, 'stdin closed before _session/steering');
}

/// Exits with [code] after saying why on stderr, so a test failure shows it.
Future<Never> _quit(int code, String why) async {
  stderr.writeln('fake agent exit $code: $why');
  await stderr.flush();
  exit(code);
}

Future<void> _send(Map<String, Object?> message) async {
  stdout.writeln(jsonEncode(<String, Object?>{'jsonrpc': '2.0', ...message}));
  await stdout.flush();
}

void _record(String name, Object? value) =>
    File(name).writeAsStringSync(jsonEncode(value), flush: true);

void _append(String name, Object? value) => File(name).writeAsStringSync(
  '${jsonEncode(value)}\n',
  mode: FileMode.append,
  flush: true,
);
