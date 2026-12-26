import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'settings_state.freezed.dart';

/// Presentation state for the Settings page.
@freezed
sealed class SettingsState with _$SettingsState {
  /// Creates a [SettingsState].
  const factory({
    required AppSettings saved,
    required String agentsDirDraft,
    required Map<HarnessId, String> harnessOverridesDraft,
    required bool autoInstallSkillsDraft,
    required bool usageNotificationsDraft,
    required bool runSucceededNotificationsDraft,
    required bool runFailedNotificationsDraft,
    required bool humanAskedNotificationsDraft,
    required bool permissionRequestedNotificationsDraft,
    required bool updateChecksDraft,
    required ExecutionSettings savedExecution,
    required bool fullPermissionsDraft,
    required bool removeTemporaryWorktreesDraft,
    @Default(false) bool isSaving,
    @Default(<String, String>{}) Map<String, String> fieldErrors,
  }) = _SettingsState;

  const new _();

  /// Builds an initial [SettingsState] synchronized to [settings] and
  /// [execution].
  factory fromSettings(AppSettings settings, ExecutionSettings execution) =>
      SettingsState(
        saved: settings,
        agentsDirDraft: settings.effectiveAgentsDir,
        harnessOverridesDraft: Map<HarnessId, String>.from(
          settings.harnessOverrides,
        ),
        autoInstallSkillsDraft: settings.autoInstallSkills,
        usageNotificationsDraft: settings.usageNotifications,
        runSucceededNotificationsDraft: settings.runSucceededNotifications,
        runFailedNotificationsDraft: settings.runFailedNotifications,
        humanAskedNotificationsDraft: settings.humanAskedNotifications,
        permissionRequestedNotificationsDraft:
            settings.permissionRequestedNotifications,
        updateChecksDraft: settings.updateChecks,
        savedExecution: execution,
        fullPermissionsDraft: execution.fullPermissions ?? false,
        removeTemporaryWorktreesDraft:
            execution.removeTemporaryWorktreesOnFinish ?? false,
      );

  /// Whether any draft differs from [saved] or [savedExecution].
  bool get hasUnsavedChanges =>
      hasUnsavedAppChanges || hasUnsavedExecutionChanges;

  /// Whether any execution setting draft differs from [savedExecution].
  bool get hasUnsavedExecutionChanges =>
      fullPermissionsDraft != (savedExecution.fullPermissions ?? false) ||
      removeTemporaryWorktreesDraft !=
          (savedExecution.removeTemporaryWorktreesOnFinish ?? false);

  /// Whether any path, override, or skill auto-install draft differs from
  /// [saved].
  bool get hasUnsavedAppChanges {
    if (agentsDirDraft.trim() != saved.effectiveAgentsDir) return true;
    if (autoInstallSkillsDraft != saved.autoInstallSkills) return true;
    if (usageNotificationsDraft != saved.usageNotifications) return true;
    if (runSucceededNotificationsDraft != saved.runSucceededNotifications) {
      return true;
    }
    if (runFailedNotificationsDraft != saved.runFailedNotifications) {
      return true;
    }
    if (humanAskedNotificationsDraft != saved.humanAskedNotifications) {
      return true;
    }
    if (permissionRequestedNotificationsDraft !=
        saved.permissionRequestedNotifications) {
      return true;
    }
    if (updateChecksDraft != saved.updateChecks) return true;
    return !_mapsEqual(normalizedHarnessOverrides, saved.harnessOverrides);
  }

  /// Non-empty trimmed harness overrides ready to send in an update request.
  Map<HarnessId, String> get normalizedHarnessOverrides => <HarnessId, String>{
    for (final entry in harnessOverridesDraft.entries)
      if (entry.value.trim().isNotEmpty) entry.key: entry.value.trim(),
  };

  /// Builds an [UpdateSettingsRequest] from the current draft values.
  UpdateSettingsRequest toUpdateRequest() {
    final trimmedAgents = agentsDirDraft.trim();
    final agentsDir =
        trimmedAgents.isEmpty || trimmedAgents == saved.defaultAgentsDir
        ? null
        : trimmedAgents;
    return UpdateSettingsRequest(
      agentsDir: agentsDir,
      harnessOverrides: normalizedHarnessOverrides,
      autoInstallSkills: autoInstallSkillsDraft,
      usageNotifications: usageNotificationsDraft,
      runSucceededNotifications: runSucceededNotificationsDraft,
      runFailedNotifications: runFailedNotificationsDraft,
      humanAskedNotifications: humanAskedNotificationsDraft,
      permissionRequestedNotifications: permissionRequestedNotificationsDraft,
      updateChecks: updateChecksDraft,
    );
  }

  static bool _mapsEqual(Map<HarnessId, String> a, Map<HarnessId, String> b) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }
}
