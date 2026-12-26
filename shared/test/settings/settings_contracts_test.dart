import 'dart:convert';

import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

JsonMap _overTheWire(JsonMap json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  group('AppSettings', () {
    test('round-trips through JSON with all fields', () {
      const settings = AppSettings(
        agentsDir: '/custom/agents',
        effectiveAgentsDir: '/custom/agents',
        defaultAgentsDir: '/data/agents',
        harnessOverrides: {
          HarnessId.claudeCode: '/opt/bin/claude',
          HarnessId.codex: r'C:\tools\codex.exe',
        },
      );

      final decoded = AppSettings.fromJson(_overTheWire(settings.toJson()));
      expect(decoded, settings);
    });

    test('defaults optional fields when omitted', () {
      final decoded = AppSettings.fromJson({
        'effectiveAgentsDir': '/data/agents',
        'defaultAgentsDir': '/data/agents',
      });

      expect(decoded.agentsDir, isNull);
      expect(decoded.harnessOverrides, isEmpty);
      expect(decoded.autoInstallSkills, isTrue);
      expect(decoded.usageNotifications, isTrue);
      expect(decoded.runSucceededNotifications, isTrue);
      expect(decoded.runFailedNotifications, isTrue);
      expect(decoded.humanAskedNotifications, isTrue);
      expect(decoded.permissionRequestedNotifications, isTrue);
      expect(decoded.updateChecks, isTrue);
    });

    test('round-trips updateChecks false', () {
      const settings = AppSettings(
        effectiveAgentsDir: '/data/agents',
        defaultAgentsDir: '/data/agents',
        updateChecks: false,
      );
      final decoded = AppSettings.fromJson(_overTheWire(settings.toJson()));
      expect(decoded.updateChecks, isFalse);
    });

    test('round-trips autoInstallSkills false', () {
      const settings = AppSettings(
        effectiveAgentsDir: '/data/agents',
        defaultAgentsDir: '/data/agents',
        autoInstallSkills: false,
      );
      final decoded = AppSettings.fromJson(_overTheWire(settings.toJson()));
      expect(decoded.autoInstallSkills, isFalse);
    });

    test('round-trips usageNotifications false', () {
      const settings = AppSettings(
        effectiveAgentsDir: '/data/agents',
        defaultAgentsDir: '/data/agents',
        usageNotifications: false,
      );
      final decoded = AppSettings.fromJson(_overTheWire(settings.toJson()));
      expect(decoded.usageNotifications, isFalse);
    });

    test('round-trips run-activity notification flags as false and mixed', () {
      const allFalse = AppSettings(
        effectiveAgentsDir: '/data/agents',
        defaultAgentsDir: '/data/agents',
        runSucceededNotifications: false,
        runFailedNotifications: false,
        humanAskedNotifications: false,
        permissionRequestedNotifications: false,
      );
      final decodedAllFalse = AppSettings.fromJson(
        _overTheWire(allFalse.toJson()),
      );
      expect(decodedAllFalse.runSucceededNotifications, isFalse);
      expect(decodedAllFalse.runFailedNotifications, isFalse);
      expect(decodedAllFalse.humanAskedNotifications, isFalse);
      expect(decodedAllFalse.permissionRequestedNotifications, isFalse);

      const mixed = AppSettings(
        effectiveAgentsDir: '/data/agents',
        defaultAgentsDir: '/data/agents',
        runFailedNotifications: false,
        permissionRequestedNotifications: false,
      );
      final decodedMixed = AppSettings.fromJson(_overTheWire(mixed.toJson()));
      expect(decodedMixed.runSucceededNotifications, isTrue);
      expect(decodedMixed.runFailedNotifications, isFalse);
      expect(decodedMixed.humanAskedNotifications, isTrue);
      expect(decodedMixed.permissionRequestedNotifications, isFalse);
    });

    test('throws FormatException on invalid shape', () {
      expect(
        () => AppSettings.fromJson({'effectiveAgentsDir': '/data/agents'}),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('UpdateSettingsRequest', () {
    test('round-trips through JSON with all fields', () {
      const request = UpdateSettingsRequest(
        agentsDir: '/custom/agents',
        harnessOverrides: {
          HarnessId.geminiCli: '/usr/local/bin/gemini',
          HarnessId.antigravity: '',
        },
      );

      final decoded = UpdateSettingsRequest.fromJson(
        _overTheWire(request.toJson()),
      );
      expect(decoded, request);
    });

    test('defaults harnessOverrides to empty map when omitted', () {
      final decoded = UpdateSettingsRequest.fromJson({});

      expect(decoded.agentsDir, isNull);
      expect(decoded.harnessOverrides, isEmpty);
      expect(decoded.autoInstallSkills, isNull);
      expect(decoded.usageNotifications, isNull);
      expect(decoded.runSucceededNotifications, isNull);
      expect(decoded.runFailedNotifications, isNull);
      expect(decoded.humanAskedNotifications, isNull);
      expect(decoded.permissionRequestedNotifications, isNull);
    });

    test('round-trips usageNotifications false', () {
      const request = UpdateSettingsRequest(usageNotifications: false);
      final decoded = UpdateSettingsRequest.fromJson(
        _overTheWire(request.toJson()),
      );
      expect(decoded.usageNotifications, isFalse);
    });

    test('round-trips run-activity notification flags as false', () {
      const request = UpdateSettingsRequest(
        runSucceededNotifications: false,
        runFailedNotifications: false,
        humanAskedNotifications: false,
        permissionRequestedNotifications: false,
      );
      final decoded = UpdateSettingsRequest.fromJson(
        _overTheWire(request.toJson()),
      );
      expect(decoded.runSucceededNotifications, isFalse);
      expect(decoded.runFailedNotifications, isFalse);
      expect(decoded.humanAskedNotifications, isFalse);
      expect(decoded.permissionRequestedNotifications, isFalse);
    });

    test('round-trips autoInstallSkills false', () {
      const settings = AppSettings(
        effectiveAgentsDir: '/data/agents',
        defaultAgentsDir: '/data/agents',
        autoInstallSkills: false,
      );
      final decoded = AppSettings.fromJson(_overTheWire(settings.toJson()));
      expect(decoded.autoInstallSkills, isFalse);
    });
  });

  group('SettingsUpdatedPayload & WsMessageType', () {
    test('uses wire name settings.updated', () {
      expect(WsMessageType.settingsUpdated, 'settings.updated');
    });

    test('round-trips SettingsUpdatedPayload through JSON', () {
      const payload = SettingsUpdatedPayload(
        settings: AppSettings(
          effectiveAgentsDir: '/data/agents',
          defaultAgentsDir: '/data/agents',
          harnessOverrides: {HarnessId.codex: '/usr/local/bin/codex'},
        ),
      );

      final decoded = SettingsUpdatedPayload.fromJson(
        _overTheWire(payload.toJson()),
      );
      expect(decoded, payload);
    });
  });
}
