import 'package:agentic_hive_frontend/domain/subagents/subagent_repository.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Subscribes to live `subagent.event` WebSocket messages.
final class WatchSubagentEvents {
  /// Creates a [WatchSubagentEvents] use case.
  const new(this._repository);

  final SubagentRepository _repository;

  /// Returns the broadcast stream of subagent events.
  Stream<SubagentEventPayload> call() => _repository.watchEvents();
}
