import 'dart:async';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/data/settings/file_picker_data_source.dart';
import 'package:agentic_hive_frontend/data/settings/settings_repository_impl.dart';
import 'package:agentic_hive_frontend/domain/settings/settings_repository.dart';
import 'package:agentic_hive_frontend/presentation/settings/controllers/settings_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeSettingsRepository implements SettingsRepository {
  Result<AppSettings> getResult = const Success(
    AppSettings(
      effectiveAgentsDir: '/default/agents',
      defaultAgentsDir: '/default/agents',
    ),
  );
  Result<AppSettings> updateResult = const Success(
    AppSettings(
      effectiveAgentsDir: '/default/agents',
      defaultAgentsDir: '/default/agents',
    ),
  );
  Completer<Result<AppSettings>>? pendingUpdate;
  UpdateSettingsRequest? lastRequest;
  Result<ExecutionSettings> getExecutionResult = const Success(
    ExecutionSettings(),
  );
  FailureResult<ExecutionSettings>? executionUpdateFailure;
  Completer<void>? executionUpdateGate;
  final List<ExecutionSettings> executionUpdates = <ExecutionSettings>[];
  final StreamController<AppSettings> updates =
      StreamController<AppSettings>.broadcast();

  @override
  Future<Result<ExecutionSettings>> getExecutionSettings() async =>
      getExecutionResult;

  @override
  Future<Result<ExecutionSettings>> updateExecutionSettings(
    ExecutionSettings settings,
  ) async {
    executionUpdates.add(settings);
    await executionUpdateGate?.future;
    return executionUpdateFailure ?? Success(settings);
  }

  @override
  Future<Result<AppSettings>> getSettings() async => getResult;

  @override
  Future<Result<AppSettings>> updateSettings(UpdateSettingsRequest request) {
    lastRequest = request;
    if (pendingUpdate != null) {
      return pendingUpdate!.future;
    }
    return Future<Result<AppSettings>>.value(updateResult);
  }

  @override
  Stream<AppSettings> watchSettingsUpdates() => updates.stream;

  Future<void> dispose() => updates.close();
}

final class _FakeFilePickerDataSource implements FilePickerDataSource {
  String? nextDirectory;
  String? nextFile;

  @override
  Future<String?> pickDirectory({String? initialDirectory}) async =>
      nextDirectory;

  @override
  Future<String?> pickFile({String? initialDirectory}) async => nextFile;
}

