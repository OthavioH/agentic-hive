import 'dart:async';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/executable_locator.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_probe.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_backend/src/domain/settings/settings_service.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

void main() {
  late _FakeHarnessService harnessService;
  late _FakeSettingsService settingsService;
  late DateTime currentTime;

  setUp(() {
    harnessService = _FakeHarnessService();
    settingsService = _FakeSettingsService();
    currentTime = DateTime.utc(2026, 12, 3, 12);
  });

  tearDown(() async {
    await harnessService.dispose();
    await settingsService.dispose();
  });

  HarnessInfo readyInfo(HarnessId id) => HarnessInfo(
    id: id,
    displayName: id.displayName,
    status: HarnessStatus.ready,
    checkedAt: currentTime,
  );

  group('HarnessUsageService', () {
    test('caches results for TTL and re-probes when stale', () async {
      harnessService.setInfo(readyInfo(HarnessId.antigravity));
      final probe = _FakeProbe(HarnessId.antigravity);
      final service = HarnessUsageService(
        harnessService: harnessService,
        settingsService: settingsService,
        probes: HarnessUsageProbeRegistry([probe]),
        now: () => currentTime,
      );

      final first = await service.read();
      expect(first, isA<Success<HarnessUsageReport>>());
      expect(probe.calls, 1);

      // Still fresh within 5 minutes.
      currentTime = currentTime.add(const Duration(minutes: 4, seconds: 59));
      await service.read();
      expect(probe.calls, 1);

      // Stale at now + 5 minutes.
      currentTime = currentTime.add(const Duration(seconds: 1));
      await service.read();
      expect(probe.calls, 2);
    });

    test('deduplicates concurrent calls with single-flight', () async {
      harnessService.setInfo(readyInfo(HarnessId.antigravity));
      final completer = Completer<Result<List<UsageLimitGroup>>>();
      final probe = _FakeProbe(
        HarnessId.antigravity,
        onProbe: () => completer.future,
      );
      final service = HarnessUsageService(
        harnessService: harnessService,
        settingsService: settingsService,
        probes: HarnessUsageProbeRegistry([probe]),
        now: () => currentTime,
      );

      final f1 = service.read();
      final f2 = service.read();
      await Future<void>.delayed(Duration.zero);
      expect(probe.calls, 1);

      completer.complete(const Success([]));
      final results = await Future.wait([f1, f2]);
      expect(results[0], isA<Success<HarnessUsageReport>>());
      expect(results[1], isA<Success<HarnessUsageReport>>());
      expect(
        (results[0] as Success<HarnessUsageReport>).value,
        (results[1] as Success<HarnessUsageReport>).value,
      );

      // Subsequent read uses the populated cache.
      await service.read();
      expect(probe.calls, 1);
    });

    test(
      'refresh: true ignores cache and probes eligible harnesses in parallel',
      () async {
        harnessService
          ..setInfo(readyInfo(HarnessId.antigravity))
          ..setInfo(readyInfo(HarnessId.codex));

        final c1 = Completer<Result<List<UsageLimitGroup>>>();
        final c2 = Completer<Result<List<UsageLimitGroup>>>();
        final p1 = _FakeProbe(HarnessId.antigravity, onProbe: () => c1.future);
        final p2 = _FakeProbe(HarnessId.codex, onProbe: () => c2.future);

        final service = HarnessUsageService(
          harnessService: harnessService,
          settingsService: settingsService,
          probes: HarnessUsageProbeRegistry([p1, p2]),
          now: () => currentTime,
        );

        // Warm cache first.
        c1.complete(const Success([]));
        c2.complete(const Success([]));
        await service.read();
        expect(p1.calls, 1);
        expect(p2.calls, 1);

        // Now refresh: true with new pending completers.
        final r1 = Completer<Result<List<UsageLimitGroup>>>();
        final r2 = Completer<Result<List<UsageLimitGroup>>>();
        p1.onProbe = () => r1.future;
        p2.onProbe = () => r2.future;

        final refreshFuture = service.read(refresh: true);
        await Future<void>.delayed(Duration.zero);

        // Both probes started before either completer finishes.
        expect(p1.calls, 2);
        expect(p2.calls, 2);

        r1.complete(const Success([]));
        r2.complete(const Success([]));
        final report = await refreshFuture;
        expect(report, isA<Success<HarnessUsageReport>>());
        expect(
          (report as Success<HarnessUsageReport>).value.harnesses
              .map((h) => h.harnessId)
              .toList(),
          [HarnessId.antigravity, HarnessId.codex],
        );
      },
    );

    test('leaves out failed and throwing probes and logs a warning', () async {
      final prevLevel = Logger.root.level;
      Logger.root.level = Level.ALL;
      final records = <LogRecord>[];
      final sub = Logger.root.onRecord.listen(records.add);
      addTearDown(() async {
        await sub.cancel();
        Logger.root.level = prevLevel;
      });

      harnessService
        ..setInfo(readyInfo(HarnessId.antigravity))
        ..setInfo(readyInfo(HarnessId.codex));

      final failingProbe = _FakeProbe(
        HarnessId.antigravity,
        onProbe: () async =>
            const FailureResult(HarnessUsageProbeFailure('boom')),
      );
      final throwingProbe = _FakeProbe(
        HarnessId.codex,
        onProbe: () async => throw StateError('unexpected'),
      );

      final service = HarnessUsageService(
        harnessService: harnessService,
        settingsService: settingsService,
        probes: HarnessUsageProbeRegistry([failingProbe, throwingProbe]),
        now: () => currentTime,
      );

      final result = await service.read();
      expect(result, isA<Success<HarnessUsageReport>>());
      expect((result as Success<HarnessUsageReport>).value.harnesses, isEmpty);

      // Failed probe is cached for TTL so it is not re-spawned.
      await service.read();
      expect(failingProbe.calls, 1);

      final warningLogs = records.where((r) => r.level == Level.WARNING);
      expect(
        warningLogs.any(
          (r) =>
              r.message == 'harness_usage.probe_failed' &&
              r.object is LogEvent &&
              (r.object! as LogEvent).fields['harnessId'] == 'antigravity',
        ),
        isTrue,
      );
    });

    test('never probes non-ready harnesses', () async {
      for (final status in [
        HarnessStatus.notInstalled,
        HarnessStatus.authError,
        HarnessStatus.unavailable,
        HarnessStatus.outdated,
      ]) {
        harnessService = _FakeHarnessService()
          ..setInfo(
            HarnessInfo(
              id: HarnessId.antigravity,
              displayName: 'Antigravity',
              status: status,
              checkedAt: currentTime,
            ),
          );
        final probe = _FakeProbe(HarnessId.antigravity);
        final service = HarnessUsageService(
          harnessService: harnessService,
          settingsService: settingsService,
          probes: HarnessUsageProbeRegistry([probe]),
          now: () => currentTime,
        );

        final result = await service.read();
        expect(
          (result as Success<HarnessUsageReport>).value.harnesses,
          isEmpty,
        );
        expect(probe.calls, 0);
        await harnessService.dispose();
      }
    });

    test('excludes ready harnesses with no registered probe', () async {
      harnessService.setInfo(readyInfo(HarnessId.geminiCli));
      final probe = _FakeProbe(HarnessId.antigravity);
      final service = HarnessUsageService(
        harnessService: harnessService,
        settingsService: settingsService,
        probes: HarnessUsageProbeRegistry([probe]),
        now: () => currentTime,
      );

      final result = await service.read();
      expect((result as Success<HarnessUsageReport>).value.harnesses, isEmpty);
      expect(probe.calls, 0);
    });

    test('forwards harnessOverrides from settings to probe', () async {
      harnessService.setInfo(readyInfo(HarnessId.antigravity));
      settingsService.overrides = {HarnessId.antigravity: r'C:\custom\agy.exe'};
      final probe = _FakeProbe(HarnessId.antigravity);
      final service = HarnessUsageService(
        harnessService: harnessService,
        settingsService: settingsService,
        probes: HarnessUsageProbeRegistry([probe]),
        now: () => currentTime,
      );

      await service.read();
      expect(probe.lastOverride, r'C:\custom\agy.exe');
    });

    test('propagates listHarnesses failure', () async {
      harnessService.listFailure = const PersistenceFailure('db error');
      final service = HarnessUsageService(
        harnessService: harnessService,
        settingsService: settingsService,
        probes: HarnessUsageProbeRegistry([]),
        now: () => currentTime,
      );

      final result = await service.read();
      expect(result, isA<FailureResult<HarnessUsageReport>>());
    });
  });
}

