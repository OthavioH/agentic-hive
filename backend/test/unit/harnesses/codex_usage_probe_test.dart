import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/codex_usage_probe.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/executable_locator.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

void main() {
  group('CodexUsageProbe', () {
    late List<_FakeDuplexProcess> processes;

    setUp(() {
      processes = [];
    });

    tearDown(() async {
      for (final process in processes) {
        await process.dispose();
      }
    });

    _FakeDuplexProcess createProcess({
      void Function(Map<String, Object?> msg, _FakeDuplexProcess process)?
      onMessage,
      Result<void> killResult = const Success<void>(null),
      bool exitOnStdinClose = false,
    }) {
      final process = _FakeDuplexProcess(
        onMessage: onMessage,
        killResult: killResult,
        exitOnStdinClose: exitOnStdinClose,
      );
      processes.add(process);
      return process;
    }

    CodexUsageProbe createProbe({
      required ExecutableLocator executableLocator,
      required DuplexProcessLauncher processLauncher,
      Duration timeout = const Duration(seconds: 30),
      Duration shutdownGrace = const Duration(milliseconds: 20),
    }) => CodexUsageProbe(
      executableLocator: executableLocator,
      processLauncher: processLauncher,
      timeout: timeout,
      shutdownGrace: shutdownGrace,
    );

    test(
      'parses free plan fixture into one unnamed group with primary window',
      () async {
        final process = createProcess(
          onMessage: (msg, proc) {
            final id = msg['id'];
            final method = msg['method'];
            if (method == 'initialize') {
              proc.sendJson({'id': id, 'result': <String, Object?>{}});
            } else if (method == 'account/rateLimits/read') {
              proc.sendJson({
                'id': id,
                'result': {
                  'rateLimits': {
                    'limitId': 'codex',
                    'limitName': null,
                    'primary': {
                      'usedPercent': 12,
                      'windowDurationMins': 43200,
                      'resetsAt': 1765000000,
                    },
                    'secondary': null,
                    'credits': null,
                    'planType': 'free',
                  },
                  'rateLimitsByLimitId': null,
                },
              });
            }
          },
        );
        final probe = createProbe(
          executableLocator: _FakeExecutableLocator({
            'codex': '/usr/bin/codex',
          }),
          processLauncher: _FakeLauncher(Success(process)),
        );

        final result = await probe.probe();
        expect(result, isA<Success<List<UsageLimitGroup>>>());
        final groups = (result as Success<List<UsageLimitGroup>>).value;

        expect(groups, hasLength(1));
        expect(groups[0].name, isNull);
        expect(groups[0].windows, hasLength(1));

        final primary = groups[0].windows[0];
        expect(primary.id, 'primary');
        expect(primary.durationMinutes, 43200);
        expect(primary.usedFraction, closeTo(0.12, 1e-6));
        expect(
          primary.resetsAt,
          DateTime.fromMillisecondsSinceEpoch(1765000000 * 1000, isUtc: true),
        );
        expect(process.killed, isTrue);
      },
    );

    test(
      'parses paid plan with primary and secondary windows in order',
      () async {
        final process = createProcess(
          onMessage: (msg, proc) {
            final id = msg['id'];
            final method = msg['method'];
            if (method == 'initialize') {
              proc.sendJson({'id': id, 'result': <String, Object?>{}});
            } else if (method == 'account/rateLimits/read') {
              proc.sendJson({
                'id': id,
                'result': {
                  'rateLimits': {
                    'primary': {
                      'usedPercent': 35,
                      'windowDurationMins': 300,
                      'resetsAt': 1765001000,
                    },
                    'secondary': {
                      'usedPercent': 80,
                      'windowDurationMins': 10080,
                      'resetsAt': 1765500000,
                    },
                  },
                },
              });
            }
          },
        );
        final probe = createProbe(
          executableLocator: _FakeExecutableLocator({
            'codex': '/usr/bin/codex',
          }),
          processLauncher: _FakeLauncher(Success(process)),
        );

        final result = await probe.probe();
        expect(result, isA<Success<List<UsageLimitGroup>>>());
        final windows =
            (result as Success<List<UsageLimitGroup>>).value.single.windows;

        expect(windows, hasLength(2));
        expect(windows[0].id, 'primary');
        expect(windows[0].durationMinutes, 300);
        expect(windows[0].usedFraction, closeTo(0.35, 1e-6));
        expect(
          windows[0].resetsAt,
          DateTime.fromMillisecondsSinceEpoch(1765001000 * 1000, isUtc: true),
        );

        expect(windows[1].id, 'secondary');
        expect(windows[1].durationMinutes, 10080);
        expect(windows[1].usedFraction, closeTo(0.80, 1e-6));
        expect(
          windows[1].resetsAt,
          DateTime.fromMillisecondsSinceEpoch(1765500000 * 1000, isUtc: true),
        );
        expect(process.killed, isTrue);
      },
    );

    test('sends expected request sequence and spawns with override or located '
        'binary', () async {
      final process1 = createProcess(
        onMessage: (msg, proc) {
          final id = msg['id'];
          final method = msg['method'];
          if (method == 'initialize') {
            proc.sendJson({'id': id, 'result': <String, Object?>{}});
          } else if (method == 'account/rateLimits/read') {
            proc.sendJson({
              'id': id,
              'result': {
                'rateLimits': {
                  'primary': {
                    'usedPercent': 0,
                    'windowDurationMins': 300,
                    'resetsAt': null,
                  },
                },
              },
            });
          }
        },
      );
      final launcher1 = _FakeLauncher(Success(process1));
      final locator1 = _FakeExecutableLocator({'codex': '/usr/bin/codex'});
      final probe1 = createProbe(
        executableLocator: locator1,
        processLauncher: launcher1,
      );

      final res1 = await probe1.probe(executableOverride: ' /custom/codex ');
      expect(res1, isA<Success<List<UsageLimitGroup>>>());
      expect(launcher1.lastInvocation?.executable, '/custom/codex');
      expect(launcher1.lastInvocation?.arguments, const [
        '-c',
        'approval_policy=never',
        '-c',
        'features.plugins=false',
        'app-server',
      ]);
      expect(
        launcher1.lastInvocation?.workingDirectory,
        Directory.systemTemp.path,
      );
      expect(locator1.calls, 0);
      expect(process1.sent.map((m) => m['method']).toList(), [
        'initialize',
        'initialized',
        'account/rateLimits/read',
      ]);
      expect(process1.sent[1].containsKey('id'), isFalse);
      final params = process1.sent[0]['params']! as Map<String, Object?>;
      final clientInfo = params['clientInfo']! as Map<String, Object?>;
      expect(clientInfo['name'], isA<String>());
      expect(process1.killed, isTrue);

      final process2 = createProcess(
        onMessage: (msg, proc) {
          final id = msg['id'];
          final method = msg['method'];
          if (method == 'initialize') {
            proc.sendJson({'id': id, 'result': <String, Object?>{}});
          } else if (method == 'account/rateLimits/read') {
            proc.sendJson({
              'id': id,
              'result': {
                'rateLimits': {
                  'primary': {
                    'usedPercent': 0,
                    'windowDurationMins': 300,
                    'resetsAt': null,
                  },
                },
              },
            });
          }
        },
      );
      final launcher2 = _FakeLauncher(Success(process2));
      final locator2 = _FakeExecutableLocator({'codex': '/located/codex'});
      final probe2 = createProbe(
        executableLocator: locator2,
        processLauncher: launcher2,
      );

      final res2 = await probe2.probe();
      expect(res2, isA<Success<List<UsageLimitGroup>>>());
      expect(locator2.locatedNames, ['codex']);
      expect(launcher2.lastInvocation?.executable, '/located/codex');
      expect(launcher2.lastInvocation?.arguments, const [
        '-c',
        'approval_policy=never',
        '-c',
        'features.plugins=false',
        'app-server',
      ]);
      expect(
        launcher2.lastInvocation?.workingDirectory,
        Directory.systemTemp.path,
      );
      expect(process2.killed, isTrue);
    });

    test('returns failure with code and message on JSON-RPC error', () async {
      final process = createProcess(
        onMessage: (msg, proc) {
          final id = msg['id'];
          final method = msg['method'];
          if (method == 'initialize') {
            proc.sendJson({'id': id, 'result': <String, Object?>{}});
          } else if (method == 'account/rateLimits/read') {
            proc.sendJson({
              'id': id,
              'error': {'code': -32600, 'message': 'Not initialized'},
            });
          }
        },
      );
      final probe = createProbe(
        executableLocator: _FakeExecutableLocator({'codex': '/usr/bin/codex'}),
        processLauncher: _FakeLauncher(Success(process)),
      );

      final result = await probe.probe();
      expect(result, isA<FailureResult<List<UsageLimitGroup>>>());
      final failure = (result as FailureResult<List<UsageLimitGroup>>).failure;
      expect(failure, isA<HarnessUsageProbeFailure>());
      expect(failure.message, contains('-32600'));
      expect(failure.message, contains('Not initialized'));
      expect(process.killed, isTrue);
    });

    test('returns failure on malformed JSON line on stdout', () async {
      final process = createProcess(
        onMessage: (msg, proc) {
          if (msg['method'] == 'initialize') {
            proc.sendLine('{not valid json');
          }
        },
      );
      final probe = createProbe(
        executableLocator: _FakeExecutableLocator({'codex': '/usr/bin/codex'}),
        processLauncher: _FakeLauncher(Success(process)),
      );

      final result = await probe.probe();
      expect(result, isA<FailureResult<List<UsageLimitGroup>>>());
      expect(
        (result as FailureResult<List<UsageLimitGroup>>).failure,
        isA<HarnessUsageProbeFailure>(),
      );
      expect(process.killed, isTrue);
    });

    test(
      'returns failure when rateLimits or primary fields are missing or null',
      () async {
        final invalidPayloads = <Map<String, Object?>>[
          <String, Object?>{},
          {
            'rateLimits': {
              'primary': {'usedPercent': 10},
            },
          },
          {
            'rateLimits': {'primary': null},
          },
        ];

        for (final payload in invalidPayloads) {
          final process = createProcess(
            onMessage: (msg, proc) {
              final id = msg['id'];
              if (msg['method'] == 'initialize') {
                proc.sendJson({'id': id, 'result': <String, Object?>{}});
              } else if (msg['method'] == 'account/rateLimits/read') {
                proc.sendJson({'id': id, 'result': payload});
              }
            },
          );
          final probe = createProbe(
            executableLocator: _FakeExecutableLocator({
              'codex': '/usr/bin/codex',
            }),
            processLauncher: _FakeLauncher(Success(process)),
          );

          final result = await probe.probe();
          expect(result, isA<FailureResult<List<UsageLimitGroup>>>());
          expect(
            (result as FailureResult<List<UsageLimitGroup>>).failure,
            isA<HarnessUsageProbeFailure>(),
          );
          expect(process.killed, isTrue);
        }
      },
    );

    test(
      'returns timeout failure and kills process when app-server hangs',
      () async {
        final process = createProcess(
          onMessage: (msg, proc) {
            if (msg['method'] == 'initialize') {
              proc.sendJson({'id': msg['id'], 'result': <String, Object?>{}});
            }
            // Never answer account/rateLimits/read.
          },
        );
        final probe = createProbe(
          executableLocator: _FakeExecutableLocator({
            'codex': '/usr/bin/codex',
          }),
          processLauncher: _FakeLauncher(Success(process)),
          timeout: const Duration(milliseconds: 50),
        );

        final result = await probe.probe();
        expect(result, isA<FailureResult<List<UsageLimitGroup>>>());
        final failure =
            (result as FailureResult<List<UsageLimitGroup>>).failure;
        expect(failure, isA<HarnessUsageProbeFailure>());
        expect(failure.message, contains('timed out'));
        expect(process.killed, isTrue);
      },
    );

    test(
      'returns failure and calls killTree when stdout closes early',
      () async {
        final process = createProcess(
          onMessage: (msg, proc) {
            if (msg['method'] == 'initialize') {
              proc.closeStdout();
            }
          },
        );
        final probe = createProbe(
          executableLocator: _FakeExecutableLocator({
            'codex': '/usr/bin/codex',
          }),
          processLauncher: _FakeLauncher(Success(process)),
        );

        final result = await probe.probe();
        expect(result, isA<FailureResult<List<UsageLimitGroup>>>());
        expect(process.killed, isTrue);
      },
    );

    test('returns failure when launcher fails to start process', () async {
      final probe = createProbe(
        executableLocator: _FakeExecutableLocator({'codex': '/usr/bin/codex'}),
        processLauncher: _FakeLauncher(
          const FailureResult(NodeExecutionFailure('spawn failed')),
        ),
      );

      final result = await probe.probe();
      expect(result, isA<FailureResult<List<UsageLimitGroup>>>());
      expect(
        (result as FailureResult<List<UsageLimitGroup>>).failure,
        isA<HarnessUsageProbeFailure>(),
      );
    });

    test(
      'keeps Success and logs warning when killTree fails after valid reply',
      () async {
        final prevLevel = Logger.root.level;
        Logger.root.level = Level.ALL;
        final records = <LogRecord>[];
        final sub = Logger.root.onRecord.listen(records.add);
        addTearDown(() async {
          await sub.cancel();
          Logger.root.level = prevLevel;
        });

        final process = createProcess(
          killResult: const FailureResult(NodeExecutionFailure('still alive')),
          onMessage: (msg, proc) {
            final id = msg['id'];
            final method = msg['method'];
            if (method == 'initialize') {
              proc.sendJson({'id': id, 'result': <String, Object?>{}});
            } else if (method == 'account/rateLimits/read') {
              proc.sendJson({
                'id': id,
                'result': {
                  'rateLimits': {
                    'primary': {
                      'usedPercent': 10,
                      'windowDurationMins': 300,
                      'resetsAt': null,
                    },
                  },
                },
              });
            }
          },
        );
        final probe = createProbe(
          executableLocator: _FakeExecutableLocator({
            'codex': '/usr/bin/codex',
          }),
          processLauncher: _FakeLauncher(Success(process)),
        );

        final result = await probe.probe();
        expect(result, isA<Success<List<UsageLimitGroup>>>());
        expect(
          (result as Success<List<UsageLimitGroup>>)
              .value
              .single
              .windows
              .single
              .usedFraction,
          closeTo(0.10, 1e-6),
        );
        expect(process.killed, isTrue);
        expect(
          records.any(
            (r) =>
                r.level == Level.WARNING &&
                r.message.contains('harness_usage.probe_cleanup_failed'),
          ),
          isTrue,
        );
      },
    );

    test('skips killTree when process exits within shutdownGrace after stdin '
        'close', () async {
      final process = createProcess(
        exitOnStdinClose: true,
        onMessage: (msg, proc) {
          final id = msg['id'];
          final method = msg['method'];
          if (method == 'initialize') {
            proc.sendJson({'id': id, 'result': <String, Object?>{}});
          } else if (method == 'account/rateLimits/read') {
            proc.sendJson({
              'id': id,
              'result': {
                'rateLimits': {
                  'primary': {
                    'usedPercent': 15,
                    'windowDurationMins': 300,
                    'resetsAt': null,
                  },
                },
              },
            });
          }
        },
      );
      final probe = createProbe(
        executableLocator: _FakeExecutableLocator({'codex': '/usr/bin/codex'}),
        processLauncher: _FakeLauncher(Success(process)),
      );

      final result = await probe.probe();
      expect(result, isA<Success<List<UsageLimitGroup>>>());
      expect(process.killed, isFalse);
    });

    test(
      'returns FailureResult when converse fails and killTree also fails',
      () async {
        final process = createProcess(
          killResult: const FailureResult(NodeExecutionFailure('still alive')),
          onMessage: (msg, proc) {
            if (msg['method'] == 'initialize') {
              proc.closeStdout();
            }
          },
        );
        final probe = createProbe(
          executableLocator: _FakeExecutableLocator({
            'codex': '/usr/bin/codex',
          }),
          processLauncher: _FakeLauncher(Success(process)),
        );

        final result = await probe.probe();
        expect(result, isA<FailureResult<List<UsageLimitGroup>>>());
        expect(process.killed, isTrue);
      },
    );

    test('skips server notifications without id before response', () async {
      final process = createProcess(
        onMessage: (msg, proc) {
          final id = msg['id'];
          final method = msg['method'];
          if (method == 'initialize') {
            proc
              ..sendJson({
                'method': 'account/rateLimits/updated',
                'params': <String, Object?>{},
              })
              ..sendJson({'id': id, 'result': <String, Object?>{}});
          } else if (method == 'account/rateLimits/read') {
            proc
              ..sendJson({
                'method': 'account/rateLimits/updated',
                'params': <String, Object?>{},
              })
              ..sendJson({
                'id': id,
                'result': {
                  'rateLimits': {
                    'primary': {
                      'usedPercent': 25,
                      'windowDurationMins': 300,
                      'resetsAt': null,
                    },
                  },
                },
              });
          }
        },
      );
      final probe = createProbe(
        executableLocator: _FakeExecutableLocator({'codex': '/usr/bin/codex'}),
        processLauncher: _FakeLauncher(Success(process)),
      );

      final result = await probe.probe();
      expect(result, isA<Success<List<UsageLimitGroup>>>());
      final windows =
          (result as Success<List<UsageLimitGroup>>).value.single.windows;
      expect(windows.single.usedFraction, closeTo(0.25, 1e-6));
      expect(process.killed, isTrue);
    });
  });
}

