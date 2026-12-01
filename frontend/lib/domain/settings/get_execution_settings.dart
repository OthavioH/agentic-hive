import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/settings/settings_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Loads the global [ExecutionSettings] from the backend.
final class GetExecutionSettings {
  /// Creates a [GetExecutionSettings] use case.
  const new(this._repository);

  final SettingsRepository _repository;

  /// Executes the use case.
  Future<Result<ExecutionSettings>> call() =>
      _repository.getExecutionSettings();
}
