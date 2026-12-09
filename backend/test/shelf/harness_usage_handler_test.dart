import 'dart:async';

import 'package:agentic_hive_backend/src/api/harnesses/harness_usage_handler.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/executable_locator.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_probe.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/usage_limit_announcement_repository.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/usage_threshold_detector.dart';
import 'package:agentic_hive_backend/src/domain/settings/settings_service.dart';
import 'package:agentic_hive_backend/src/http/api_handler.dart';
import 'package:agentic_hive_backend/src/http/handlers/shutdown_handler.dart';
import 'package:agentic_hive_backend/src/http/handlers/status_handler.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  test(
    'GET /api/v1/harnesses/usage returns report and respects ?refresh=true',
    () async {
      final now = DateTime.utc(2026, 12, 3, 12);
      final harnessService = _FakeHarnessService(
        HarnessInfo(
          id: HarnessId.antigravity,
          displayName: 'Antigravity',
          status: HarnessStatus.ready,
          checkedAt: now,
        ),
      );
      final settingsService = _FakeSettingsService();
      addTearDown(() async {
        await harnessService.dispose();
        await settingsService.dispose();
      });

      final probe = _FakeProbe(HarnessId.antigravity);
      final detector = UsageThresholdDetector(
        repository: _InMemoryAnnouncementRepository(),
      );
      addTearDown(detector.dispose);
      final service = HarnessUsageService(
        harnessService: harnessService,
        settingsService: settingsService,
        probes: HarnessUsageProbeRegistry([probe]),
        thresholdDetector: detector,
        now: () => now,
      );
      addTearDown(service.dispose);

      final handler = buildApiHandler(
        statusHandler: StatusHandler(
          databaseHealthCheck: FakeDatabaseHealthCheck(
            const DatabaseStatus(ok: true, schemaVersion: 7),
          ),
          version: '0.0.0',
          dataDir: '/tmp',
          startedAt: now,
        ),
        shutdownHandler: ShutdownHandler(onShutdown: () async {}),
        webSocketHandler: (_) => Response.notFound('no ws'),
        harnessUsageHandler: HarnessUsageHandler(service: service),
      );

      final firstRes = await handler(buildRequest('/api/v1/harnesses/usage'));
      expect(firstRes.statusCode, 200);
      final firstReport = HarnessUsageReport.fromJson(await readJson(firstRes));
      expect(firstReport.harnesses, hasLength(1));
      expect(firstReport.harnesses.single.harnessId, HarnessId.antigravity);
      expect(probe.calls, 1);

      // Warm cache: second GET without refresh does not re-probe.
      final secondRes = await handler(buildRequest('/api/v1/harnesses/usage'));
      expect(secondRes.statusCode, 200);
      expect(probe.calls, 1);

      // ?refresh=true bypasses cache and probes again.
      final refreshRes = await handler(
        buildRequest('/api/v1/harnesses/usage?refresh=true'),
      );
      expect(refreshRes.statusCode, 200);
      expect(probe.calls, 2);
    },
  );
}

final class _FakeProbe extends CommandUsageProbe {
  new(this.harnessId)
    : super(executableLocator: _NoopLocator(), processRunner: _NoopRunner());

  @override
  final HarnessId harnessId;

  int calls = 0;

  @override
  String get executableName => harnessId.wireName;

  @override
  List<String> get arguments => const [];

  @override
  Result<List<UsageLimitGroup>> parse(String stdout) => const Success([]);

  @override
  Future<Result<List<UsageLimitGroup>>> probe({
    String? executableOverride,
    String? executablePath,
  }) async {
    calls++;
    return const Success([
      UsageLimitGroup(
        name: 'Gemini Models',
        windows: [
          UsageLimitWindow(
            id: 'gemini-5h',
            durationMinutes: 300,
            usedFraction: 0.1,
          ),
        ],
      ),
    ]);
  }
}

final class _NoopLocator implements ExecutableLocator {
  @override
  Future<String?> locate(String executableName) async => null;
}

final class _NoopRunner implements ProcessRunner {
  @override
  Future<ProcessRunResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
    String? workingDirectory,
    Map<String, String>? environment,
  }) async => const ProcessRunResult(exitCode: 0, stdout: '', stderr: '');
}

final class _FakeSettingsService implements SettingsService {
  final StreamController<AppSettings> _controller =
      StreamController<AppSettings>.broadcast();

  @override
  Stream<AppSettings> get settingsUpdates => _controller.stream;

  @override
  Future<Result<AppSettings>> getSettings() async => const Success(
    AppSettings(effectiveAgentsDir: '/agents', defaultAgentsDir: '/agents'),
  );

  @override
  Future<Result<AppSettings>> applyPersistedSettings() => getSettings();

  @override
  Future<Result<AppSettings>> updateSettings(UpdateSettingsRequest request) =>
      getSettings();

  @override
  Future<void> dispose() => _controller.close();
}

final class _InMemoryAnnouncementRepository
    implements UsageLimitAnnouncementRepository {
  @override
  Future<Result<bool>> recordIfHigher({
    required HarnessId harnessId,
    required String windowId,
    required String cycleKey,
    required int threshold,
    DateTime? resetsAt,
  }) async => const Success(false);

  @override
  Future<Result<void>> pruneResetBefore(DateTime now) async =>
      const Success<void>(null);
}

final class _FakeHarnessService implements HarnessService {
  new(this._info);

  final HarnessInfo _info;
  final StreamController<HarnessInfo> _detections =
      StreamController<HarnessInfo>.broadcast();
  final StreamController<HarnessInfo> _statusUpdates =
      StreamController<HarnessInfo>.broadcast();

  @override
  Stream<HarnessInfo> get detections => _detections.stream;

  @override
  Stream<HarnessInfo> get statusUpdates => _statusUpdates.stream;

  @override
  HarnessInfo? cachedInfo(HarnessId id) => id == _info.id ? _info : null;

  @override
  Future<Result<List<HarnessInfo>>> listHarnesses() async => Success([_info]);

  @override
  Future<Result<List<HarnessInfo>>> refreshAll() => listHarnesses();

  @override
  Future<Result<HarnessInfo>> refreshOne(HarnessId id) async => Success(_info);

  @override
  Future<Result<HarnessInfo>> installSkill(
    HarnessId id, {
    bool overwriteModified = false,
  }) async => Success(_info);

  @override
  Future<Result<HarnessInfo>> removeSkill(HarnessId id) async => Success(_info);

  @override
  Future<Result<HarnessInfo>> installMcp(HarnessId id) async => Success(_info);

  @override
  Future<void> applyExecutableOverrides(
    Map<HarnessId, String> overrides, {
    bool triggerRefresh = true,
  }) async {}

  @override
  void reportAuthError(HarnessId id, {String? message}) {}

  @override
  void reportOutdated(HarnessId id, {String? message}) {}

  @override
  Future<void> dispose() async {
    await _detections.close();
    await _statusUpdates.close();
  }
}