final class _FakeExecutableLocator implements ExecutableLocator {
  new(this.paths);

  final Map<String, String> paths;
  int calls = 0;
  final List<String> locatedNames = [];

  @override
  Future<String?> locate(String executableName) async {
    calls++;
    locatedNames.add(executableName);
    return paths[executableName];
  }
}

final class _FakeLauncher implements DuplexProcessLauncher {
  new(this.result);

  final Result<DuplexProcess> result;
  ProcessInvocation? lastInvocation;

  @override
  Future<Result<DuplexProcess>> start(ProcessInvocation invocation) async {
    lastInvocation = invocation;
    return result;
  }
}

final class _FakeDuplexProcess implements DuplexProcess {
  new({
    this.onMessage,
    this.killResult = const Success<void>(null),
    this.exitOnStdinClose = false,
  }) {
    _stdinController.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) {
            if (line.trim().isEmpty) return;
            final msg = jsonDecode(line) as Map<String, Object?>;
            sent.add(msg);
            if (onMessage != null) {
              scheduleMicrotask(() => onMessage!(msg, this));
            }
          },
          onDone: () {
            if (exitOnStdinClose && !_exitCodeCompleter.isCompleted) {
              _exitCodeCompleter.complete(0);
            }
          },
        );
  }

  final void Function(Map<String, Object?> msg, _FakeDuplexProcess process)?
  onMessage;
  final Result<void> killResult;
  final bool exitOnStdinClose;

  final StreamController<List<int>> _stdoutController =
      StreamController<List<int>>();
  final StreamController<List<int>> _stderrController =
      StreamController<List<int>>();
  final StreamController<List<int>> _stdinController =
      StreamController<List<int>>();
  final Completer<int> _exitCodeCompleter = Completer<int>();

  final List<Map<String, Object?>> sent = [];
  bool killed = false;

  void sendJson(Map<String, Object?> payload) {
    sendLine(jsonEncode(payload));
  }

  void sendLine(String line) {
    if (!_stdoutController.isClosed) {
      _stdoutController.add(utf8.encode('$line\n'));
    }
  }

  void closeStdout() {
    if (!_stdoutController.isClosed) {
      unawaited(_stdoutController.close());
    }
  }

  @override
  Stream<List<int>> get stdout => _stdoutController.stream;

  @override
  Stream<List<int>> get stderr => _stderrController.stream;

  @override
  StreamSink<List<int>> get stdin => _stdinController.sink;

  @override
  Future<int> get exitCode => _exitCodeCompleter.future;

  @override
  Future<Result<void>> killTree() async {
    killed = true;
    if (!_exitCodeCompleter.isCompleted) {
      _exitCodeCompleter.complete(0);
    }
    if (!_stdoutController.isClosed) {
      await _stdoutController.close();
    }
    if (!_stderrController.isClosed) {
      await _stderrController.close();
    }
    return killResult;
  }

  Future<void> dispose() async {
    if (!_stdoutController.isClosed) {
      await _stdoutController.close();
    }
    if (!_stderrController.isClosed) {
      await _stderrController.close();
    }
    if (!_stdinController.isClosed) {
      await _stdinController.close();
    }
  }
}
