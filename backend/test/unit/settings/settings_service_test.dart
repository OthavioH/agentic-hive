import 'dart:io';

import 'package:agentic_hive_backend/src/config/app_config.dart';
import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/agents/agent_directory_watcher.dart';
import 'package:agentic_hive_backend/src/data/agents/local_agent_repository.dart';
import 'package:agentic_hive_backend/src/data/settings/drift_settings_repository.dart';
import 'package:agentic_hive_backend/src/data/settings/os_executable_validator.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_detector.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/settings/executable_validator.dart';
import 'package:agentic_hive_backend/src/domain/settings/settings_service.dart';
import 'package:agentic_hive_backend/src/runtime/runtime_mode.dart';
import 'package:agentic_hive_backend/src/ws/connection_registry.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory tempDir;
  late Directory defaultAgentsDir;
  late Directory customAgentsDir;
  late AppDatabase db;
  late DriftSettingsRepository repository;
  late LocalAgentRepository agentRepository;
  late AgentDirectoryWatcher agentWatcher;
  late _FakeDetector claudeDetector;
  late _FakeDetector codexDetector;
  late DefaultHarnessService harnessService;
  late _FakeExecutableValidator executableValidator;
  late DefaultSettingsService service;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('settings_service_');
    defaultAgentsDir = Directory(p.join(tempDir.path, 'agents'))..createSync();
    customAgentsDir = Directory(p.join(tempDir.path, 'custom-agents'))
      ..createSync();

    db = AppDatabase(NativeDatabase.memory());
    await db.customSelect('SELECT 1').get();
    repository = DriftSettingsRepository(db);

    agentRepository = LocalAgentRepository(agentsDir: defaultAgentsDir.path);
    agentWatcher = AgentDirectoryWatcher(
      agentsDir: defaultAgentsDir.path,
      repository: agentRepository,
      registry: ConnectionRegistry(),
    );

    claudeDetector = _FakeDetector(HarnessId.claudeCode);
    codexDetector = _FakeDetector(HarnessId.codex);
    harnessService = DefaultHarnessService(
      detectors: [claudeDetector, codexDetector],
    );

    executableValidator = _FakeExecutableValidator();
    service = DefaultSettingsService(
      repository: repository,
      config: AppConfig(mode: RuntimeMode.development, dataDir: tempDir.path),
      executableValidator: executableValidator,
      agentRepository: agentRepository,
      agentDirectoryWatcher: agentWatcher,
      harnessService: harnessService,
    );

    addTearDown(() async {
      await service.dispose();
      await harnessService.dispose();
      await agentWatcher.close();
      await db.close();
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });
  });

  group('getSettings', () {
    test('returns defaults when SQLite settings table is empty', () async {
      final result = await service.getSettings();
      expect(result, isA<Success<AppSettings>>());
      final settings = (result as Success<AppSettings>).value;
      expect(settings.agentsDir, isNull);
      expect(settings.effectiveAgentsDir, defaultAgentsDir.path);
      expect(settings.defaultAgentsDir, defaultAgentsDir.path);
      expect(settings.harnessOverrides, isEmpty);
    });
  });

  group('updateSettings atomic validation', () {
    test(
      'collects all per-field errors and performs no partial writes',
      () async {
        final nonExecFile = File(p.join(tempDir.path, 'not-exec.txt'))
          ..writeAsStringSync('hello');

        final emitted = <AppSettings>[];
        final sub = service.settingsUpdates.listen(emitted.add);
        addTearDown(sub.cancel);

        final result = await service.updateSettings(
          UpdateSettingsRequest(
            agentsDir: 'relative/agents',
            harnessOverrides: {
              HarnessId.claudeCode: 'relative/claude',
              HarnessId.codex: nonExecFile.path,
            },
          ),
        );

        expect(result, isA<FailureResult<AppSettings>>());
        final failure = (result as FailureResult<AppSettings>).failure;
        expect(failure, isA<ValidationFailure>());
        final validation = failure as ValidationFailure;
        expect(validation.details, isNotNull);
        expect(
          validation.details!.keys,
          unorderedEquals([
            'agentsDir',
            'harnessOverrides.claude_code',
            'harnessOverrides.codex',
          ]),
        );

        // Nothing persisted or emitted.
        final stored = await repository.getAll();
        expect((stored as Success<Map<String, String>>).value, isEmpty);
        expect(emitted, isEmpty);
      },
    );
  });

  group('updateSettings live F2/F3 reload', () {
    test(
      'updates agentsDir without moving files and resets to default',
      () async {
        final existingAgent = File(p.join(defaultAgentsDir.path, 'a.md'))
          ..writeAsStringSync('# Agent A');
        final customAgent = File(p.join(customAgentsDir.path, 'b.md'))
          ..writeAsStringSync('# Agent B');

        final emitted = <AppSettings>[];
        final sub = service.settingsUpdates.listen(emitted.add);
        addTearDown(sub.cancel);

        final updateRes = await service.updateSettings(
          UpdateSettingsRequest(agentsDir: customAgentsDir.path),
        );
        expect(updateRes, isA<Success<AppSettings>>());
        final updated = (updateRes as Success<AppSettings>).value;
        expect(updated.agentsDir, customAgentsDir.path);
        expect(updated.effectiveAgentsDir, customAgentsDir.path);

        // F2 repository & watcher switched without moving files.
        await pumpEventQueue();
        expect(agentRepository.agentsDir, customAgentsDir.path);
        expect(agentWatcher.agentsDir, customAgentsDir.path);
        expect(existingAgent.existsSync(), isTrue);
        expect(customAgent.existsSync(), isTrue);
        expect(emitted, [updated]);

        // Reset agentsDir.
        final resetRes = await service.updateSettings(
          const UpdateSettingsRequest(agentsDir: ''),
        );
        expect(resetRes, isA<Success<AppSettings>>());
        final reset = (resetRes as Success<AppSettings>).value;
        expect(reset.agentsDir, isNull);
        expect(reset.effectiveAgentsDir, defaultAgentsDir.path);
        expect(agentRepository.agentsDir, defaultAgentsDir.path);
        expect(agentWatcher.agentsDir, defaultAgentsDir.path);
      },
    );

    test(
      'uses config.agentsDir as single source of truth for default and reset',
      () async {
        final yamlAgentsDir = Directory(p.join(tempDir.path, 'yaml-agents'))
          ..createSync();
        final yamlAgentRepo = LocalAgentRepository(
          agentsDir: yamlAgentsDir.path,
        );
        final yamlWatcher = AgentDirectoryWatcher(
          agentsDir: yamlAgentsDir.path,
          repository: yamlAgentRepo,
          registry: ConnectionRegistry(),
        );
        final yamlService = DefaultSettingsService(
          repository: repository,
          config: AppConfig(
            mode: RuntimeMode.development,
            dataDir: tempDir.path,
            agentsDir: yamlAgentsDir.path,
          ),
          executableValidator: executableValidator,
          agentRepository: yamlAgentRepo,
          agentDirectoryWatcher: yamlWatcher,
          harnessService: harnessService,
        );
        addTearDown(() async {
          await yamlService.dispose();
          await yamlWatcher.close();
        });

        final initial =
            (await yamlService.getSettings() as Success<AppSettings>).value;
        expect(initial.agentsDir, isNull);
        expect(initial.effectiveAgentsDir, yamlAgentsDir.path);
        expect(initial.defaultAgentsDir, yamlAgentsDir.path);

        await yamlService.updateSettings(
          UpdateSettingsRequest(agentsDir: customAgentsDir.path),
        );
        final reset = (await yamlService.updateSettings(
          const UpdateSettingsRequest(),
        ) as Success<AppSettings>).value;
        expect(reset.agentsDir, isNull);
        expect(reset.effectiveAgentsDir, yamlAgentsDir.path);
        expect(reset.defaultAgentsDir, yamlAgentsDir.path);
        expect(yamlAgentRepo.agentsDir, yamlAgentsDir.path);
      },
    );

    test(
      'applyPersistedSettings does not recreate deleted custom agentsDir and '
      'falls back to default',
      () async {
        final deletedCustom = Directory(p.join(tempDir.path, 'deleted-custom'))
          ..createSync();
        await service.updateSettings(
          UpdateSettingsRequest(agentsDir: deletedCustom.path),
        );
        deletedCustom.deleteSync(recursive: true);

        final freshAgentRepo = LocalAgentRepository(
          agentsDir: defaultAgentsDir.path,
        );
        final freshWatcher = AgentDirectoryWatcher(
          agentsDir: defaultAgentsDir.path,
          repository: freshAgentRepo,
          registry: ConnectionRegistry(),
        );
        final freshService = DefaultSettingsService(
          repository: repository,
          config: AppConfig(
            mode: RuntimeMode.development,
            dataDir: tempDir.path,
          ),
          executableValidator: executableValidator,
          agentRepository: freshAgentRepo,
          agentDirectoryWatcher: freshWatcher,
          harnessService: harnessService,
        );
        addTearDown(() async {
          await freshService.dispose();
          await freshWatcher.close();
        });

        await freshService.applyPersistedSettings();
        expect(deletedCustom.existsSync(), isFalse);
        expect(freshAgentRepo.agentsDir, defaultAgentsDir.path);
        expect(freshWatcher.agentsDir, defaultAgentsDir.path);
      },
    );

    test('AgentDirectoryWatcher.start(createDirectory: false) fails without '
        'creating missing custom folder', () async {
      final missingDir = Directory(p.join(tempDir.path, 'missing-custom'));
      final customWatcher = AgentDirectoryWatcher(
        agentsDir: missingDir.path,
        repository: agentRepository,
        registry: ConnectionRegistry(),
      );
      addTearDown(customWatcher.close);

      await expectLater(
        customWatcher.start(createDirectory: false),
        throwsA(isA<FileSystemException>()),
      );
      expect(missingDir.existsSync(), isFalse);
    });

    test('serializes concurrent updateSettings calls cleanly', () async {
      final results = await Future.wait([
        service.updateSettings(
          UpdateSettingsRequest(agentsDir: customAgentsDir.path),
        ),
        service.updateSettings(const UpdateSettingsRequest()),
      ]);

      expect(results, everyElement(isA<Success<AppSettings>>()));
      final finalSettings =
          (await service.getSettings() as Success<AppSettings>).value;
      expect(finalSettings.agentsDir, isNull);
    });

    test('updates harnessOverrides and triggers F3 re-detection only for '
        'changed harnesses', () async {
      final fakeClaude = p.join(tempDir.path, 'claude.exe');
      executableValidator.allowedPaths.add(fakeClaude);

      final statusEvents = <HarnessInfo>[];
      final sub = harnessService.statusUpdates.listen(statusEvents.add);
      addTearDown(sub.cancel);

      final res1 = await service.updateSettings(
        UpdateSettingsRequest(
          harnessOverrides: {HarnessId.claudeCode: fakeClaude},
        ),
      );
      expect(res1, isA<Success<AppSettings>>());
      await pumpEventQueue();
      expect(claudeDetector.lastOverride, fakeClaude);
      expect(claudeDetector.detectCalls, 1);
      expect(codexDetector.detectCalls, 0);
      expect(statusEvents.map((e) => e.id), [HarnessId.claudeCode]);

      // Clearing claude override triggers re-detection for claude only.
      statusEvents.clear();
      final res2 = await service.updateSettings(
        const UpdateSettingsRequest(
          harnessOverrides: {HarnessId.claudeCode: ''},
        ),
      );
      expect(res2, isA<Success<AppSettings>>());
      await pumpEventQueue();
      expect(claudeDetector.lastOverride, isNull);
      expect(claudeDetector.detectCalls, 2);
      expect(codexDetector.detectCalls, 0);
      expect(statusEvents.map((e) => e.id), [HarnessId.claudeCode]);
    });
  });

  group('ExecutableValidator', () {
    test(
      'WindowsExecutableValidator checks file existence and extension',
      () async {
        const validator = WindowsExecutableValidator();
        final dir = await Directory.systemTemp.createTemp('win_exec_val_');
        addTearDown(() => dir.delete(recursive: true));

        final exe = File(p.join(dir.path, 'tool.exe'))
          ..writeAsStringSync('bin');
        final txt = File(p.join(dir.path, 'notes.txt'))
          ..writeAsStringSync('text');

        expect(await validator.isExecutable(exe.path), isTrue);
        expect(await validator.isExecutable(txt.path), isFalse);
        expect(await validator.isExecutable(dir.path), isFalse);
        expect(
          await validator.isExecutable(p.join(dir.path, 'missing.exe')),
          isFalse,
        );
      },
    );
  });

  group('autoInstallSkills', () {
    test('defaults to true when settings table is empty', () async {
      final result = await service.getSettings();
      expect(result, isA<Success<AppSettings>>());
      expect((result as Success<AppSettings>).value.autoInstallSkills, isTrue);
    });

    test(
      'persists false, preserves on omitted update, and restores true',
      () async {
        final updates = <AppSettings>[];
        final sub = service.settingsUpdates.listen(updates.add);
        addTearDown(sub.cancel);

        final offResult = await service.updateSettings(
          const UpdateSettingsRequest(autoInstallSkills: false),
        );
        expect(
          (offResult as Success<AppSettings>).value.autoInstallSkills,
          isFalse,
        );
        final storedAfterOff =
            (await repository.getAll() as Success<Map<String, String>>).value;
        expect(
          storedAfterOff[DefaultSettingsService.autoInstallSkillsKey],
          'false',
        );
        expect(
          (await service.getSettings() as Success<AppSettings>)
              .value
              .autoInstallSkills,
          isFalse,
        );

        final omittedResult = await service.updateSettings(
          const UpdateSettingsRequest(),
        );
        expect(
          (omittedResult as Success<AppSettings>).value.autoInstallSkills,
          isFalse,
        );

        final onResult = await service.updateSettings(
          const UpdateSettingsRequest(autoInstallSkills: true),
        );
        expect(
          (onResult as Success<AppSettings>).value.autoInstallSkills,
          isTrue,
        );
        expect(updates.map((s) => s.autoInstallSkills), [false, false, true]);
      },
    );

    test('treats non-false stored values as true', () async {
      await repository.applyChanges(<String, String?>{
        DefaultSettingsService.autoInstallSkillsKey: 'maybe',
      });
      final result = await service.getSettings();
      expect((result as Success<AppSettings>).value.autoInstallSkills, isTrue);
    });
  });

  group('usageNotifications', () {
    test('defaults to true when settings table is empty', () async {
      final result = await service.getSettings();
      expect(result, isA<Success<AppSettings>>());
      expect((result as Success<AppSettings>).value.usageNotifications, isTrue);
    });

    test('persists false across restarts, preserves on omitted update, and '
        'restores true', () async {
      final updates = <AppSettings>[];
      final sub = service.settingsUpdates.listen(updates.add);
      addTearDown(sub.cancel);

      final offResult = await service.updateSettings(
        const UpdateSettingsRequest(usageNotifications: false),
      );
      expect(
        (offResult as Success<AppSettings>).value.usageNotifications,
        isFalse,
      );
      final storedAfterOff =
          (await repository.getAll() as Success<Map<String, String>>).value;
      expect(
        storedAfterOff[DefaultSettingsService.usageNotificationsKey],
        'false',
      );

      // Simulate restart: a new service over the same repository reads false.
      final restartedService = DefaultSettingsService(
        repository: repository,
        config: AppConfig(mode: RuntimeMode.development, dataDir: tempDir.path),
        executableValidator: executableValidator,
        agentRepository: agentRepository,
        agentDirectoryWatcher: agentWatcher,
        harnessService: harnessService,
      );
      addTearDown(restartedService.dispose);
      expect(
        (await restartedService.getSettings() as Success<AppSettings>)
            .value
            .usageNotifications,
        isFalse,
      );

      final omittedResult = await service.updateSettings(
        const UpdateSettingsRequest(),
      );
      expect(
        (omittedResult as Success<AppSettings>).value.usageNotifications,
        isFalse,
      );

      final onResult = await service.updateSettings(
        const UpdateSettingsRequest(usageNotifications: true),
      );
      expect(
        (onResult as Success<AppSettings>).value.usageNotifications,
        isTrue,
      );
      await pumpEventQueue();
      expect(updates.map((s) => s.usageNotifications), [false, false, true]);
    });

    test('treats non-false stored values as true', () async {
      await repository.applyChanges(<String, String?>{
        DefaultSettingsService.usageNotificationsKey: 'maybe',
      });
      final result = await service.getSettings();
      expect((result as Success<AppSettings>).value.usageNotifications, isTrue);
    });
  });

  group('run-activity notifications', () {
    final cases =
        <
          ({
            String name,
            String key,
            bool Function(AppSettings) read,
            UpdateSettingsRequest Function(bool) buildRequest,
          })
        >[
          (
            name: 'runSucceededNotifications',
            key: DefaultSettingsService.runSucceededNotificationsKey,
            read: (s) => s.runSucceededNotifications,
            buildRequest: (v) =>
                UpdateSettingsRequest(runSucceededNotifications: v),
          ),
          (
            name: 'runFailedNotifications',
            key: DefaultSettingsService.runFailedNotificationsKey,
            read: (s) => s.runFailedNotifications,
            buildRequest: (v) =>
                UpdateSettingsRequest(runFailedNotifications: v),
          ),
          (
            name: 'humanAskedNotifications',
            key: DefaultSettingsService.humanAskedNotificationsKey,
            read: (s) => s.humanAskedNotifications,
            buildRequest: (v) =>
                UpdateSettingsRequest(humanAskedNotifications: v),
          ),
          (
            name: 'permissionRequestedNotifications',
            key: DefaultSettingsService.permissionRequestedNotificationsKey,
            read: (s) => s.permissionRequestedNotifications,
            buildRequest: (v) =>
                UpdateSettingsRequest(permissionRequestedNotifications: v),
          ),
          (
            name: 'updateChecks',
            key: DefaultSettingsService.updateChecksKey,
            read: (s) => s.updateChecks,
            buildRequest: (v) => UpdateSettingsRequest(updateChecks: v),
          ),
        ];

    for (final c in cases) {
      group(c.name, () {
        test('defaults to true when settings table is empty', () async {
          final result = await service.getSettings();
          expect(c.read((result as Success<AppSettings>).value), isTrue);
        });

        test('persists false, preserves on omitted update, restores true, and '
            'emits updates', () async {
          final updates = <AppSettings>[];
          final sub = service.settingsUpdates.listen(updates.add);
          addTearDown(sub.cancel);

          final offResult = await service.updateSettings(c.buildRequest(false));
          expect(c.read((offResult as Success<AppSettings>).value), isFalse);
          final storedAfterOff =
              (await repository.getAll() as Success<Map<String, String>>).value;
          expect(storedAfterOff[c.key], 'false');

          final omittedResult = await service.updateSettings(
            const UpdateSettingsRequest(),
          );
          expect(
            c.read((omittedResult as Success<AppSettings>).value),
            isFalse,
          );

          final onResult = await service.updateSettings(c.buildRequest(true));
          expect(c.read((onResult as Success<AppSettings>).value), isTrue);
          await pumpEventQueue();
          expect(updates.map(c.read), [false, false, true]);
        });

        test('treats non-false stored values as true', () async {
          await repository.applyChanges(<String, String?>{c.key: 'maybe'});
          final result = await service.getSettings();
          expect(c.read((result as Success<AppSettings>).value), isTrue);
        });
      });
    }

    test('updating one field leaves the other three unchanged', () async {
      final result = await service.updateSettings(
        const UpdateSettingsRequest(runFailedNotifications: false),
      );
      final updated = (result as Success<AppSettings>).value;
      expect(updated.runSucceededNotifications, isTrue);
      expect(updated.runFailedNotifications, isFalse);
      expect(updated.humanAskedNotifications, isTrue);
      expect(updated.permissionRequestedNotifications, isTrue);
    });
  });
}

final class _FakeExecutableValidator implements ExecutableValidator {
  final Set<String> allowedPaths = {};

  @override
  Future<bool> isExecutable(String path) async => allowedPaths.contains(path);
}

final class _FakeDetector implements HarnessDetector {
  new(this.id);

  @override
  final HarnessId id;

  String? lastOverride;
  int detectCalls = 0;

  @override
  void setExecutableOverride(String? path) {
    lastOverride = path;
  }

  @override
  Future<String?> locateExecutable() async =>
      lastOverride ?? '/usr/bin/${id.wireName}';

  @override
  Future<HarnessInfo> detect() async {
    detectCalls++;
    return HarnessInfo(
      id: id,
      displayName: id.displayName,
      status: HarnessStatus.ready,
      executablePath: lastOverride ?? '/usr/bin/${id.wireName}',
      version: '1.0.0',
      checkedAt: DateTime.utc(2026, 11, 21),
    );
  }
}
