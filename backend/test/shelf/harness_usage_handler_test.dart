import 'dart:async';

import 'package:agentic_hive_backend/src/api/harnesses/harness_usage_handler.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/executable_locator.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_probe.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/usage_limit_announcement_repository.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/usage_snapshot_repository.dart';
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
  Handler buildHandler(HarnessUsageService service, DateTime now) =>
      buildApiHandler(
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

  test('GET /api/v1/harnesses/usage returns 200 immediately while probe is pending and respects ?refresh=true', () async {
    final now = DateTime.utc(2026, 12, 3, 12);
    final harnessService = _FakeHarnessService([
      HarnessInfo(
        id: HarnessId.antigravity,
        displayName: 'Antigravity',
        status: HarnessStatus.ready,
        checkedAt: now,
      ),
    ]);
    final settingsService = _FakeSettingsService();
    addTearDown(() async {
      await harnessService.dispose();
      await settingsService.dispose();
    });

    final gate = Completer<Result<List<UsageLimitGroup>>>();
    var useGate = true;
    final probe = _FakeProbe(
      HarnessId.antigravity,
      onProbe: () => useGate ? gate.future : null,
    );
    final detector = UsageThresholdDetector(
      repository: _InMemoryAnnouncementRepository(),
    );
    addTearDown(detector.dispose);
    final service = HarnessUsageService(
      harnessService: harnessService,
      settingsService: settingsService,
      probes: HarnessUsageProbeRegistry([probe]),
      thresholdDetector: detector,
      snapshots: _InMemorySnapshotRepository(),
      now: () => now,
    );
    addTearDown(service.dispose);
    final handler = buildHandler(service, now);

    // Returns 200 before the probe completer finishes.
    final firstRes = await handler(buildRequest('/api/v1/harnesses/usage'));
    expect(firstRes.statusCode, 200);
    final firstReport = HarnessUsageReport.fromJson(await readJson(firstRes));
    expect(firstReport.anyRefreshing, isTrue);
    expect(firstReport.harnesses, isEmpty);
    expect(probe.calls, 1);

    gate.complete(
      const Success([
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
      ]),
    );
    await pumpEventQueue();

    // Warm cache: second GET without refresh does not re-probe.
    useGate = false;
    final secondRes = await handler(buildRequest('/api/v1/harnesses/usage'));
    expect(secondRes.statusCode, 200);
    final secondReport = HarnessUsageReport.fromJson(await readJson(secondRes));
    expect(secondReport.harnesses, hasLength(1));
    expect(secondReport.harnesses.single.harnessId, HarnessId.antigravity);
    expect(probe.calls, 1);

    // ?refresh=true bypasses cache and probes again.
    final refreshRes = await handler(
      buildRequest('/api/v1/harnesses/usage?refresh=true'),
    );
    expect(refreshRes.statusCode, 200);
    await pumpEventQueue();
    expect(probe.calls, 2);
  });

  test(
    'POST /api/v1/harnesses/<id>/usage/refresh handles 200, 404, and 409',
    () async {
      final now = DateTime.utc(2026, 12, 3, 12);
      final harnessService = _FakeHarnessService([
        HarnessInfo(
          id: HarnessId.codex,
          displayName: 'Codex',
          status: HarnessStatus.ready,
          checkedAt: now,
        ),
        HarnessInfo(
          id: HarnessId.claudeCode,
          displayName: 'Claude Code',
          status: HarnessStatus.notInstalled,
          checkedAt: now,
        ),
        HarnessInfo(
          id: HarnessId.geminiCli,
          displayName: 'Gemini CLI',
          status: HarnessStatus.ready,
          checkedAt: now,
        ),
      ]);
      final settingsService = _FakeSettingsService();
      addTearDown(() async {
        await harnessService.dispose();
        await settingsService.dispose();
      });

      final codexProbe = _FakeProbe(HarnessId.codex);
      final claudeProbe = _FakeProbe(HarnessId.claudeCode);
      final detector = UsageThresholdDetector(
        repository: _InMemoryAnnouncementRepository(),
      );
      addTearDown(detector.dispose);
      final service = HarnessUsageService(
        harnessService: harnessService,
        settingsService: settingsService,
        probes: HarnessUsageProbeRegistry([codexProbe, claudeProbe]),
        thresholdDetector: detector,
        snapshots: _InMemorySnapshotRepository(),
        now: () => now,
      );
      addTearDown(service.dispose);
      final handler = buildHandler(service, now);

      final okRes = await handler(
        buildRequest('/api/v1/harnesses/codex/usage/refresh', method: 'POST'),
      );
      expect(okRes.statusCode, 200);
      final report = HarnessUsageReport.fromJson(await readJson(okRes));
      expect(report.anyRefreshing, isTrue);
      await pumpEventQueue();
      expect(codexProbe.calls, 1);

      final unknownRes = await handler(
        buildRequest('/api/v1/harnesses/nope/usage/refresh', method: 'POST'),
      );
      expect(unknownRes.statusCode, 404);

      final notReadyRes = await handler(
        buildRequest(
          '/api/v1/harnesses/claude_code/usage/refresh',
          method: 'POST',
        ),
      );
      expect(notReadyRes.statusCode, 409);

      final unsupportedRes = await handler(
        buildRequest(
          '/api/v1/harnesses/gemini_cli/usage/refresh',
          method: 'POST',
        ),
      );
      expect(unsupportedRes.statusCode, 409);
    },
  );
}

