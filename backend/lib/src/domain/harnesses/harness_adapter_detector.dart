import 'package:agentic_hive_backend/src/domain/harnesses/executable_locator.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_detector.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_version.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Result of probing a harness adapter (ACP) on `PATH`.
final class HarnessAdapterDetection {
  /// Creates an adapter detection result.
  const new({required this.status, this.executablePath, this.version});

  /// Whether ACP can run through this adapter.
  final HarnessAdapterStatus status;

  /// The resolved executable an ACP attempt would launch, when found.
  final String? executablePath;

  /// The version the adapter reported, when one could be read.
  final String? version;
}

/// Detects the ACP adapter that a harness needs for headless ACP runs.
abstract interface class HarnessAdapterDetector {
  /// The harness whose adapter this detector probes.
  HarnessId get harnessId;

  /// Binary name to look up on `PATH` (for example `codex-acp`).
  String get executableName;

  /// The lowest adapter version that supports ACP.
  String get minimumVersion;

  /// Probes the adapter. Never throws for a failed probe.
  Future<HarnessAdapterDetection> detect();
}

/// Template-method base for adapters launched as a CLI on `PATH`.
///
/// Reuses the same lookup and probe as the harness detectors, so the OS
/// differences stay behind [ExecutableLocator] and [ProcessRunner].
abstract base class CliHarnessAdapterDetector
    implements HarnessAdapterDetector {
  /// Creates an adapter detector.
  new({
    required this._executableLocator,
    required this._processRunner,
    this._timeout = defaultHarnessProbeTimeout,
  });

  final ExecutableLocator _executableLocator;
  final ProcessRunner _processRunner;
  final Duration _timeout;

  @override
  Future<HarnessAdapterDetection> detect() async {
    final path = await _executableLocator.locate(executableName);
    if (path == null) {
      return const HarnessAdapterDetection(
        status: HarnessAdapterStatus.notInstalled,
      );
    }

    final result = await _processRunner.run(path, const [
      '--version',
    ], timeout: _timeout);
    // A crashing Node adapter prints the Node version, so only a clean exit
    // can confirm the adapter version.
    final failed =
        result.timedOut || result.launchError != null || result.exitCode != 0;
    final version = failed
        ? null
        : parseSemver('${result.stdout}\n${result.stderr}');
    if (version == null) {
      return HarnessAdapterDetection(
        status: HarnessAdapterStatus.outdated,
        executablePath: path,
      );
    }
    return HarnessAdapterDetection(
      status: isVersionAtLeast(version, minimumVersion)
          ? HarnessAdapterStatus.acpInUse
          : HarnessAdapterStatus.outdated,
      executablePath: path,
      version: version,
    );
  }
}

/// Adapter detector for `claude-agent-acp`, used by Claude Code.
final class ClaudeAgentAcpDetector extends CliHarnessAdapterDetector {
  /// Creates a Claude Agent ACP adapter detector.
  new({
    required super.executableLocator,
    required super.processRunner,
    super.timeout,
  });

  @override
  HarnessId get harnessId => HarnessId.claudeCode;

  @override
  String get executableName => 'claude-agent-acp';

  @override
  String get minimumVersion => '0.113.0';
}

/// Adapter detector for `codex-acp`, used by Codex.
final class CodexAcpDetector extends CliHarnessAdapterDetector {
  /// Creates a Codex ACP adapter detector.
  new({
    required super.executableLocator,
    required super.processRunner,
    super.timeout,
  });

  @override
  HarnessId get harnessId => HarnessId.codex;

  @override
  String get executableName => 'codex-acp';

  @override
  String get minimumVersion => '2.12.1';
}

/// Adapter detector for Antigravity, whose ACP server is built into `agy`
/// (`agy acp`), so the adapter is the harness CLI itself.
final class AntigravityAcpDetector extends CliHarnessAdapterDetector {
  /// Creates an Antigravity ACP detector.
  new({
    required super.executableLocator,
    required super.processRunner,
    super.timeout,
  });

  @override
  HarnessId get harnessId => HarnessId.antigravity;

  @override
  String get executableName => 'agy';

  @override
  String get minimumVersion => AntigravityDetector.minimumVersion;
}
