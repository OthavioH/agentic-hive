import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_adapter_detector.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/model_catalog_trace.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_execution_context.dart';
import 'package:agentic_hive_backend/src/domain/nodes/node_outcome.dart';
import 'package:agentic_hive_backend/src/domain/nodes/transcript_interpreter.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Picks the harness mode of each attempt (ADR 0033): ACP when the harness
/// adapter is usable, headless otherwise. Never falls back after a failure.
final class HarnessModeNode extends Node {
  /// Creates a node that delegates to [acp] or [headless] per attempt.
  const new({
    required this.acp,
    required this.headless,
    required this.adapterDetector,
    HarnessAdapterDetector? catalogAdapterDetector,
  }) : _catalogAdapterDetector = catalogAdapterDetector ?? adapterDetector;

  /// Runs the attempt when the adapter is usable.
  final Node acp;

  /// Runs the attempt otherwise.
  final Node headless;

  /// Probes the adapter at the start of every attempt.
  final HarnessAdapterDetector adapterDetector;

  final HarnessAdapterDetector _catalogAdapterDetector;

  @override
  String get typeId => headless.typeId;

  // Both interpreters read ACP and headless lines; stored runs do not record
  // the mode.
  @override
  TranscriptInterpreter createTranscriptInterpreter() =>
      headless.createTranscriptInterpreter();

  @override
  String? get modelCatalogExecutable => acp.modelCatalogExecutable;

  /// Tries the native headless listing first, then falls back to the ACP probe
  /// when the adapter is usable (ADR 0045).
  @override
  Future<ModelCatalogResponse> readModelCatalog({
    required String workingDirectory,
    ModelCatalogTrace? trace,
  }) async {
    final native = await headless.readModelCatalog(
      workingDirectory: workingDirectory,
      trace: trace,
    );
    if (native is ModelCatalogAvailable) return native;
    final detection = await _catalogAdapterDetector.detect();
    if (detection.status == HarnessAdapterStatus.acpInUse) {
      return await acp.readModelCatalog(
        workingDirectory: workingDirectory,
        trace: trace,
      );
    }
    return ModelCatalogResponse.unavailable(
      nodeType: typeId,
      reason: ModelCatalogUnavailableReason.adapterMissing,
      message: _adapterUnavailableMessage(detection.status),
    );
  }

  @override
  Future<ModelEffortsResponse> readModelEfforts({
    required String modelId,
    required String workingDirectory,
    ModelCatalogTrace? trace,
  }) async {
    final detection = await _catalogAdapterDetector.detect();
    if (detection.status == HarnessAdapterStatus.acpInUse) {
      return await acp.readModelEfforts(
        modelId: modelId,
        workingDirectory: workingDirectory,
        trace: trace,
      );
    }
    return ModelEffortsResponse.unavailable(
      nodeType: typeId,
      modelId: modelId,
      reason: ModelCatalogUnavailableReason.adapterMissing,
      message: _adapterUnavailableMessage(detection.status),
    );
  }

  String? _adapterUnavailableMessage(HarnessAdapterStatus status) {
    final harnessName = _catalogAdapterDetector.harnessId.displayName;
    final exe = _catalogAdapterDetector.executableName;
    return switch (status) {
      HarnessAdapterStatus.notInstalled =>
        '$harnessName lists its models only when the $exe add-on is '
            'installed. Install it, then refresh. Until then, type the model '
            'and effort.',
      HarnessAdapterStatus.outdated =>
        'The $exe add-on for $harnessName is too old (needs '
            '${_catalogAdapterDetector.minimumVersion} or newer). Update it, '
            'then refresh. Until then, type the model and effort.',
      HarnessAdapterStatus.acpInUse => null,
    };
  }

  @override
  Future<Result<NodeOutcome>> execute(NodeExecutionContext context) async {
    final detection = await adapterDetector.detect();
    if (context.cancelSignal?.isRequested ?? false) {
      return const FailureResult(
        NodeExecutionFailure(
          'The run was cancelled before the harness started.',
        ),
      );
    }
    final name = adapterDetector.executableName;
    final (useAcp, line) = switch (detection.status) {
      HarnessAdapterStatus.acpInUse => (
        true,
        'Harness mode: ACP ($name ${detection.version})',
      ),
      HarnessAdapterStatus.notInstalled => (
        false,
        'Harness mode: headless ($name not installed)',
      ),
      HarnessAdapterStatus.outdated => (
        false,
        'Harness mode: headless ($name outdated; needs '
            '${adapterDetector.minimumVersion} or later)',
      ),
    };
    context.onOutput?.call('stderr', line);
    return await (useAcp ? acp : headless).execute(context);
  }
}
