import 'package:agentic_hive_backend/src/domain/harnesses/antigravity_usage_probe.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/claude_code_usage_probe.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/codex_usage_probe.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/executable_locator.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_probe.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_ports.dart';

/// Builds the registry of supported harness usage probes.
HarnessUsageProbeRegistry harnessUsageProbes({
  required ExecutableLocator executableLocator,
  required ProcessRunner processRunner,
  required DuplexProcessLauncher processLauncher,
}) => HarnessUsageProbeRegistry([
  AntigravityUsageProbe(
    executableLocator: executableLocator,
    processRunner: processRunner,
  ),
  ClaudeCodeUsageProbe(
    executableLocator: executableLocator,
    processRunner: processRunner,
  ),
  CodexUsageProbe(
    executableLocator: executableLocator,
    processLauncher: processLauncher,
  ),
  // Gemini CLI has no usage probe yet and is deliberately absent.
]);
