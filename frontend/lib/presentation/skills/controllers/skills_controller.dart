import 'package:agentic_hive_frontend/core/di/use_case_providers.dart';
import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/skills/skills_repository.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/active_chat_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_commands_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'skills_controller.g.dart';

/// UI state of a skill list.
@immutable
final class SkillsState {
  /// Creates a [SkillsState].
  const new({
    required this.response,
    this.togglingIds = const <String>{},
    this.isRefreshing = false,
    this.actionError,
  });

  /// Latest list from the backend.
  final HarnessSkillsResponse response;

  /// Ids of the skills being switched.
  final Set<String> togglingIds;

  /// Whether a manual refresh is in flight.
  final bool isRefreshing;

  /// Latest failed action, if any.
  final Failure? actionError;
}

/// Loads, switches and opens the skills of [scope].
@riverpod
class SkillsController extends _$SkillsController {
  @override
  Future<SkillsState> build(SkillsScope scope) async =>
      switch (await ref.watch(listSkillsUseCaseProvider)(scope)) {
        Success<HarnessSkillsResponse>(:final value) => SkillsState(
          response: value,
        ),
        FailureResult<HarnessSkillsResponse>(:final failure) =>
          throw StateError(failure.message),
      };

  /// Reads the list again, keeping the current one on screen meanwhile.
  Future<void> refresh() async {
    final current = state.value;
    if (current == null) return ref.invalidateSelf();
    if (current.isRefreshing) return;
    state = AsyncData(
      SkillsState(
        response: current.response,
        togglingIds: current.togglingIds,
        isRefreshing: true,
      ),
    );
    final result = await ref.read(listSkillsUseCaseProvider)(scope);
    if (!ref.mounted) return;
    _apply(result, togglingIds: state.requireValue.togglingIds);
  }

  /// Switches the skill [skillId] on or off.
  Future<void> setEnabled(String skillId, {required bool enabled}) async {
    final current = state.value;
    if (current == null || current.togglingIds.contains(skillId)) return;
    state = AsyncData(
      SkillsState(
        response: current.response,
        togglingIds: <String>{...current.togglingIds, skillId},
        isRefreshing: current.isRefreshing,
      ),
    );
    final result = await ref.read(setSkillEnabledUseCaseProvider)(
      scope,
      skillId,
      enabled: enabled,
    );
    if (!ref.mounted) return;
    _apply(
      result,
      togglingIds: <String>{...state.requireValue.togglingIds}..remove(skillId),
      isRefreshing: state.requireValue.isRefreshing,
    );
    if (result.isSuccess) _reloadSlashCommands();
  }

  /// Opens the folder or the `SKILL.md` of the skill [skillId].
  Future<void> open(String skillId, SkillOpenTarget target) async {
    final result = await ref.read(openSkillUseCaseProvider)(
      scope,
      skillId,
      target,
    );
    if (!ref.mounted) return;
    final current = state.value;
    if (current == null) return;
    state = AsyncData(
      SkillsState(
        response: current.response,
        togglingIds: current.togglingIds,
        isRefreshing: current.isRefreshing,
        actionError: result.failureOrNull,
      ),
    );
  }

  void _apply(
    Result<HarnessSkillsResponse> result, {
    required Set<String> togglingIds,
    bool isRefreshing = false,
  }) => state = AsyncData(
    SkillsState(
      response: result.valueOrNull ?? state.requireValue.response,
      togglingIds: togglingIds,
      isRefreshing: isRefreshing,
      actionError: result.failureOrNull,
    ),
  );

  /// The `/` menu offers skills, so what it knows is out of date now.
  void _reloadSlashCommands() {
    if (scope.chatId case final chatId?) {
      ref.read(activeChatControllerProvider(chatId).notifier).forgetCommands();
    }
    ref.invalidate(chatCommandsProvider);
  }
}