final class _FakeProbe extends HarnessUsageProbe {
  new(this.harnessId, {this.onProbe})
    : super(executableLocator: _NoopLocator(), processRunner: _NoopRunner());

  @override
  final HarnessId harnessId;

  Future<Result<List<UsageLimitGroup>>> Function()? onProbe;
  int calls = 0;
  String? lastOverride;

  @override
  String get executableName => harnessId.wireName;

  @override
  List<String> get arguments => const [];

  @override
  Result<List<UsageLimitGroup>> parse(String stdout) => const Success([]);

  @override
  Future<Result<List<UsageLimitGroup>>> probe({
    String? executableOverride,
  }) async {
    calls++;
    lastOverride = executableOverride;
    if (onProbe != null) return await onProbe!();
    return const Success([]);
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
  }) async => const ProcessRunResult(exitCode: 0, stdout: '', stderr: '');
}

final class _FakeSettingsService implements SettingsService {
  final StreamController<AppSettings> _controller =
      StreamController<AppSettings>.broadcast();
  Map<HarnessId, String> overrides = const {};

  @override
  Stream<AppSettings> get settingsUpdates => _controller.stream;

  @override
  Future<Result<AppSettings>> getSettings() async => Success(
    AppSettings(
      effectiveAgentsDir: '/agents',
      defaultAgentsDir: '/agents',
      harnessOverrides: overrides,
    ),
  );