void main() {
  const initialSettings = AppSettings(
    agentsDir: '/custom/agents',
    effectiveAgentsDir: '/custom/agents',
    defaultAgentsDir: '/default/agents',
    harnessOverrides: <HarnessId, String>{
      HarnessId.claudeCode: '/usr/local/bin/claude',
    },
  );

  group('SettingsController', () {
    test('loads initial settings and tracks dirty state', () async {
      final repo = _FakeSettingsRepository()
        ..getResult = const Success(initialSettings);
      addTearDown(repo.dispose);
      final picker = _FakeFilePickerDataSource();

      final container = ProviderContainer.test(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(repo),
          filePickerDataSourceProvider.overrideWithValue(picker),
        ],
      );

      final initial = await container.read(settingsControllerProvider.future);
      expect(initial.hasUnsavedChanges, isFalse);
      expect(initial.agentsDirDraft, '/custom/agents');
      expect(
        initial.harnessOverridesDraft[HarnessId.claudeCode],
        '/usr/local/bin/claude',
      );

      final notifier = container.read(settingsControllerProvider.notifier)
        ..setAgentsDir('/other/agents');
      final dirty = container.read(settingsControllerProvider).requireValue;
      expect(dirty.hasUnsavedChanges, isTrue);

      notifier.discard();
      final reverted = container.read(settingsControllerProvider).requireValue;
      expect(reverted.hasUnsavedChanges, isFalse);
      expect(reverted.agentsDirDraft, '/custom/agents');
    });

    test(
      'save updates snapshot and preserves draft with fieldErrors on failure',
      () async {
        final repo = _FakeSettingsRepository()
          ..getResult = const Success(initialSettings);
        addTearDown(repo.dispose);

        final container = ProviderContainer.test(
          overrides: [settingsRepositoryProvider.overrideWithValue(repo)],
        );
        final sub = container.listen(settingsControllerProvider, (_, _) {});
        addTearDown(sub.close);

        await container.read(settingsControllerProvider.future);
        final notifier = container.read(settingsControllerProvider.notifier)
          ..setAgentsDir('/invalid/agents')
          ..setHarnessOverride(HarnessId.codex, '/invalid/codex');

        repo.updateResult = const FailureResult<AppSettings>(
          ValidationFailure(
            'Validation failed',
            details: <String, String>{
              'agentsDir': 'Agents folder does not exist.',
              'harnessOverrides.codex': 'Not executable.',
            },
          ),
        );

        final failResult = await notifier.save();
        expect(failResult, isA<FailureResult<void>>());
        final failedState = container
            .read(settingsControllerProvider)
            .requireValue;
        expect(failedState.isSaving, isFalse);
        expect(failedState.agentsDirDraft, '/invalid/agents');
        expect(
          failedState.fieldErrors['agentsDir'],
          'Agents folder does not exist.',
        );
        expect(
          failedState.fieldErrors['harnessOverrides.codex'],
          'Not executable.',
        );

        // Editing a field clears its inline error.
        notifier.setAgentsDir('/valid/agents');
        expect(
          container
              .read(settingsControllerProvider)
              .requireValue
              .fieldErrors
              .containsKey('agentsDir'),
          isFalse,
        );

        const savedSettings = AppSettings(
          agentsDir: '/valid/agents',
          effectiveAgentsDir: '/valid/agents',
          defaultAgentsDir: '/default/agents',
          harnessOverrides: <HarnessId, String>{
            HarnessId.claudeCode: '/usr/local/bin/claude',
            HarnessId.codex: '/invalid/codex',
          },
        );
        repo.updateResult = const Success(savedSettings);

        final okResult = await notifier.save();
        expect(okResult, isA<Success<void>>());
        final savedState = container
            .read(settingsControllerProvider)
            .requireValue;
        expect(savedState.hasUnsavedChanges, isFalse);
        expect(savedState.fieldErrors, isEmpty);
        expect(savedState.saved, savedSettings);
      },
    );

    test('reset, clear, and browse actions update drafts cleanly', () async {
      final repo = _FakeSettingsRepository()
        ..getResult = const Success(initialSettings);
      addTearDown(repo.dispose);
      final picker = _FakeFilePickerDataSource()
        ..nextDirectory = '/picked/dir'
        ..nextFile = '/picked/gemini';

      final container = ProviderContainer.test(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(repo),
          filePickerDataSourceProvider.overrideWithValue(picker),
        ],
      );

      await container.read(settingsControllerProvider.future);
      final notifier = container.read(settingsControllerProvider.notifier)
        ..resetAgentsDirToDefault()
        ..clearHarnessOverride(HarnessId.claudeCode);

      var state = container.read(settingsControllerProvider).requireValue;
      expect(state.agentsDirDraft, '/default/agents');
      expect(state.harnessOverridesDraft, isEmpty);
      expect(state.toUpdateRequest().agentsDir, isNull);

      await notifier.browseAgentsDir();
      await notifier.browseHarnessExecutable(HarnessId.geminiCli);

      state = container.read(settingsControllerProvider).requireValue;
      expect(state.agentsDirDraft, '/picked/dir');
      expect(
        state.harnessOverridesDraft[HarnessId.geminiCli],
        '/picked/gemini',
      );
    });

    test(
      'live settingsUpdated stream updates clean state and keeps dirty draft',
      () async {
        final repo = _FakeSettingsRepository()
          ..getResult = const Success(initialSettings);
        addTearDown(repo.dispose);

        final container = ProviderContainer.test(
          overrides: [settingsRepositoryProvider.overrideWithValue(repo)],
        );
        final sub = container.listen(settingsControllerProvider, (_, _) {});
        addTearDown(sub.close);

        await container.read(settingsControllerProvider.future);

        const remoteUpdate = AppSettings(
          agentsDir: '/remote/agents',
          effectiveAgentsDir: '/remote/agents',
          defaultAgentsDir: '/default/agents',
        );
        repo.updates.add(remoteUpdate);
        await Future<void>.delayed(Duration.zero);

        var state = container.read(settingsControllerProvider).requireValue;
        expect(state.agentsDirDraft, '/remote/agents');
        expect(state.hasUnsavedChanges, isFalse);

        // Now make local draft dirty, then emit another remote update.
        container
            .read(settingsControllerProvider.notifier)
            .setAgentsDir('/local/draft');
        const remoteUpdate2 = AppSettings(
          agentsDir: '/remote/agents2',
          effectiveAgentsDir: '/remote/agents2',
          defaultAgentsDir: '/default/agents',
        );
        repo.updates.add(remoteUpdate2);
        await Future<void>.delayed(Duration.zero);

        state = container.read(settingsControllerProvider).requireValue;
        expect(state.saved, remoteUpdate2);
        expect(state.agentsDirDraft, '/local/draft');
      },
    );

    test(
      'preserves edits typed while save is in flight without overwriting',
      () async {
        final pending = Completer<Result<AppSettings>>();
        final repo = _FakeSettingsRepository()
          ..getResult = const Success(initialSettings)
          ..pendingUpdate = pending;
        addTearDown(repo.dispose);

        final container = ProviderContainer.test(
          overrides: [settingsRepositoryProvider.overrideWithValue(repo)],
        );
        final sub = container.listen(settingsControllerProvider, (_, _) {});
        addTearDown(sub.close);

        await container.read(settingsControllerProvider.future);
        final notifier = container.read(settingsControllerProvider.notifier)
          ..setAgentsDir('/saved/agents');

        final saveFuture = notifier.save();
        // Simulate an edit to a harness override while save() is in flight.
        notifier.setHarnessOverride(HarnessId.codex, '/new/codex');

        pending.complete(
          const Success(
            AppSettings(
              agentsDir: '/saved/agents',
              effectiveAgentsDir: '/saved/agents',
              defaultAgentsDir: '/default/agents',
              harnessOverrides: <HarnessId, String>{
                HarnessId.claudeCode: '/usr/local/bin/claude',
              },
            ),
          ),
        );
        await saveFuture;

        final after = container.read(settingsControllerProvider).requireValue;
        expect(after.agentsDirDraft, '/saved/agents');
        expect(after.harnessOverridesDraft[HarnessId.codex], '/new/codex');
        expect(after.hasUnsavedChanges, isTrue);
      },
    );

    test(
      'autoInstallSkillsDraft tracks dirty state, sends in update, discards, '
      'and refreshes on WS when clean',
      () async {
        final repo = _FakeSettingsRepository()
          ..getResult = const Success(initialSettings);
        addTearDown(repo.dispose);

        final container = ProviderContainer.test(
          overrides: [settingsRepositoryProvider.overrideWithValue(repo)],
        );
        final sub = container.listen(settingsControllerProvider, (_, _) {});
        addTearDown(sub.close);

        final initial = await container.read(settingsControllerProvider.future);
        expect(initial.autoInstallSkillsDraft, isTrue);
        expect(initial.hasUnsavedChanges, isFalse);
        expect(initial.toUpdateRequest().autoInstallSkills, isTrue);

        final notifier = container.read(settingsControllerProvider.notifier)
          ..setAutoInstallSkills(false);
        final dirty = container.read(settingsControllerProvider).requireValue;
        expect(dirty.autoInstallSkillsDraft, isFalse);
        expect(dirty.hasUnsavedChanges, isTrue);
        expect(dirty.toUpdateRequest().autoInstallSkills, isFalse);

        notifier.discard();
        final reverted = container
            .read(settingsControllerProvider)
            .requireValue;
        expect(reverted.autoInstallSkillsDraft, isTrue);
        expect(reverted.hasUnsavedChanges, isFalse);

        notifier.setAutoInstallSkills(false);
        repo.updateResult = Success(
          initialSettings.copyWith(autoInstallSkills: false),
        );
        final saveResult = await notifier.save();
        expect(saveResult.isSuccess, isTrue);
        expect(repo.lastRequest?.autoInstallSkills, isFalse);
        expect(
          container
              .read(settingsControllerProvider)
              .requireValue
              .hasUnsavedChanges,
          isFalse,
        );

        repo.updates.add(initialSettings.copyWith(autoInstallSkills: true));
        await Future<void>.delayed(Duration.zero);
        expect(
          container
              .read(settingsControllerProvider)
              .requireValue
              .autoInstallSkillsDraft,
          isTrue,
        );
      },
    );

    test(
      'usageNotificationsDraft tracks dirty state, sends in update, discards, '
      'and refreshes on WS when clean or preserves dirty draft',
      () async {
        final repo = _FakeSettingsRepository()
          ..getResult = const Success(initialSettings);
        addTearDown(repo.dispose);

        final container = ProviderContainer.test(
          overrides: [settingsRepositoryProvider.overrideWithValue(repo)],
        );
        final sub = container.listen(settingsControllerProvider, (_, _) {});
        addTearDown(sub.close);

        final initial = await container.read(settingsControllerProvider.future);
        expect(initial.usageNotificationsDraft, isTrue);
        expect(initial.hasUnsavedChanges, isFalse);
        expect(initial.toUpdateRequest().usageNotifications, isTrue);

        final notifier = container.read(settingsControllerProvider.notifier)
          ..setUsageNotifications(false);
        final dirty = container.read(settingsControllerProvider).requireValue;
        expect(dirty.usageNotificationsDraft, isFalse);
        expect(dirty.hasUnsavedChanges, isTrue);
        expect(dirty.toUpdateRequest().usageNotifications, isFalse);

        // External settings update while dirty keeps the draft.
        repo.updates.add(initialSettings.copyWith(agentsDir: '/other/agents'));
        await Future<void>.delayed(Duration.zero);
        expect(
          container
              .read(settingsControllerProvider)
              .requireValue
              .usageNotificationsDraft,
          isFalse,
        );

        notifier.discard();
        final reverted = container
            .read(settingsControllerProvider)
            .requireValue;
        expect(reverted.usageNotificationsDraft, isTrue);
        expect(reverted.hasUnsavedChanges, isFalse);

        notifier.setUsageNotifications(false);
        repo.updateResult = Success(
          initialSettings.copyWith(usageNotifications: false),
        );
        final saveResult = await notifier.save();
        expect(saveResult.isSuccess, isTrue);
        expect(repo.lastRequest?.usageNotifications, isFalse);
        expect(
          container
              .read(settingsControllerProvider)
              .requireValue
              .hasUnsavedChanges,
          isFalse,
        );

        repo.updates.add(initialSettings.copyWith(usageNotifications: true));
        await Future<void>.delayed(Duration.zero);
        expect(
          container
              .read(settingsControllerProvider)
              .requireValue
              .usageNotificationsDraft,
          isTrue,
        );
      },
    );

    final notificationCases =
        <
          ({
            String name,
            bool Function(SettingsState) readDraft,
            bool? Function(UpdateSettingsRequest) readRequest,
            void Function(SettingsController, bool) setDraft,
            AppSettings Function(AppSettings, bool) withValue,
          })
        >[
          (
            name: 'runSucceededNotificationsDraft',
            readDraft: (s) => s.runSucceededNotificationsDraft,
            readRequest: (r) => r.runSucceededNotifications,
            setDraft: (c, v) => c.setRunSucceededNotifications(v),
            withValue: (s, v) => s.copyWith(runSucceededNotifications: v),
          ),
          (
            name: 'runFailedNotificationsDraft',
            readDraft: (s) => s.runFailedNotificationsDraft,
            readRequest: (r) => r.runFailedNotifications,
            setDraft: (c, v) => c.setRunFailedNotifications(v),
            withValue: (s, v) => s.copyWith(runFailedNotifications: v),
          ),
          (
            name: 'humanAskedNotificationsDraft',
            readDraft: (s) => s.humanAskedNotificationsDraft,
            readRequest: (r) => r.humanAskedNotifications,
            setDraft: (c, v) => c.setHumanAskedNotifications(v),
            withValue: (s, v) => s.copyWith(humanAskedNotifications: v),
          ),
          (
            name: 'permissionRequestedNotificationsDraft',
            readDraft: (s) => s.permissionRequestedNotificationsDraft,
            readRequest: (r) => r.permissionRequestedNotifications,
            setDraft: (c, v) => c.setPermissionRequestedNotifications(v),
            withValue: (s, v) =>
                s.copyWith(permissionRequestedNotifications: v),
          ),
          (
            name: 'updateChecksDraft',
            readDraft: (s) => s.updateChecksDraft,
            readRequest: (r) => r.updateChecks,
            setDraft: (c, v) => c.setUpdateChecks(v),
            withValue: (s, v) => s.copyWith(updateChecks: v),
          ),
        ];

    for (final c in notificationCases) {
      test('${c.name} tracks dirty state, sends in update, discards, '
          'and refreshes on WS when clean or preserves dirty draft', () async {
        final repo = _FakeSettingsRepository()
          ..getResult = const Success(initialSettings);
        addTearDown(repo.dispose);

        final container = ProviderContainer.test(
          overrides: [settingsRepositoryProvider.overrideWithValue(repo)],
        );
        final sub = container.listen(settingsControllerProvider, (_, _) {});
        addTearDown(sub.close);

        final initial = await container.read(settingsControllerProvider.future);
        expect(c.readDraft(initial), isTrue);
        expect(initial.hasUnsavedChanges, isFalse);
        expect(c.readRequest(initial.toUpdateRequest()), isTrue);

        final notifier = container.read(settingsControllerProvider.notifier);
        c.setDraft(notifier, false);
        final dirty = container.read(settingsControllerProvider).requireValue;
        expect(c.readDraft(dirty), isFalse);
        expect(dirty.hasUnsavedChanges, isTrue);
        expect(c.readRequest(dirty.toUpdateRequest()), isFalse);

        // External settings update while dirty keeps the draft.
        repo.updates.add(initialSettings.copyWith(agentsDir: '/other/agents'));
        await Future<void>.delayed(Duration.zero);
        expect(
          c.readDraft(container.read(settingsControllerProvider).requireValue),
          isFalse,
        );

        notifier.discard();
        final reverted = container
            .read(settingsControllerProvider)
            .requireValue;
        expect(c.readDraft(reverted), isTrue);
        expect(reverted.hasUnsavedChanges, isFalse);

        c.setDraft(notifier, false);
        repo.updateResult = Success(c.withValue(initialSettings, false));
        final saveResult = await notifier.save();
        expect(saveResult.isSuccess, isTrue);
        expect(c.readRequest(repo.lastRequest!), isFalse);
        expect(
          container
              .read(settingsControllerProvider)
              .requireValue
              .hasUnsavedChanges,
          isFalse,
        );

        repo.updates.add(c.withValue(initialSettings, true));
        await Future<void>.delayed(Duration.zero);
        expect(
          c.readDraft(container.read(settingsControllerProvider).requireValue),
          isTrue,
        );
      });
    }
  });

  group('SettingsController full permissions', () {
    const execution = ExecutionSettings(
      defaultIsolationMode: WorkspaceIsolationMode.direct,
      ignorePatterns: <String>['build/'],
      defaultShell: 'bash',
    );

    late _FakeSettingsRepository repo;
    late ProviderContainer container;

    setUp(() {
      repo = _FakeSettingsRepository()
        ..getResult = const Success(initialSettings)
        ..getExecutionResult = const Success(execution);
      addTearDown(repo.dispose);
      container = ProviderContainer.test(
        retry: (_, _) => null,
        overrides: [settingsRepositoryProvider.overrideWithValue(repo)],
      );
    });

    Future<SettingsController> load() async {
      final sub = container.listen(settingsControllerProvider, (_, _) {});
      addTearDown(sub.close);
      await container.read(settingsControllerProvider.future);
      final notifier = container.read(settingsControllerProvider.notifier);
      return notifier;
    }

    SettingsState current() =>
        container.read(settingsControllerProvider).requireValue;

    test('a null global value loads as off', () async {
      await load();

      expect(current().fullPermissionsDraft, isFalse);
      expect(current().hasUnsavedChanges, isFalse);
    });

    test('a true global value loads as on', () async {
      repo.getExecutionResult = const Success(
        ExecutionSettings(fullPermissions: true),
      );
      await load();

      expect(current().fullPermissionsDraft, isTrue);
      expect(current().hasUnsavedChanges, isFalse);
    });

    test('a failed execution load gives an error state', () async {
      repo.getExecutionResult = const FailureResult(NetworkFailure('down'));

      await expectLater(load(), throwsA(isA<NetworkFailure>()));
    });

    test('setFullPermissions dirties the state and discard reverts', () async {
      final notifier = (await load())..setFullPermissions(true);

      expect(current().hasUnsavedChanges, isTrue);

      notifier.discard();

      expect(current().fullPermissionsDraft, isFalse);
      expect(current().hasUnsavedChanges, isFalse);
    });

    test(
      'saving only the switch keeps the other global execution fields',
      () async {
        final notifier = (await load())..setFullPermissions(true);

        final result = await notifier.save();

        expect(result.isSuccess, isTrue);
        expect(repo.executionUpdates, <ExecutionSettings>[
          execution.copyWith(fullPermissions: true),
        ]);
        expect(repo.lastRequest, isNull);
        expect(current().fullPermissionsDraft, isTrue);
        expect(current().hasUnsavedChanges, isFalse);
        expect(current().isSaving, isFalse);
      },
    );

    test('saving only app settings skips the execution endpoint', () async {
      final notifier = (await load())..setAutoInstallSkills(false);
      repo.updateResult = Success(
        initialSettings.copyWith(autoInstallSkills: false),
      );

      await notifier.save();

      expect(repo.lastRequest, isNotNull);
      expect(repo.executionUpdates, isEmpty);
      expect(current().hasUnsavedChanges, isFalse);
    });

    test('saving both calls both endpoints', () async {
      final notifier = (await load())
        ..setAutoInstallSkills(false)
        ..setFullPermissions(true);
      repo.updateResult = Success(
        initialSettings.copyWith(autoInstallSkills: false),
      );

      final result = await notifier.save();

      expect(result.isSuccess, isTrue);
      expect(repo.lastRequest, isNotNull);
      expect(repo.executionUpdates.single.fullPermissions, isTrue);
      expect(current().hasUnsavedChanges, isFalse);
    });

    test('a failed app update never reaches the execution endpoint', () async {
      final notifier = (await load())
        ..setAutoInstallSkills(false)
        ..setFullPermissions(true);
      repo.updateResult = const FailureResult(NetworkFailure('down'));

      final result = await notifier.save();

      expect(result, isA<FailureResult<void>>());
      expect(repo.executionUpdates, isEmpty);
      expect(current().fullPermissionsDraft, isTrue);
      expect(current().autoInstallSkillsDraft, isFalse);
      expect(current().isSaving, isFalse);
    });

    test(
      'a failed execution update keeps the draft and the saved app settings',
      () async {
        final saved = initialSettings.copyWith(autoInstallSkills: false);
        final notifier = (await load())
          ..setAutoInstallSkills(false)
          ..setFullPermissions(true);
        repo
          ..updateResult = Success(saved)
          ..executionUpdateFailure = const FailureResult(
            ValidationFailure(
              'Nope.',
              details: <String, String>{'agentsDir': 'unrelated'},
            ),
          );

        final result = await notifier.save();

        expect(result, isA<FailureResult<void>>());
        expect(current().isSaving, isFalse);
        expect(current().saved, saved);
        expect(current().fieldErrors, isEmpty);
        expect(current().fullPermissionsDraft, isTrue);
        expect(current().hasUnsavedAppChanges, isFalse);
        expect(current().hasUnsavedExecutionChanges, isTrue);
      },
    );

    test('a toggle made while saving survives the save', () async {
      final gate = Completer<void>();
      repo.executionUpdateGate = gate;
      final notifier = (await load())..setFullPermissions(true);

      final save = notifier.save();
      await Future<void>.delayed(Duration.zero);
      notifier.setFullPermissions(false);
      gate.complete();
      await save;

      expect(current().savedExecution.fullPermissions, isTrue);
      expect(current().fullPermissionsDraft, isFalse);
      expect(current().hasUnsavedChanges, isTrue);
    });

    test('disposal during the app update skips the execution call', () async {
      final pending = Completer<Result<AppSettings>>();
      repo.pendingUpdate = pending;
      final notifier = (await load())
        ..setAutoInstallSkills(false)
        ..setFullPermissions(true);

      final save = notifier.save();
      container.dispose();
      pending.complete(const Success(initialSettings));

      expect(await save, isA<FailureResult<void>>());
      expect(repo.executionUpdates, isEmpty);
    });

    test('disposal during the execution update reports a failure', () async {
      final gate = Completer<void>();
      repo.executionUpdateGate = gate;
      final notifier = (await load())..setFullPermissions(true);

      final save = notifier.save();
      await Future<void>.delayed(Duration.zero);
      container.dispose();
      gate.complete();

      expect(await save, isA<FailureResult<void>>());
    });

    test('a live app settings update keeps the execution fields', () async {
      await load();
      const remote = AppSettings(
        effectiveAgentsDir: '/remote/agents',
        defaultAgentsDir: '/default/agents',
      );
      repo.updates.add(remote);
      await Future<void>.delayed(Duration.zero);

      expect(current().saved, remote);
      expect(current().savedExecution, execution);

      container
          .read(settingsControllerProvider.notifier)
          .setFullPermissions(true);
      repo.updates.add(initialSettings);
      await Future<void>.delayed(Duration.zero);

      expect(current().saved, initialSettings);
      expect(current().savedExecution, execution);
      expect(current().fullPermissionsDraft, isTrue);
    });

    test(
      'a live update refreshes clean app fields while only the switch saves',
      () async {
        final gate = Completer<void>();
        repo.executionUpdateGate = gate;
        final notifier = (await load())..setFullPermissions(true);
        final save = notifier.save();
        await Future<void>.delayed(Duration.zero);
        const remote = AppSettings(
          agentsDir: '/remote/agents',
          effectiveAgentsDir: '/remote/agents',
          defaultAgentsDir: '/default/agents',
        );

        repo.updates.add(remote);
        await Future<void>.delayed(Duration.zero);

        expect(current().isSaving, isTrue);
        expect(current().agentsDirDraft, '/remote/agents');
        expect(current().hasUnsavedAppChanges, isFalse);
        gate.complete();
        await save;
        expect(repo.lastRequest, isNull);
        expect(current().hasUnsavedChanges, isFalse);
      },
    );

    test(
      'setRemoveTemporaryWorktrees(true) saves and keeps fullPermissions',
      () async {
        final notifier = (await load())..setRemoveTemporaryWorktrees(true);
        expect(current().hasUnsavedExecutionChanges, isTrue);

        final result = await notifier.save();

        expect(result, isA<Success<void>>());
        expect(repo.executionUpdates, hasLength(1));
        expect(
          repo.executionUpdates.single.removeTemporaryWorktreesOnFinish,
          isTrue,
        );
        expect(repo.executionUpdates.single.fullPermissions, isNull);
        expect(
          current().savedExecution.removeTemporaryWorktreesOnFinish,
          isTrue,
        );
        expect(current().hasUnsavedChanges, isFalse);
      },
    );

    test('both execution drafts changed in one save send both', () async {
      final notifier = (await load())
        ..setFullPermissions(true)
        ..setRemoveTemporaryWorktrees(true);

      await notifier.save();

      expect(repo.executionUpdates, hasLength(1));
      expect(repo.executionUpdates.single.fullPermissions, isTrue);
      expect(
        repo.executionUpdates.single.removeTemporaryWorktreesOnFinish,
        isTrue,
      );
    });

    test('remove temporary worktrees toggle while saving survives', () async {
      final gate = Completer<void>();
      repo.executionUpdateGate = gate;
      final notifier = (await load())..setRemoveTemporaryWorktrees(true);

      final save = notifier.save();
      await Future<void>.delayed(Duration.zero);
      notifier.setRemoveTemporaryWorktrees(false);
      gate.complete();
      await save;

      expect(current().savedExecution.removeTemporaryWorktreesOnFinish, isTrue);
      expect(current().removeTemporaryWorktreesDraft, isFalse);
      expect(current().hasUnsavedChanges, isTrue);
    });

    test('discard resets removeTemporaryWorktreesDraft', () async {
      final notifier = (await load())..setRemoveTemporaryWorktrees(true);
      expect(current().removeTemporaryWorktreesDraft, isTrue);

      notifier.discard();

      expect(current().removeTemporaryWorktreesDraft, isFalse);
      expect(current().hasUnsavedChanges, isFalse);
    });
  });
}
