import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  group('ExecutionSettings', () {
    test('every field is optional so an absent key means "inherit"', () {
      final settings = ExecutionSettings.fromJson(const {});

      expect(settings.defaultIsolationMode, isNull);
      expect(settings.ignorePatterns, isNull);
      expect(settings.defaultShell, isNull);
      expect(settings.fullPermissions, isNull);
      expect(settings.removeTemporaryWorktreesOnFinish, isNull);
      expect(settings.isEmpty, isTrue);
    });

    test('round-trips removeTemporaryWorktreesOnFinish true, false, null', () {
      for (final value in <bool?>[true, false, null]) {
        final settings = ExecutionSettings(
          removeTemporaryWorktreesOnFinish: value,
        );

        expect(
          ExecutionSettings.fromJson(settings.toJson())
              .removeTemporaryWorktreesOnFinish,
          value,
        );
        expect(settings.isEmpty, value == null);
      }
    });

    test('round-trips fullPermissions on, off and inherit', () {
      for (final value in <bool?>[true, false, null]) {
        final settings = ExecutionSettings(fullPermissions: value);

        expect(
          ExecutionSettings.fromJson(settings.toJson()).fullPermissions,
          value,
        );
        expect(settings.isEmpty, value == null);
      }
    });

    test('round-trips through JSON', () {
      const settings = ExecutionSettings(
        defaultIsolationMode: WorkspaceIsolationMode.direct,
        ignorePatterns: ['build/', '*.log'],
        defaultShell: '/bin/zsh',
      );

      final json = settings.toJson();

      expect(json['defaultIsolationMode'], 'direct');
      expect(ExecutionSettings.fromJson(json), settings);
      expect(settings.isEmpty, isFalse);
    });

    test('throws FormatException on an unknown isolation mode', () {
      expect(
        () => ExecutionSettings.fromJson(const {
          'defaultIsolationMode': 'sideways',
        }),
        throwsFormatException,
      );
    });

    test('exposes the only keys a workspace may override', () {
      expect(ExecutionSettings.overridableKeys, {
        'defaultIsolationMode',
        'ignorePatterns',
        'defaultShell',
        'fullPermissions',
      });
    });
  });

  group('EffectiveExecutionSettings', () {
    test('round-trips through JSON', () {
      const effective = EffectiveExecutionSettings(
        defaultIsolationMode: WorkspaceIsolationMode.worktree,
        ignorePatterns: ['node_modules/'],
        defaultShell: 'cmd.exe',
      );

      expect(
        EffectiveExecutionSettings.fromJson(effective.toJson()),
        effective,
      );
    });
  });

  group('full permissions defaults', () {
    test('settings stored without the key read as off', () {
      final effective = EffectiveExecutionSettings.fromJson(const {
        'defaultIsolationMode': 'worktree',
        'ignorePatterns': <String>[],
        'defaultShell': 'sh',
      });

      expect(effective.fullPermissions, isFalse);
      expect(effective.removeTemporaryWorktreesOnFinish, isFalse);
    });

    test('a run stored without the key reads as off', () {
      final json = Run(
        id: 'r1',
        workflowId: 'wf',
        workflowName: 'Flow',
        workflowDefinition: Workflow(
          id: 'wf',
          name: 'Flow',
          entryNodeId: 'n1',
          nodes: const [],
          edges: const [],
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
        workspaceRoot: '.',
        status: RunStatus.running,
        startedAt: DateTime.utc(2026),
        fullPermissions: true,
      ).toJson();
      expect(json['fullPermissions'], isTrue);

      json.remove('fullPermissions');

      expect(Run.fromJson(json).fullPermissions, isFalse);
    });
  });

  group('WorkspaceSettingsResponse', () {
    test('round-trips through JSON', () {
      const response = WorkspaceSettingsResponse(
        overrides: ExecutionSettings(defaultShell: 'pwsh'),
        global: EffectiveExecutionSettings(
          defaultIsolationMode: WorkspaceIsolationMode.worktree,
          ignorePatterns: [],
          defaultShell: 'cmd.exe',
        ),
        effective: EffectiveExecutionSettings(
          defaultIsolationMode: WorkspaceIsolationMode.worktree,
          ignorePatterns: [],
          defaultShell: 'pwsh',
        ),
      );

      expect(WorkspaceSettingsResponse.fromJson(response.toJson()), response);
    });
  });
}
