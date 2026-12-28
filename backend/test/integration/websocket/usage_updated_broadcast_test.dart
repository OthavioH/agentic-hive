import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/executable_locator.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_probe.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/usage_limit_announcement_repository.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/usage_snapshot_repository.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/usage_threshold_detector.dart';
import 'package:agentic_hive_backend/src/domain/settings/settings_service.dart';
import 'package:agentic_hive_backend/src/ws/connection_registry.dart';
import 'package:agentic_hive_backend/src/ws/ws_gateway.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:test/test.dart';

import 'support/ws_harness.dart';

void main() {
  late Directory dir;
  late HttpServer httpServer;
  late ConnectionRegistry registry;
  late HarnessUsageService usageService;
  late _FakeHarnessService harnessService;
  late _FakeSettingsService settingsService;
  late UsageThresholdDetector detector;
  late Completer<Result<List<UsageLimitGroup>>> claudeGate;
  late WsGateway gateway;
  late String socketPath;
  final clients = <WsTestClient>[];

  setUp(() async {
    dir = await createShortTempDir();
    socketPath = p.join(dir.path, 'gw-usage-updated.sock');
    registry = ConnectionRegistry();
    final now = DateTime.utc(2026, 12, 9, 12);
    harnessService = _FakeHarnessService([
      HarnessInfo(
        id: HarnessId.claudeCode,
        displayName: 'Claude Code',
        status: HarnessStatus.ready,
        checkedAt: now,
      ),
      HarnessInfo(
        id: HarnessId.codex,
        displayName: 'Codex',
        status: HarnessStatus.ready,
        checkedAt: now,
      ),
    ]);
    settingsService = _FakeSettingsService();
    detector = UsageThresholdDetector(
      repository: _InMemoryAnnouncementRepository(),
      now: () => now,
    );
    claudeGate = Completer<Result<List<UsageLimitGroup>>>();
    usageService = HarnessUsageService(
      harnessService: harnessService,
      settingsService: settingsService,
      probes: HarnessUsageProbeRegistry([
        _FakeProbe(HarnessId.claudeCode, onProbe: () => claudeGate.future),
        _FakeProbe(
          HarnessId.codex,
          onProbe: () async => const Success([
            UsageLimitGroup(
              windows: [
                UsageLimitWindow(
                  id: '5h',
                  durationMinutes: 300,
                  usedFraction: 0.3,
                ),
              ],
            ),
          ]),
        ),
      ]),
      thresholdDetector: detector,
      snapshots: _InMemorySnapshotRepository(),
      now: () => now,
    );
    gateway = WsGateway(
      registry: registry,
      pingInterval: const Duration(seconds: 20),
      serverVersion: 'test',
      usageUpdates: usageService.updates,
    );
    httpServer = await shelf_io.serve(
      gateway.handler,
      InternetAddress(socketPath, type: InternetAddressType.unix),
      0,
    );
  });

  tearDown(() async {
    for (final client in clients) {
      await client.close();
    }
    clients.clear();
    await gateway.close();
    await usageService.dispose();
    await detector.dispose();
    await harnessService.dispose();
    await settingsService.dispose();
    await httpServer.close(force: true);
    if (dir.existsSync()) {
      await dir.delete(recursive: true);
    }
  });

  test(
    'broadcasts progressive usage.updated frames and stops on close',
    () async {
      final c1 = await WsTestClient.connect(socketPath);
      final c2 = await WsTestClient.connect(socketPath);
      clients
        ..add(c1)
        ..add(c2);

      await c1.next(); // server.hello
      await c2.next(); // server.hello

      await usageService.read();

      // Start frame(s) have anyRefreshing: true, then fast codex frame arrives.
      final c1Frames = <HarnessUsageReport>[];
      final c2Frames = <HarnessUsageReport>[];
      for (var i = 0; i < 3; i++) {
        final f1 = await c1.next();
        final f2 = await c2.next();
        expect(f1.type, WsMessageType.usageUpdated);
        expect(f2.type, WsMessageType.usageUpdated);
        c1Frames.add(HarnessUsageReport.fromJson(f1.payload));
        c2Frames.add(HarnessUsageReport.fromJson(f2.payload));
      }
      expect(c1Frames.first.anyRefreshing, isTrue);
      expect(
        c1Frames.any(
          (r) =>
              r.harnesses.length == 1 &&
              r.harnesses.single.harnessId == HarnessId.codex &&
              r.anyRefreshing,
        ),
        isTrue,
      );
      expect(c2Frames, c1Frames);

      // Complete claude -> final frame has both harnesses and
      // anyRefreshing: false.
      claudeGate.complete(
        const Success([
          UsageLimitGroup(
            windows: [
              UsageLimitWindow(
                id: '5h',
                durationMinutes: 300,
                usedFraction: 0.5,
              ),
            ],
          ),
        ]),
      );
      final last1 = HarnessUsageReport.fromJson((await c1.next()).payload);
      final last2 = HarnessUsageReport.fromJson((await c2.next()).payload);
      expect(last1.harnesses, hasLength(2));
      expect(last1.anyRefreshing, isFalse);
      expect(last2, last1);

      await gateway.close();
      await usageService.refreshHarness(HarnessId.codex);
      await expectLater(
        c1.next().timeout(const Duration(milliseconds: 50)),
        throwsA(isA<TimeoutException>()),
      );
    },
  );
}

final class _FakeProbe extends HarnessUsageProbe {
  new(this.harnessId, {required this.onProbe})
    : super(executableLocator: _NoopLocator());

  @override
  final HarnessId harnessId;

  final Future<Result<List<UsageLimitGroup>>> Function() onProbe;

  @override
  String get executableName => harnessId.wireName;

  @override
  Future<Result<List<UsageLimitGroup>>> probe({
    String? executableOverride,
    String? executablePath,
  }) => onProbe();

  @override
  Future<Result<List<UsageLimitGroup>>> probeExecutable(
    String executable,
  ) async => const Success([]);
}

final class _NoopLocator implements ExecutableLocator {
  @override
  Future<String?> locate(String executableName) async => null;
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
