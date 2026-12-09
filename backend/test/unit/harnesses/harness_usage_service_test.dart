import 'dart:async';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/executable_locator.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_probe.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/usage_limit_announcement_repository.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/usage_threshold_detector.dart';
import 'package:agentic_hive_backend/src/domain/settings/settings_service.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:fake_async/fake_async.dart';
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

  UsageThresholdDetector createDetector() {
    final detector = UsageThresholdDetector(
      repository: _InMemoryAnnouncementRepository(),
      now: () => currentTime,
    );
    addTearDown(detector.dispose);
    return detector;
  }

  HarnessUsageService createService({
    required List<HarnessUsageProbe> probes,
    UsageThresholdDetector? detector,
  }) {
    final service = HarnessUsageService(
      harnessService: harnessService,
      settingsService: settingsService,
      probes: HarnessUsageProbeRegistry(probes),
      thresholdDetector: detector ?? createDetector(),
      now: () => currentTime,
    );
    addTearDown(service.dispose);
    return service;
  }

  group('HarnessUsageService', () {
    test('caches results for TTL and re-probes when stale', () async {
      harnessService.setInfo(readyInfo(HarnessId.antigravity));
      final probe = _FakeProbe(HarnessId.antigravity);
      final service = createService(probes: [probe]);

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
      final service = createService(probes: [probe]);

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

        final service = createService(probes: [p1, p2]);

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

      final service = createService(probes: [failingProbe, throwingProbe]);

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
        final service = createService(probes: [probe]);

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
      final service = createService(probes: [probe]);

      final result = await service.read();
      expect((result as Success<HarnessUsageReport>).value.harnesses, isEmpty);
      expect(probe.calls, 0);
    });

    test('forwards harnessOverrides from settings to probe', () async {
      harnessService.setInfo(readyInfo(HarnessId.antigravity));
      settingsService.overrides = {HarnessId.antigravity: r'C:\custom\agy.exe'};
      final probe = _FakeProbe(HarnessId.antigravity);
      final service = createService(probes: [probe]);

      await service.read();
      expect(probe.lastOverride, r'C:\custom\agy.exe');
    });

    test('propagates listHarnesses failure', () async {
      harnessService.listFailure = const PersistenceFailure('db error');
      final service = createService(probes: []);

      final result = await service.read();
      expect(result, isA<FailureResult<HarnessUsageReport>>());
    });

    test('read() probe returning 0.75 emits 70 crossing and cache hit does not '
        're-run detector', () async {
      harnessService.setInfo(readyInfo(HarnessId.antigravity));
      final repo = _CountingAnnouncementRepository();
      final detector = UsageThresholdDetector(
        repository: repo,
        now: () => currentTime,
      );
      addTearDown(detector.dispose);
      final crossings = <UsageLimitThresholdCrossed>[];
      final sub = detector.crossings.listen(crossings.add);
      addTearDown(sub.cancel);

      final probe = _FakeProbe(
        HarnessId.antigravity,
        onProbe: () async => Success([
          UsageLimitGroup(
            name: 'Gemini Models',
            windows: [
              UsageLimitWindow(
                id: 'gemini-5h',
                durationMinutes: 300,
                usedFraction: 0.75,
                resetsAt: currentTime.add(const Duration(hours: 2)),
              ),
            ],
          ),
        ]),
      );
      final service = createService(probes: [probe], detector: detector);

      await service.read();
      await Future<void>.delayed(Duration.zero);
      expect(crossings, hasLength(1));
      expect(crossings.single.threshold, 70);
      expect(repo.pruneCalls, 1);

      // Cached read within TTL does not invoke detector again.
      await service.read();
      await Future<void>.delayed(Duration.zero);
      expect(repo.pruneCalls, 1);
    });

    test('background refresh runs every 15m only for previously successful '
        'harnesses', () {
      fakeAsync((async) {
        harnessService
          ..setInfo(readyInfo(HarnessId.antigravity))
          ..setInfo(readyInfo(HarnessId.codex));

        final agyProbe = _FakeProbe(
          HarnessId.antigravity,
          onProbe: () async => Success([
            UsageLimitGroup(
              windows: [
                UsageLimitWindow(
                  id: 'w1',
                  durationMinutes: 300,
                  usedFraction: 0.75,
                  resetsAt: currentTime.add(const Duration(hours: 3)),
                ),
              ],
            ),
          ]),
        );
        final codexProbe = _FakeProbe(
          HarnessId.codex,
          onProbe: () async =>
              const FailureResult(HarnessUsageProbeFailure('codex failed')),
        );
        final detector = UsageThresholdDetector(
          repository: _InMemoryAnnouncementRepository(),
          now: () => currentTime,
        );
        final crossings = <UsageLimitThresholdCrossed>[];
        final sub = detector.crossings.listen(crossings.add);

        final service = HarnessUsageService(
          harnessService: harnessService,
          settingsService: settingsService,
          probes: HarnessUsageProbeRegistry([agyProbe, codexProbe]),
          thresholdDetector: detector,
          now: () => currentTime,
        )..startBackgroundRefresh();

        unawaited(service.read());
        async.flushMicrotasks();
        expect(agyProbe.calls, 1);
        expect(codexProbe.calls, 1);
        expect(crossings, hasLength(1));
        expect(crossings.single.threshold, 70);

        // Just before 15 minutes: no new probes.
        async.elapse(const Duration(minutes: 14, seconds: 59));
        expect(agyProbe.calls, 1);
        expect(codexProbe.calls, 1);

        // Update antigravity probe to 0.95 and advance 1 second to 15m.
        agyProbe.onProbe = () async => Success([
          UsageLimitGroup(
            windows: [
              UsageLimitWindow(
                id: 'w1',
                durationMinutes: 300,
                usedFraction: 0.95,
                resetsAt: currentTime.add(const Duration(hours: 3)),
              ),
            ],
          ),
        ]);
        async.elapse(const Duration(seconds: 1));
        expect(agyProbe.calls, 2);
        expect(codexProbe.calls, 1);
        expect(crossings, hasLength(2));
        expect(crossings.last.threshold, 90);

        // Another 15 minutes: antigravity re-probed again.
        async.elapse(const Duration(minutes: 15));
        expect(agyProbe.calls, 3);
        expect(codexProbe.calls, 1);

        // dispose() stops further ticks.
        service.dispose();
        async.elapse(const Duration(minutes: 30));
        expect(agyProbe.calls, 3);

        unawaited(sub.cancel());
        unawaited(detector.dispose());
      });
    });

    test('background refresh with no prior read probes nothing', () {
      fakeAsync((async) {
        harnessService.setInfo(readyInfo(HarnessId.antigravity));
        final probe = _FakeProbe(HarnessId.antigravity);
        final detector = UsageThresholdDetector(
          repository: _InMemoryAnnouncementRepository(),
          now: () => currentTime,
        );
        final service = HarnessUsageService(
          harnessService: harnessService,
          settingsService: settingsService,
          probes: HarnessUsageProbeRegistry([probe]),
          thresholdDetector: detector,
          now: () => currentTime,
        )..startBackgroundRefresh();

        async.elapse(const Duration(minutes: 30));
        expect(probe.calls, 0);

        service.dispose();
        unawaited(detector.dispose());
      });
    });

    test(
      'background refresh logs warning and skips probes when settings fail',
      () {
        fakeAsync((async) {
          harnessService.setInfo(readyInfo(HarnessId.antigravity));
          final probe = _FakeProbe(HarnessId.antigravity);
          final detector = UsageThresholdDetector(
            repository: _InMemoryAnnouncementRepository(),
            now: () => currentTime,
          );
          final service = HarnessUsageService(
            harnessService: harnessService,
            settingsService: settingsService,
            probes: HarnessUsageProbeRegistry([probe]),
            thresholdDetector: detector,
            now: () => currentTime,
          )..startBackgroundRefresh();

          unawaited(service.read());
          async.flushMicrotasks();
          expect(probe.calls, 1);

          settingsService.getFailure = const PersistenceFailure(
            'settings error',
          );
          async.elapse(const Duration(minutes: 15));
          expect(probe.calls, 1);

          service.dispose();
          unawaited(detector.dispose());
        });
      },
    );
  });
}

