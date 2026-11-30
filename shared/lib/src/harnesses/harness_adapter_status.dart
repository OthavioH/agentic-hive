import 'package:json_annotation/json_annotation.dart';

/// State of a harness adapter (ACP) for a harness that supports one.
enum HarnessAdapterStatus {
  /// The adapter is installed at or above the minimum version, so ACP can run.
  @JsonValue('acp_in_use')
  acpInUse,

  /// The adapter is not on `PATH`.
  @JsonValue('not_installed')
  notInstalled,

  /// The adapter is below the minimum version, or its version cannot be
  /// confirmed (probe timed out, failed to launch, exited non-zero, or printed
  /// no version).
  @JsonValue('outdated')
  outdated,
}
