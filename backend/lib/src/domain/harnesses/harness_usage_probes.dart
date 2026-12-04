import 'package:agentic_hive_backend/src/domain/harnesses/antigravity_usage_probe.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/executable_locator.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_probe.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';

/// Builds the registry of supported harness usage probes.
HarnessUsageProbeRegistry harnessUsageProbes({
  required ExecutableLocator executableLocator,
  required ProcessRunner processRunner,
}) => HarnessUsageProbeRegistry([
  AntigravityUsageProbe(
    executableLocator: executableLocator,
    processRunner: processRunner,
  ),
  // Gemini CLI has no usage probe yet and is deliberately absent.
]);