final class _FakeProbe extends CommandUsageProbe {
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
    String? executablePath,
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
    String? workingDirectory,
    Map<String, String>? environment,
  }) async => const ProcessRunResult(exitCode: 0, stdout: '', stderr: '');
}

final class _FakeSettingsService implements SettingsService {
  final StreamController<AppSettings> _controller =
      StreamController<AppSettings>.broadcast();
  Map<HarnessId, String> overrides = const {};
  Failure? getFailure;

  @override
  Stream<AppSettings> get settingsUpdates => _controller.stream;

  @override
  Future<Result<AppSettings>> getSettings() async {
    if (getFailure != null) return FailureResult(getFailure!);
    return Success(
      AppSettings(
        effectiveAgentsDir: '/agents',
        defaultAgentsDir: '/agents',
        harnessOverrides: overrides,
      ),
    );
  }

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

class _InMemoryAnnouncementRepository
    implements UsageLimitAnnouncementRepository {
  final Map<(HarnessId, String, String), int> _thresholds = {};

  @override
  Future<Result<bool>> recordIfHigher({
    required HarnessId harnessId,
    required String windowId,
    required String cycleKey,
    required int threshold,
    DateTime? resetsAt,
  }) async {
    final key = (harnessId, windowId, cycleKey);
    final current = _thresholds[key];
    if (current != null && current >= threshold) {
      return const Success(false);
    }
    _thresholds[key] = threshold;
    return const Success(true);
  }

  @override
  Future<Result<void>> pruneResetBefore(DateTime now) async =>
      const Success<void>(null);
}

final class _CountingAnnouncementRepository
    extends _InMemoryAnnouncementRepository {
  int pruneCalls = 0;

  @override
  Future<Result<void>> pruneResetBefore(DateTime now) {
    pruneCalls++;
    return super.pruneResetBefore(now);
  }
}
