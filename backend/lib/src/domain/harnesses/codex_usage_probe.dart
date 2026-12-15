import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_probe.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_backend/src/version.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';

/// Usage probe for Codex (`codex app-server` over JSON-RPC stdio).
final class CodexUsageProbe extends HarnessUsageProbe {
  /// Creates a Codex usage probe.
  new({
    required super.executableLocator,
    required this._processLauncher,
    super.timeout,
    this.shutdownGrace = const Duration(seconds: 5),
  });

  static final _log = Logger('harness_usage');

  final DuplexProcessLauncher _processLauncher;

  /// How long to wait for app-server to exit after stdin closes before killing
  /// its tree.
  final Duration shutdownGrace;

  @override
  HarnessId get harnessId => HarnessId.codex;

  @override
  String get executableName => 'codex';

  @override
  Future<Result<List<UsageLimitGroup>>> probeExecutable(
    String executable,
  ) async {
    final started = await _processLauncher.start(
      ProcessInvocation(
        executable: executable,
        arguments: const [
          '-c',
          'approval_policy=never',
          '-c',
          'features.plugins=false',
          'app-server',
        ],
        workingDirectory: Directory.systemTemp.path,
      ),
    );
    if (started is! Success<DuplexProcess>) {
      return const FailureResult(
        HarnessUsageProbeFailure('Codex usage probe failed to launch.'),
      );
    }

    final process = started.value;
    unawaited(process.stderr.drain<void>().catchError((_) {}));
    final lines = StreamIterator(
      const Utf8Decoder(allowMalformed: true)
          .bind(process.stdout)
          .transform(const LineSplitter()),
    );

    Result<List<UsageLimitGroup>>? result;
    try {
      result = await _converse(process, lines).timeout(timeout);
    } on TimeoutException {
      result = const FailureResult(
        HarnessUsageProbeFailure('Codex usage probe timed out.'),
      );
    } finally {
      await lines.cancel();
      try {
        await process.stdin.close();
      } on Object {
        // Stdin may already be closed if the child exited early.
      }
      final exited = await process.exitCode
          .then((_) => true)
          .timeout(shutdownGrace, onTimeout: () => false);
      if (!exited) {
        final killResult = await process.killTree();
        if (killResult case FailureResult(:final failure)) {
          _log.warning(
            LogEvent(
              'harness_usage.probe_cleanup_failed',
              fields: {
                'harnessId': harnessId.wireName,
                'reason': failure.message,
              },
            ),
          );
          if (result is! Success<List<UsageLimitGroup>>) {
            result = const FailureResult(
              HarnessUsageProbeFailure(
                'Codex usage probe could not confirm app-server exited.',
              ),
            );
          }
        }
      }
    }

    return result!;
  }

  Future<Result<List<UsageLimitGroup>>> _converse(
    DuplexProcess process,
    StreamIterator<String> lines,
  ) async {
    _send(process, {
      'id': 0,
      'method': 'initialize',
      'params': {
        'clientInfo': {
          'name': 'agentic_hive',
          'title': 'Agentic Hive',
          'version': backendVersion,
        },
      },
    });
    final initResult = await _awaitResponse(lines, 0);
    if (initResult case FailureResult(:final failure)) {
      return FailureResult(failure);
    }

    _send(process, const {'method': 'initialized'});
    _send(process, const {'id': 1, 'method': 'account/rateLimits/read'});
    final readResult = await _awaitResponse(lines, 1);
    return switch (readResult) {
      Success(:final value) => _parse(value),
      FailureResult(:final failure) => FailureResult(failure),
    };
  }

  void _send(DuplexProcess process, Map<String, Object?> message) {
    process.stdin.add(utf8.encode('${jsonEncode(message)}\n'));
  }

  Future<Result<Map<String, Object?>>> _awaitResponse(
    StreamIterator<String> lines,
    int id,
  ) async {
    while (await lines.moveNext()) {
      final line = lines.current;
      if (line.trim().isEmpty) continue;

      final Object? decoded;
      try {
        decoded = jsonDecode(line);
      } on FormatException {
        return const FailureResult(
          HarnessUsageProbeFailure('Codex usage probe returned invalid JSON.'),
        );
      }

      if (decoded is! Map<String, Object?> || decoded['id'] != id) {
        continue;
      }

      if (decoded case {
        'error': {'code': final int code, 'message': final String message},
      }) {
        return FailureResult(
          HarnessUsageProbeFailure(
            'Codex usage probe JSON-RPC error $code: $message.',
          ),
        );
      }
      if (decoded case {'result': final Map<String, Object?> result}) {
        return Success(result);
      }
      return const FailureResult(
        HarnessUsageProbeFailure(
          'Codex usage probe returned malformed response.',
        ),
      );
    }

    return const FailureResult(
      HarnessUsageProbeFailure('Codex app-server exited before responding.'),
    );
  }

  Result<List<UsageLimitGroup>> _parse(Map<String, Object?> result) {
    if (result case {'rateLimits': final Map<String, Object?> rl}) {
      final primaryRaw = rl['primary'];
      if (primaryRaw is! Map<String, Object?>) {
        return const FailureResult(
          HarnessUsageProbeFailure(
            'Codex usage probe returned malformed rateLimits.',
          ),
        );
      }

      final windows = <UsageLimitWindow>[];
      switch (_parseWindow('primary', primaryRaw)) {
        case Success(:final value):
          windows.add(value);
        case FailureResult(:final failure):
          return FailureResult(failure);
      }

      final secondaryRaw = rl['secondary'];
      if (secondaryRaw != null) {
        if (secondaryRaw is! Map<String, Object?>) {
          return const FailureResult(
            HarnessUsageProbeFailure(
              'Codex usage probe returned malformed rateLimits.',
            ),
          );
        }
        switch (_parseWindow('secondary', secondaryRaw)) {
          case Success(:final value):
            windows.add(value);
          case FailureResult(:final failure):
            return FailureResult(failure);
        }
      }

      return Success([UsageLimitGroup(windows: windows)]);
    }

    return const FailureResult(
      HarnessUsageProbeFailure(
        'Codex usage probe returned malformed rateLimits.',
      ),
    );
  }

  Result<UsageLimitWindow> _parseWindow(String id, Map<String, Object?> raw) {
    if (raw case {
      'usedPercent': final num used,
      'windowDurationMins': final int mins,
    }) {
      final rawResetsAt = raw['resetsAt'];
      DateTime? resetsAt;
      if (rawResetsAt != null) {
        if (rawResetsAt is! int) {
          return const FailureResult(
            HarnessUsageProbeFailure(
              'Codex usage probe returned malformed window.',
            ),
          );
        }
        resetsAt = DateTime.fromMillisecondsSinceEpoch(
          rawResetsAt * 1000,
          isUtc: true,
        );
      }

      return Success(
        UsageLimitWindow(
          id: id,
          durationMinutes: mins,
          usedFraction: used / 100,
          resetsAt: resetsAt,
        ),
      );
    }

    return const FailureResult(
      HarnessUsageProbeFailure('Codex usage probe returned malformed window.'),
    );
  }
}