  @override
  Future<Result<AppSettings>> applyPersistedSettings() => getSettings();

  @override
  Future<Result<AppSettings>> updateSettings(UpdateSettingsRequest request) =>
      getSettings();

  @override
  Future<void> dispose() => _controller.close();
}

final class _FakeHarnessService implements HarnessService {
  final Map<HarnessId, HarnessInfo> _cache = <HarnessId, HarnessInfo>{};
  final StreamController<HarnessInfo> _detections =
      StreamController<HarnessInfo>.broadcast();
  final StreamController<HarnessInfo> _statusUpdates =
      StreamController<HarnessInfo>.broadcast();

  Failure? listFailure;

  void setInfo(HarnessInfo info) {
    _cache[info.id] = info;
  }

  @override
  Stream<HarnessInfo> get detections => _detections.stream;

  @override
  Stream<HarnessInfo> get statusUpdates => _statusUpdates.stream;

  @override
  HarnessInfo? cachedInfo(HarnessId id) => _cache[id];

  @override
  Future<Result<List<HarnessInfo>>> listHarnesses() async {
    if (listFailure != null) return FailureResult(listFailure!);
    return Success(_cache.values.toList());
  }

  @override
  Future<Result<List<HarnessInfo>>> refreshAll() => listHarnesses();

  @override
  Future<Result<HarnessInfo>> refreshOne(HarnessId id) async =>
      Success(_cache[id]!);

  @override
  Future<Result<HarnessInfo>> installSkill(
    HarnessId id, {
    bool overwriteModified = false,
  }) async => Success(_cache[id]!);

  @override
  Future<Result<HarnessInfo>> removeSkill(HarnessId id) async =>
      Success(_cache[id]!);

  @override
  Future<Result<HarnessInfo>> installMcp(HarnessId id) async =>
      Success(_cache[id]!);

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
