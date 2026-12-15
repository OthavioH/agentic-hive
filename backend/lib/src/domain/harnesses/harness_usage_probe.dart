import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/executable_locator.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Default timeout for probing a harness's usage limits.
const defaultHarnessUsageProbeTimeout = Duration(seconds: 30);

/// Template-method base for probing a CLI harness's local usage limits.
///
/// Never reads credential files or calls provider APIs.
abstract base class HarnessUsageProbe {
  /// Creates a harness usage probe.
  new({
    required this._executableLocator,
    this.timeout = defaultHarnessUsageProbeTimeout,
  });

  final ExecutableLocator _executableLocator;

  /// Time limit for one probe.
  final Duration timeout;

  /// The harness identifier this probe handles.
  HarnessId get harnessId;

  /// Binary name to look up on `PATH` when no override is configured.
  String get executableName;

  /// Probes with an already-resolved [executable].
  Future<Result<List<UsageLimitGroup>>> probeExecutable(String executable);

  /// Runs the usage probe using [executableOverride] if non-blank, otherwise
  /// [executablePath] if non-blank, and otherwise locating [executableName] on
  /// `PATH`.
  Future<Result<List<UsageLimitGroup>>> probe({
    String? executableOverride,
    String? executablePath,
  }) async {
    final trimmedOverride = executableOverride?.trim();
    final trimmedPath = executablePath?.trim();
    final String? executable;
    if (trimmedOverride != null && trimmedOverride.isNotEmpty) {
      executable = trimmedOverride;
    } else if (trimmedPath != null && trimmedPath.isNotEmpty) {
      executable = trimmedPath;
    } else {
      executable = await _executableLocator.locate(executableName);
    }
    if (executable == null) {
      return FailureResult(
        HarnessUsageProbeFailure(
          '${harnessId.displayName} usage probe failed: executable not found.',
        ),
      );
    }

    return await probeExecutable(executable);
  }
}

/// One-shot CLI command probe: runs [arguments] with stdin closed and parses
/// stdout.
abstract base class CommandUsageProbe extends HarnessUsageProbe {
  /// Creates a one-shot command usage probe.
  new({
    required super.executableLocator,
    required this._processRunner,
    super.timeout,
  });

  final ProcessRunner _processRunner;

  /// Arguments passed directly to the executable without a shell.
  List<String> get arguments;

  /// Extra environment variables merged with the inherited environment.
  Map<String, String>? get environment => null;

  /// Parses the CLI's standard output into [UsageLimitGroup]s.
  Result<List<UsageLimitGroup>> parse(String stdout);

  @override
  Future<Result<List<UsageLimitGroup>>> probeExecutable(
    String executable,
  ) async {
    final result = await _processRunner.run(
      executable,
      arguments,
      timeout: timeout,
      workingDirectory: Directory.systemTemp.path,
      environment: environment,
    );

    if (result.timedOut) {
      return FailureResult(
        HarnessUsageProbeFailure(
          '${harnessId.displayName} usage probe timed out.',
        ),
      );
    }
    if (result.launchError != null) {
      return FailureResult(
        HarnessUsageProbeFailure(
          '${harnessId.displayName} usage probe failed to launch.',
        ),
      );
    }
    if (result.exitCode != 0) {
      return FailureResult(
        HarnessUsageProbeFailure(
          '${harnessId.displayName} usage probe exited with code '
          '${result.exitCode}.',
        ),
      );
    }

    return parse(result.stdout);
  }
}

/// Registry of [HarnessUsageProbe]s keyed by [HarnessId].
final class HarnessUsageProbeRegistry {
  /// Creates a registry from [probes].
  new(Iterable<HarnessUsageProbe> probes)
    : _byId = {for (final probe in probes) probe.harnessId: probe};

  final Map<HarnessId, HarnessUsageProbe> _byId;

  /// Returns the probe for [id], or `null` if unsupported.
  HarnessUsageProbe? operator [](HarnessId id) => _byId[id];

  /// All registered harness identifiers.
  Iterable<HarnessId> get harnessIds => _byId.keys;
}
