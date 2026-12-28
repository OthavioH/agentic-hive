import 'dart:async';

import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'run_subagents_controller.g.dart';

/// Loads and live-updates all hive subagents belonging to workflow [runId].
@riverpod
class RunSubagentsController extends _$RunSubagentsController {
  @override
  Future<List<Subagent>> build(String runId) async {
    final watchEvents = ref.watch(watchSubagentEventsProvider);
    final listRunSubagents = ref.watch(listRunSubagentsProvider);

    final sub = watchEvents().listen(_onEvent);
    ref.onDispose(() => unawaited(sub.cancel()));

    final res = await listRunSubagents(runId);
    return switch (res) {
      Success<List<Subagent>>(:final value) => value,
      FailureResult<List<Subagent>>() => const <Subagent>[],
    };
  }

  void _onEvent(SubagentEventPayload event) {
    if (event is! SubagentEventUpserted) return;
    final subagent = event.subagent;
    if (subagent.runId != runId) return;
    final current = state.asData?.value;
    if (current == null) return;
    final next = List<Subagent>.of(current);
    final idx = next.indexWhere((s) => s.id == subagent.id);
    if (idx >= 0) {
      next[idx] = subagent;
    } else {
      next.add(subagent);
    }
    state = AsyncData<List<Subagent>>(next);
  }
}
