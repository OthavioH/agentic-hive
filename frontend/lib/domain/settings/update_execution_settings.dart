import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/settings/settings_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Replaces the global [ExecutionSettings] on the backend.
final class UpdateExecutionSettings {
  /// Creates an [UpdateExecutionSettings] use case.
  const new(this._repository);

  final SettingsRepository _repository;

  /// Executes the use case. Fields left null in [settings] are deleted.
  Future<Result<ExecutionSettings>> call(ExecutionSettings settings) =>
      _repository.updateExecutionSettings(settings);
}