final class _FakeProbe extends CommandUsageProbe {
  new(this.harnessId, {this.onProbe})
    : super(executableLocator: _NoopLocator(), processRunner: _NoopRunner());

  @override
  final HarnessId harnessId;

  final Future<Result<List<UsageLimitGroup>>>? Function()? onProbe;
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
    final pending = onProbe?.call();
    if (pending != null) return await pending;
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

final class _InMemorySnapshotRepository implements UsageSnapshotRepository {
  @override
  Future<Result<List<HarnessUsage>>> loadAll() async => const Success([]);

  @override
  Future<Result<void>> save(HarnessUsage usage) async =>
      const Success<void>(null);

  @override
  Future<Result<void>> delete(HarnessId harnessId) async =>
      const Success<void>(null);
}

final class _FakeHarnessService implements HarnessService {
  new(List<HarnessInfo> infos)
    : _infos = {for (final info in infos) info.id: info};

  final Map<HarnessId, HarnessInfo> _infos;
  final StreamController<HarnessInfo> _detections =
      StreamController<HarnessInfo>.broadcast();
  final StreamController<HarnessInfo> _statusUpdates =
      StreamController<HarnessInfo>.broadcast();

  @override
  Stream<HarnessInfo> get detections => _detections.stream;

  @override
  Stream<HarnessInfo> get statusUpdates => _statusUpdates.stream;

  @override
  HarnessInfo? cachedInfo(HarnessId id) => _infos[id];

  @override
  Future<Result<List<HarnessInfo>>> listHarnesses() async =>
      Success(_infos.values.toList());

  @override
  Future<Result<List<HarnessInfo>>> refreshAll() => listHarnesses();

  @override
  Future<Result<HarnessInfo>> refreshOne(HarnessId id) async =>
      Success(_infos[id]!);

  @override
  Future<Result<HarnessInfo>> installSkill(
    HarnessId id, {
    bool overwriteModified = false,
  }) async => Success(_infos[id]!);

  @override
  Future<Result<HarnessInfo>> removeSkill(HarnessId id) async =>
      Success(_infos[id]!);

  @override
  Future<Result<HarnessInfo>> installMcp(HarnessId id) async =>
      Success(_infos[id]!);

  @override
  Future<Result<HarnessMcpConfigListResponse>> listMcpServers(HarnessId id) =>
      throw UnimplementedError();

  @override
  Future<Result<HarnessMcpConfigListResponse>> addMcpServer(
    HarnessId id,
    SaveMcpServerRequest request,
  ) => throw UnimplementedError();

  @override
  Future<Result<HarnessMcpConfigListResponse>> updateMcpServer(
    HarnessId id,
    String serverName,
    SaveMcpServerRequest request,
  ) => throw UnimplementedError();

  @override
  Future<Result<HarnessMcpConfigListResponse>> removeMcpServer(
    HarnessId id,
    String serverName,
  ) => throw UnimplementedError();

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
