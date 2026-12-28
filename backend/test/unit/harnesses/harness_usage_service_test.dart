import 'dart:async';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/executable_locator.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_probe.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_usage_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/usage_limit_announcement_repository.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/usage_snapshot_repository.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/usage_threshold_detector.dart';
import 'package:agentic_hive_backend/src/domain/settings/settings_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:fake_async/fake_async.dart';
import 'package:test/test.dart';

void main() {
  late _FakeHarnessService harnessService;
  late _FakeSettingsService settingsService;
  late _FakeSnapshotRepository snapshotRepo;
  late DateTime currentTime;

  setUp(() {
    harnessService = _FakeHarnessService();
    settingsService = _FakeSettingsService();
    snapshotRepo = _FakeSnapshotRepository();
    currentTime = DateTime.utc(2026, 12, 3, 12);
  });

  tearDown(() async {
    await harnessService.dispose();
    await settingsService.dispose();
  });

  HarnessInfo readyInfo(HarnessId id, {String? executablePath}) => HarnessInfo(
    id: id,
    displayName: id.displayName,
    status: HarnessStatus.ready,
    checkedAt: currentTime,
    executablePath: executablePath,
  );

  UsageLimitGroup sampleGroup({
    double usedFraction = 0.25,
    DateTime? resetsAt,
    String id = '5h',
  }) => UsageLimitGroup(
    windows: [
      UsageLimitWindow(
        id: id,
        durationMinutes: 300,
        usedFraction: usedFraction,
        resetsAt: resetsAt ?? currentTime.add(const Duration(hours: 4)),
      ),
    ],
  );

  UsageThresholdDetector createDetector({DateTime Function()? now}) {
    final detector = UsageThresholdDetector(
      repository: _InMemoryAnnouncementRepository(),
      now: now ?? () => currentTime,
    );
    addTearDown(detector.dispose);
    return detector;
  }

  HarnessUsageService createService({
    required List<HarnessUsageProbe> probes,
    UsageThresholdDetector? detector,
    DateTime Function()? now,
  }) {
    final service = HarnessUsageService(
      harnessService: harnessService,
      settingsService: settingsService,
      probes: HarnessUsageProbeRegistry(probes),
      thresholdDetector: detector ?? createDetector(now: now),
      snapshots: snapshotRepo,
      now: now ?? () => currentTime,
    );
    addTearDown(service.dispose);
    return service;
  }

  group('HarnessUsageService', () {
    test('read is non-blocking and lanes emit updates independently', () async {
      harnessService
        ..setInfo(readyInfo(HarnessId.claudeCode))
        ..setInfo(readyInfo(HarnessId.codex));

      final claudeGate = Completer<Result<List<UsageLimitGroup>>>();
      final claudeProbe = _FakeProbe(
        HarnessId.claudeCode,
        onProbe: () => claudeGate.future,
      );
      final codexProbe = _FakeProbe(
        HarnessId.codex,
        onProbe: () async => Success([sampleGroup(usedFraction: 0.4)]),
      );

      final service = createService(probes: [claudeProbe, codexProbe]);
      final emitted = <HarnessUsageReport>[];
      final sub = service.updates.listen(emitted.add);
      addTearDown(sub.cancel);

      final initial = await service.read();
      final report = (initial as Success<HarnessUsageReport>).value;
      expect(report.harnesses, isEmpty);
      expect(report.anyRefreshing, isTrue);

      // Let fast codex probe finish while claude is still pending.
      await pumpEventQueue();
      expect(
        emitted.any(
          (r) =>
              r.harnesses.length == 1 &&
              r.harnesses.single.harnessId == HarnessId.codex &&
              r.anyRefreshing,
        ),
        isTrue,
      );

      claudeGate.complete(Success([sampleGroup(usedFraction: 0.6)]));
      await pumpEventQueue();
      expect(emitted.last.harnesses, hasLength(2));
      expect(emitted.last.anyRefreshing, isFalse);
    });

    test(
      'deduplicates concurrent read and refreshHarness with single-flight',
      () async {
        harnessService.setInfo(readyInfo(HarnessId.codex));
        final gate = Completer<Result<List<UsageLimitGroup>>>();
        final probe = _FakeProbe(HarnessId.codex, onProbe: () => gate.future);
        final service = createService(probes: [probe]);

        await service.read(refresh: true);
        await service.read(refresh: true);
        await service.refreshHarness(HarnessId.codex);
        await pumpEventQueue();
        expect(probe.calls, 1);

        gate.complete(Success([sampleGroup()]));
        await pumpEventQueue();
        expect(probe.calls, 1);
      },
    );

    test(
      'read(refresh: false) probes only when due (>= 5m) unless refresh: true',
      () async {
        harnessService.setInfo(readyInfo(HarnessId.codex));
        final probe = _FakeProbe(
          HarnessId.codex,
          onProbe: () async => Success([sampleGroup()]),
        );
        final service = createService(probes: [probe]);

        await service.read();
        await pumpEventQueue();
        expect(probe.calls, 1);

        currentTime = currentTime.add(const Duration(minutes: 4, seconds: 59));
        await service.read();
        await pumpEventQueue();
        expect(probe.calls, 1);

        currentTime = currentTime.add(const Duration(seconds: 1));
        await service.read();
        await pumpEventQueue();
        expect(probe.calls, 2);

        await service.read(refresh: true);
        await pumpEventQueue();
        expect(probe.calls, 3);
      },
    );

    test('hydrates <=30m snapshots as stale, prunes expired windows, drops '
        '>30m/all-expired, and skips threshold detector', () async {
      harnessService
        ..setInfo(readyInfo(HarnessId.codex))
        ..setInfo(readyInfo(HarnessId.claudeCode))
        ..setInfo(readyInfo(HarnessId.antigravity));

      snapshotRepo.seed([
        // 29m old: 1 expired window + 1 live window at 0.95 (no crossing!).
        HarnessUsage(
          harnessId: HarnessId.codex,
          checkedAt: currentTime.subtract(const Duration(minutes: 29)),
          groups: [
            UsageLimitGroup(
              windows: [
                UsageLimitWindow(
                  id: 'expired',
                  durationMinutes: 60,
                  usedFraction: 0.5,
                  resetsAt: currentTime.subtract(const Duration(minutes: 1)),
                ),
                UsageLimitWindow(
                  id: 'live',
                  durationMinutes: 300,
                  usedFraction: 0.95,
                  resetsAt: currentTime.add(const Duration(hours: 2)),
                ),
              ],
            ),
          ],
        ),
        // 31m old: dropped and deleted.
        HarnessUsage(
          harnessId: HarnessId.claudeCode,
          checkedAt: currentTime.subtract(const Duration(minutes: 31)),
          groups: [sampleGroup()],
        ),
        // All windows expired: dropped and deleted.
        HarnessUsage(
          harnessId: HarnessId.antigravity,
          checkedAt: currentTime.subtract(const Duration(minutes: 5)),
          groups: [
            UsageLimitGroup(
              windows: [
                UsageLimitWindow(
                  id: 'done',
                  durationMinutes: 60,
                  usedFraction: 0.8,
                  resetsAt: currentTime,
                ),
              ],
            ),
          ],
        ),
      ]);

      final detector = createDetector();
      final crossings = <UsageLimitThresholdCrossed>[];
      final sub = detector.crossings.listen(crossings.add);
      addTearDown(sub.cancel);

      final gate = Completer<Result<List<UsageLimitGroup>>>();
      final service = createService(
        probes: [
          _FakeProbe(HarnessId.codex, onProbe: () => gate.future),
          _FakeProbe(HarnessId.claudeCode, onProbe: () => gate.future),
          _FakeProbe(HarnessId.antigravity, onProbe: () => gate.future),
        ],
        detector: detector,
      );

      await service.start();
      final report =
          (await service.read() as Success<HarnessUsageReport>).value;

      expect(report.harnesses, hasLength(1));
      final codex = report.harnesses.single;
      expect(codex.harnessId, HarnessId.codex);
      expect(codex.isStale, isTrue);
      expect(codex.groups.single.windows.map((w) => w.id), ['live']);
      expect(
        snapshotRepo.deleted,
        unorderedEquals([HarnessId.claudeCode, HarnessId.antigravity]),
      );
      expect(crossings, isEmpty);

      gate.complete(const Success([]));
      await pumpEventQueue();
    });

    test('start() succeeds even when snapshot loadAll fails', () async {
      harnessService.setInfo(readyInfo(HarnessId.codex));
      snapshotRepo.loadFailure = const PersistenceFailure('corrupt db');
      final probe = _FakeProbe(
        HarnessId.codex,
        onProbe: () async => Success([sampleGroup()]),
      );
      final service = createService(probes: [probe]);

      await service.start();
      await pumpEventQueue();
      expect(probe.calls, 1);
    });

    test('warm-up probes ready harnesses with probes and clears isStale on '
        'success', () async {
      harnessService
        ..setInfo(readyInfo(HarnessId.codex))
        ..setInfo(
          HarnessInfo(
            id: HarnessId.claudeCode,
            displayName: 'Claude Code',
            status: HarnessStatus.notInstalled,
            checkedAt: currentTime,
          ),
        )
        ..setInfo(readyInfo(HarnessId.geminiCli));

      snapshotRepo.seed([
        HarnessUsage(
          harnessId: HarnessId.codex,
          checkedAt: currentTime.subtract(const Duration(minutes: 10)),
          groups: [sampleGroup()],
        ),
      ]);

      final codexProbe = _FakeProbe(
        HarnessId.codex,
        onProbe: () async => Success([sampleGroup(usedFraction: 0.3)]),
      );
      final claudeProbe = _FakeProbe(HarnessId.claudeCode);
      final service = createService(probes: [codexProbe, claudeProbe]);

      await service.start();
      await pumpEventQueue();

      expect(codexProbe.calls, 1);
      expect(claudeProbe.calls, 0);

      final report =
          (await service.read() as Success<HarnessUsageReport>).value;
      expect(report.harnesses.single.isStale, isFalse);
      expect(snapshotRepo.saved, hasLength(1));
    });

    test('stale retention keeps windows on failure, emits on empty failure, '
        'and expires after 30m', () {
      fakeAsync((async) {
        final start = DateTime.utc(2026, 12, 3, 12);
        DateTime fakeNow() => async.getClock(start).now();
        harnessService.setInfo(readyInfo(HarnessId.codex));

        var shouldFail = false;
        final probe = _FakeProbe(
          HarnessId.codex,
          onProbe: () async => shouldFail
              ? const FailureResult(HarnessUsageProbeFailure('boom'))
              : Success([
                  sampleGroup(resetsAt: start.add(const Duration(hours: 2))),
                ]),
        );
        final service = createService(probes: [probe], now: fakeNow);
        final emitted = <HarnessUsageReport>[];
        final sub = service.updates.listen(emitted.add);

        unawaited(service.start());
        async.flushMicrotasks();
        expect(snapshotRepo.saved, hasLength(1));

        // Failure after success keeps windows as stale.
        shouldFail = true;
        unawaited(service.refreshHarness(HarnessId.codex));
        async.flushMicrotasks();
        expect(emitted.last.harnesses.single.isStale, isTrue);

        // Advance past 30m retention (next 30s tick at +30m30s) -> tick
        // prunes lane and deletes snapshot.
        async.elapse(const Duration(minutes: 30, seconds: 30));
        expect(emitted.last.harnesses, isEmpty);
        expect(snapshotRepo.deleted, contains(HarnessId.codex));

        // Failure with no prior reading leaves harness absent and still emits.
        emitted.clear();
        unawaited(service.refreshHarness(HarnessId.codex));
        async.flushMicrotasks();
        expect(emitted, isNotEmpty);
        expect(emitted.last.harnesses, isEmpty);

        unawaited(sub.cancel());
        unawaited(service.dispose());
      });
    });

    test('exponential backoff retries at +30s, +60s, +120s, +240s, +480s, '
        '+900s, +900s and resets on success', () {
      fakeAsync((async) {
        final start = DateTime.utc(2026, 12, 3, 12);
        DateTime fakeNow() => async.getClock(start).now();
        harnessService.setInfo(readyInfo(HarnessId.codex));

        var shouldFail = true;
        final callTimes = <Duration>[];
        final probe = _FakeProbe(
          HarnessId.codex,
          onProbe: () async {
            callTimes.add(fakeNow().difference(start));
            if (shouldFail) {
              return const FailureResult(HarnessUsageProbeFailure('down'));
            }
            return Success([
              sampleGroup(resetsAt: start.add(const Duration(hours: 6))),
            ]);
          },
        );
        final service = createService(probes: [probe], now: fakeNow);

        unawaited(service.start());
        async.flushMicrotasks();
        expect(callTimes, [Duration.zero]);

        // Expected retry offsets: +30s, +90s, +210s, +450s, +930s, +1830s,
        // +2730s.
        for (final expectedDelta in [30, 60, 120, 240, 480, 900, 900]) {
          final beforeCount = callTimes.length;
          if (expectedDelta > 30) {
            async.elapse(Duration(seconds: expectedDelta - 30));
            expect(callTimes.length, beforeCount);
          }
          async.elapse(const Duration(seconds: 30));
          expect(callTimes.length, beforeCount + 1);
        }

        // Now succeed on next retry (+900s) -> streak resets -> next healthy
        // refresh at +900s (15m).
        shouldFail = false;
        async.elapse(const Duration(minutes: 15));
        final afterRecovery = callTimes.length;
        async.elapse(const Duration(minutes: 14, seconds: 59));
        expect(callTimes.length, afterRecovery);
        async.elapse(const Duration(seconds: 1));
        expect(callTimes.length, afterRecovery + 1);

        unawaited(service.dispose());
      });
    });

    test('healthy background refresh runs every 15m and triggers threshold '
        'detector', () {
      fakeAsync((async) {
        final start = DateTime.utc(2026, 12, 3, 12);
        DateTime fakeNow() => async.getClock(start).now();
        harnessService.setInfo(readyInfo(HarnessId.codex));

        var fraction = 0.2;
        final probe = _FakeProbe(
          HarnessId.codex,
          onProbe: () async => Success([
            sampleGroup(
              usedFraction: fraction,
              resetsAt: start.add(const Duration(hours: 4)),
            ),
          ]),
        );
        final detector = createDetector(now: fakeNow);
        final crossings = <UsageLimitThresholdCrossed>[];
        final sub = detector.crossings.listen(crossings.add);

        final service = createService(
          probes: [probe],
          detector: detector,
          now: fakeNow,
        );
        unawaited(service.start());
        async.flushMicrotasks();
        expect(probe.calls, 1);
        expect(crossings, isEmpty);

        // Cached read emits no crossing.
        unawaited(service.read());
        async.flushMicrotasks();
        expect(crossings, isEmpty);

        // Next 15m background refresh sees 0.75 -> emits 70 crossing.
        fraction = 0.75;
        async.elapse(const Duration(minutes: 15));
        expect(probe.calls, 2);
        expect(crossings.map((c) => c.threshold), [70]);

        unawaited(sub.cancel());
        unawaited(service.dispose());
      });
    });

    test('statusUpdates clears lane on leaving ready, probes on returning, and '
        'discards stale in-flight results', () async {
      harnessService.setInfo(readyInfo(HarnessId.codex));
      final gate = Completer<Result<List<UsageLimitGroup>>>();
      var useGate = true;
      final probe = _FakeProbe(
        HarnessId.codex,
        onProbe: () =>
            useGate ? gate.future : Future.value(Success([sampleGroup()])),
      );
      final service = createService(probes: [probe]);
      final emitted = <HarnessUsageReport>[];
      final sub = service.updates.listen(emitted.add);
      addTearDown(sub.cancel);

      // Start service (subscribes to statusUpdates and runs initial warm-up).
      useGate = false;
      await service.start();
      await pumpEventQueue();
      expect(snapshotRepo.saved, hasLength(1));

      // Now start a gated probe, then harness leaves ready before it
      // completes.
      useGate = true;
      await service.read(refresh: true);
      harnessService.emitStatus(
        HarnessInfo(
          id: HarnessId.codex,
          displayName: 'Codex',
          status: HarnessStatus.notInstalled,
          checkedAt: currentTime,
        ),
      );
      await pumpEventQueue();
      expect(snapshotRepo.deleted, contains(HarnessId.codex));
      expect(emitted.last.harnesses, isEmpty);

      // Late completion is discarded (not saved, not shown).
      gate.complete(Success([sampleGroup(usedFraction: 0.9)]));
      await pumpEventQueue();
      expect(snapshotRepo.saved, hasLength(1));
      final report =
          (await service.read() as Success<HarnessUsageReport>).value;
      expect(report.harnesses, isEmpty);

      // Returning to ready starts a fresh probe.
      useGate = false;
      harnessService.emitStatus(readyInfo(HarnessId.codex));
      await pumpEventQueue();
      expect(probe.calls, 3);
      expect(snapshotRepo.saved, hasLength(2));
    });

    test('refreshHarness targets only the requested harness and returns '
        'ConflictFailure for non-ready or unsupported', () async {
      harnessService
        ..setInfo(readyInfo(HarnessId.codex))
        ..setInfo(
          HarnessInfo(
            id: HarnessId.claudeCode,
            displayName: 'Claude Code',
            status: HarnessStatus.notInstalled,
            checkedAt: currentTime,
          ),
        )
        ..setInfo(readyInfo(HarnessId.geminiCli));

      final codexProbe = _FakeProbe(
        HarnessId.codex,
        onProbe: () async => Success([sampleGroup()]),
      );
      final claudeProbe = _FakeProbe(HarnessId.claudeCode);
      final service = createService(probes: [codexProbe, claudeProbe]);

      final ok = await service.refreshHarness(HarnessId.codex);
      expect(ok, isA<Success<HarnessUsageReport>>());
      await pumpEventQueue();
      expect(codexProbe.calls, 1);
      expect(claudeProbe.calls, 0);

      final notReady = await service.refreshHarness(HarnessId.claudeCode);
      expect(
        notReady,
        isA<FailureResult<HarnessUsageReport>>().having(
          (r) => r.failure,
          'failure',
          isA<ConflictFailure>(),
        ),
      );

      final unsupported = await service.refreshHarness(HarnessId.geminiCli);
      expect(
        unsupported,
        isA<FailureResult<HarnessUsageReport>>().having(
          (r) => r.failure,
          'failure',
          isA<ConflictFailure>(),
        ),
      );
    });

    test(
      'forwards overrides and cached executablePath, propagates listHarnesses '
      'failure, and skips non-ready',
      () async {
        harnessService
          ..setInfo(
            readyInfo(HarnessId.codex, executablePath: '/detected/codex'),
          )
          ..setInfo(
            HarnessInfo(
              id: HarnessId.claudeCode,
              displayName: 'Claude Code',
              status: HarnessStatus.notInstalled,
              checkedAt: currentTime,
            ),
          );

        final codexProbe = _FakeProbe(
          HarnessId.codex,
          onProbe: () async => Success([sampleGroup()]),
        );
        final claudeProbe = _FakeProbe(HarnessId.claudeCode);
        final service = createService(probes: [codexProbe, claudeProbe]);

        await service.read();
        await pumpEventQueue();
        expect(codexProbe.lastOverride, isNull);
        expect(codexProbe.lastExecutablePath, '/detected/codex');
        expect(claudeProbe.calls, 0);

        settingsService.overrides = {HarnessId.codex: '/custom/codex'};
        await service.read(refresh: true);
        await pumpEventQueue();
        expect(codexProbe.lastOverride, '/custom/codex');

        harnessService.listFailure = const PersistenceFailure('list failed');
        final failed = await service.read();
        expect(failed, isA<FailureResult<HarnessUsageReport>>());
      },
    );
  });

  group('ingestPassiveUsage', () {
    test('merges by id, clears resetText, keeps unexpired extra windows, '
        'drops expired ones, and preserves named groups', () async {
      harnessService.setInfo(readyInfo(HarnessId.claudeCode));
      final opusResetsAt = currentTime.add(const Duration(minutes: 10));
      final probe = _FakeProbe(
        HarnessId.claudeCode,
        onProbe: () async => Success([
          UsageLimitGroup(
            windows: [
              const UsageLimitWindow(
                id: 'current-session',
                durationMinutes: 300,
                usedFraction: 0.10,
                resetText: '3pm (UTC)',
              ),
              UsageLimitWindow(
                id: 'current-week-all-models',
                durationMinutes: 10080,
                usedFraction: 0.20,
                resetsAt: currentTime.add(const Duration(days: 3)),
              ),
              UsageLimitWindow(
                id: 'current-week-opus',
                durationMinutes: 10080,
                usedFraction: 0.30,
                resetsAt: opusResetsAt,
              ),
            ],
          ),
          UsageLimitGroup(
            name: 'Extra',
            windows: [
              UsageLimitWindow(
                id: 'extra-w',
                durationMinutes: 60,
                usedFraction: 0.5,
                resetsAt: currentTime.add(const Duration(hours: 1)),
              ),
            ],
          ),
        ]),
      );
      final service = createService(probes: [probe]);
      await service.read();
      await pumpEventQueue();

      final newSessionReset = currentTime.add(const Duration(hours: 5));
      final newWeekReset = currentTime.add(const Duration(days: 7));
      await service.ingestPassiveUsage(HarnessId.claudeCode, [
        UsageLimitWindow(
          id: 'current-session',
          durationMinutes: 300,
          usedFraction: 0.23,
          resetsAt: newSessionReset,
        ),
        UsageLimitWindow(
          id: 'current-week-all-models',
          durationMinutes: 10080,
          usedFraction: 0.42,
          resetsAt: newWeekReset,
        ),
      ]);
      await pumpEventQueue();

      final report =
          (await service.read() as Success<HarnessUsageReport>).value;
      final usage = report.harnesses.single;
      expect(usage.groups, hasLength(2));
      expect(usage.groups[1].name, 'Extra');

      final unnamed = usage.groups[0].windows;
      expect(unnamed, hasLength(3));
      expect(unnamed[0].id, 'current-session');
      expect(unnamed[0].usedFraction, 0.23);
      expect(unnamed[0].resetsAt, newSessionReset);
      expect(unnamed[0].resetText, isNull);

      expect(unnamed[1].id, 'current-week-all-models');
      expect(unnamed[1].usedFraction, 0.42);
      expect(unnamed[1].resetsAt, newWeekReset);

      expect(unnamed[2].id, 'current-week-opus');
      expect(unnamed[2].usedFraction, 0.30);

      // Advance past opusResetsAt; next ingest drops the expired opus window.
      currentTime = opusResetsAt.add(const Duration(seconds: 1));
      await service.ingestPassiveUsage(HarnessId.claudeCode, [
        UsageLimitWindow(
          id: 'current-session',
          durationMinutes: 300,
          usedFraction: 0.25,
          resetsAt: currentTime.add(const Duration(hours: 4)),
        ),
      ]);
      await pumpEventQueue();

      final afterExpiry =
          (await service.read() as Success<HarnessUsageReport>).value;
      expect(
        afterExpiry.harnesses.single.groups.first.windows.map((w) => w.id),
        ['current-session', 'current-week-all-models'],
      );
    });

    test(
      'creates one unnamed group when there is no previous reading',
      () async {
        harnessService.setInfo(readyInfo(HarnessId.claudeCode));
        final service = createService(
          probes: [_FakeProbe(HarnessId.claudeCode)],
        );

        await service.ingestPassiveUsage(HarnessId.claudeCode, [
          UsageLimitWindow(
            id: 'current-session',
            durationMinutes: 300,
            usedFraction: 0.15,
            resetsAt: currentTime.add(const Duration(hours: 4)),
          ),
        ]);
        await pumpEventQueue();

        final report =
            (await service.read() as Success<HarnessUsageReport>).value;
        final usage = report.harnesses.single;
        expect(usage.groups, hasLength(1));
        expect(usage.groups.single.name, isNull);
        expect(usage.groups.single.windows.single.usedFraction, 0.15);
      },
    );

    test('clears stale and backoff state on ingest', () async {
      harnessService.setInfo(readyInfo(HarnessId.claudeCode));
      var shouldFail = false;
      final probe = _FakeProbe(
        HarnessId.claudeCode,
        onProbe: () async => shouldFail
            ? const FailureResult(HarnessUsageProbeFailure('boom'))
            : Success([sampleGroup(id: 'current-session', usedFraction: 0.1)]),
      );
      final service = createService(probes: [probe]);

      await service.read();
      await pumpEventQueue();
      expect(probe.calls, 1);

      shouldFail = true;
      await service.refreshHarness(HarnessId.claudeCode);
      await pumpEventQueue();
      expect(probe.calls, 2);

      var report = (await service.read() as Success<HarnessUsageReport>).value;
      expect(report.harnesses.single.isStale, isTrue);

      currentTime = currentTime.add(const Duration(seconds: 5));
      await service.ingestPassiveUsage(HarnessId.claudeCode, [
        UsageLimitWindow(
          id: 'current-session',
          durationMinutes: 300,
          usedFraction: 0.2,
          resetsAt: currentTime.add(const Duration(hours: 4)),
        ),
      ]);
      await pumpEventQueue();

      report = (await service.read() as Success<HarnessUsageReport>).value;
      expect(report.harnesses.single.isStale, isFalse);
      expect(report.harnesses.single.checkedAt, currentTime);
      // Backoff was cleared and checkedAt is fresh, so read() did not re-probe.
      expect(probe.calls, 2);
    });

    test('throttles unchanged rounded-percent updates to 30s', () async {
      harnessService.setInfo(readyInfo(HarnessId.claudeCode));
      final service = createService(probes: [_FakeProbe(HarnessId.claudeCode)]);
      final emitted = <HarnessUsageReport>[];
      final sub = service.updates.listen(emitted.add);
      addTearDown(sub.cancel);

      final resetsAt = currentTime.add(const Duration(hours: 4));
      await service.ingestPassiveUsage(HarnessId.claudeCode, [
        UsageLimitWindow(
          id: 'current-session',
          durationMinutes: 300,
          usedFraction: 0.231,
          resetsAt: resetsAt,
        ),
      ]);
      await pumpEventQueue();
      expect(snapshotRepo.saved, hasLength(1));
      expect(emitted, hasLength(1));

      currentTime = currentTime.add(const Duration(seconds: 5));
      await service.ingestPassiveUsage(HarnessId.claudeCode, [
        UsageLimitWindow(
          id: 'current-session',
          durationMinutes: 300,
          usedFraction: 0.232,
          resetsAt: resetsAt,
        ),
      ]);
      await pumpEventQueue();
      expect(snapshotRepo.saved, hasLength(1));
      expect(emitted, hasLength(1));

      final inMemory =
          (await service.read() as Success<HarnessUsageReport>).value;
      expect(
        inMemory.harnesses.single.groups.single.windows.single.usedFraction,
        0.232,
      );

      currentTime = currentTime.add(const Duration(seconds: 26));
      await service.ingestPassiveUsage(HarnessId.claudeCode, [
        UsageLimitWindow(
          id: 'current-session',
          durationMinutes: 300,
          usedFraction: 0.233,
          resetsAt: resetsAt,
        ),
      ]);
      await pumpEventQueue();
      expect(snapshotRepo.saved, hasLength(2));
      expect(emitted, hasLength(2));
    });

    test('publishes and saves immediately on rounded percent change', () async {
      harnessService.setInfo(readyInfo(HarnessId.claudeCode));
      final service = createService(probes: [_FakeProbe(HarnessId.claudeCode)]);
      final emitted = <HarnessUsageReport>[];
      final sub = service.updates.listen(emitted.add);
      addTearDown(sub.cancel);

      final resetsAt = currentTime.add(const Duration(hours: 4));
      await service.ingestPassiveUsage(HarnessId.claudeCode, [
        UsageLimitWindow(
          id: 'current-session',
          durationMinutes: 300,
          usedFraction: 0.23,
          resetsAt: resetsAt,
        ),
      ]);
      await pumpEventQueue();

      currentTime = currentTime.add(const Duration(seconds: 1));
      await service.ingestPassiveUsage(HarnessId.claudeCode, [
        UsageLimitWindow(
          id: 'current-session',
          durationMinutes: 300,
          usedFraction: 0.24,
          resetsAt: resetsAt,
        ),
      ]);
      await pumpEventQueue();

      expect(snapshotRepo.saved, hasLength(2));
      expect(emitted, hasLength(2));
    });

    test('triggers threshold detector immediately on band change and '
        'suppresses repeat within throttle window', () async {
      harnessService.setInfo(readyInfo(HarnessId.claudeCode));
      final detector = createDetector();
      final crossings = <UsageLimitThresholdCrossed>[];
      final sub = detector.crossings.listen(crossings.add);
      addTearDown(sub.cancel);

      final service = createService(
        probes: [_FakeProbe(HarnessId.claudeCode)],
        detector: detector,
      );
      final resetsAt = currentTime.add(const Duration(hours: 4));

      await service.ingestPassiveUsage(HarnessId.claudeCode, [
        UsageLimitWindow(
          id: 'current-session',
          durationMinutes: 300,
          usedFraction: 0.696,
          resetsAt: resetsAt,
        ),
      ]);
      await pumpEventQueue();
      expect(crossings, isEmpty);
      expect(snapshotRepo.saved, hasLength(1));

      // 0.696 -> 0.700 keeps rounded % at 70, but crosses the 70% band.
      currentTime = currentTime.add(const Duration(seconds: 1));
      await service.ingestPassiveUsage(HarnessId.claudeCode, [
        UsageLimitWindow(
          id: 'current-session',
          durationMinutes: 300,
          usedFraction: 0.700,
          resetsAt: resetsAt,
        ),
      ]);
      await pumpEventQueue();
      expect(crossings, hasLength(1));
      expect(crossings.single.threshold, 70);
      expect(snapshotRepo.saved, hasLength(2));

      // Repeat 0.700 within 30s gives no new crossing and no save.
      currentTime = currentTime.add(const Duration(seconds: 5));
      await service.ingestPassiveUsage(HarnessId.claudeCode, [
        UsageLimitWindow(
          id: 'current-session',
          durationMinutes: 300,
          usedFraction: 0.700,
          resetsAt: resetsAt,
        ),
      ]);
      await pumpEventQueue();
      expect(crossings, hasLength(1));
      expect(snapshotRepo.saved, hasLength(2));
    });

    test('is a no-op after dispose', () async {
      final service = createService(probes: [_FakeProbe(HarnessId.claudeCode)]);
      await service.dispose();

      await service.ingestPassiveUsage(HarnessId.claudeCode, [
        UsageLimitWindow(
          id: 'current-session',
          durationMinutes: 300,
          usedFraction: 0.5,
          resetsAt: currentTime.add(const Duration(hours: 4)),
        ),
      ]);
      expect(snapshotRepo.saved, isEmpty);
    });

    test('does not emit duplicate threshold crossing when probe (resetText) is '
        'followed by passive ingest (resetsAt) in the same band', () async {
      harnessService.setInfo(readyInfo(HarnessId.claudeCode));
      final detector = createDetector();
      final crossings = <UsageLimitThresholdCrossed>[];
      final sub = detector.crossings.listen(crossings.add);
      addTearDown(sub.cancel);

      final probe = _FakeProbe(
        HarnessId.claudeCode,
        onProbe: () async => const Success([
          UsageLimitGroup(
            windows: [
              UsageLimitWindow(
                id: 'current-session',
                durationMinutes: 300,
                usedFraction: 0.75,
                resetText: '3pm (UTC)',
              ),
            ],
          ),
        ]),
      );
      final service = createService(probes: [probe], detector: detector);

      await service.read();
      await pumpEventQueue();
      expect(crossings.map((c) => c.threshold), [70]);

      final resetsAt = currentTime.add(const Duration(hours: 3));
      // Unchanged fraction (not significant) transitions key to resetsAt.
      currentTime = currentTime.add(const Duration(seconds: 1));
      await service.ingestPassiveUsage(HarnessId.claudeCode, [
        UsageLimitWindow(
          id: 'current-session',
          durationMinutes: 300,
          usedFraction: 0.75,
          resetsAt: resetsAt,
        ),
      ]);
      await pumpEventQueue();
      expect(crossings.map((c) => c.threshold), [70]);

      // Subsequent rounded-% change in the same band must not re-emit 70.
      currentTime = currentTime.add(const Duration(seconds: 1));
      await service.ingestPassiveUsage(HarnessId.claudeCode, [
        UsageLimitWindow(
          id: 'current-session',
          durationMinutes: 300,
          usedFraction: 0.76,
          resetsAt: resetsAt,
        ),
      ]);
      await pumpEventQueue();
      expect(crossings.map((c) => c.threshold), [70]);

      // Rising into the next band (90%) still emits once.
      currentTime = currentTime.add(const Duration(seconds: 1));
      await service.ingestPassiveUsage(HarnessId.claudeCode, [
        UsageLimitWindow(
          id: 'current-session',
          durationMinutes: 300,
          usedFraction: 0.91,
          resetsAt: resetsAt,
        ),
      ]);
      await pumpEventQueue();
      expect(crossings.map((c) => c.threshold), [70, 90]);
    });

    test(
      'does not emit duplicate threshold crossing when passive ingest '
      '(resetsAt) is followed by probe (resetText) in the same cycle',
      () async {
        harnessService.setInfo(readyInfo(HarnessId.claudeCode));
        final detector = createDetector();
        final crossings = <UsageLimitThresholdCrossed>[];
        final sub = detector.crossings.listen(crossings.add);
        addTearDown(sub.cancel);

        var probeResetText = '3pm (UTC)';
        final probe = _FakeProbe(
          HarnessId.claudeCode,
          onProbe: () async => Success([
            UsageLimitGroup(
              windows: [
                UsageLimitWindow(
                  id: 'current-session',
                  durationMinutes: 300,
                  usedFraction: 0.76,
                  resetText: probeResetText,
                ),
              ],
            ),
          ]),
        );
        final service = createService(probes: [probe], detector: detector);

        final resetsAt = currentTime.add(const Duration(hours: 3));
        await service.ingestPassiveUsage(HarnessId.claudeCode, [
          UsageLimitWindow(
            id: 'current-session',
            durationMinutes: 300,
            usedFraction: 0.75,
            resetsAt: resetsAt,
          ),
        ]);
        await pumpEventQueue();
        expect(crossings.map((c) => c.threshold), [70]);

        // Next probe returns text-only window before resetsAt: carries resetsAt
        // and does not emit a duplicate 70 crossing.
        currentTime = currentTime.add(const Duration(minutes: 1));
        await service.refreshHarness(HarnessId.claudeCode);
        await pumpEventQueue();
        expect(crossings.map((c) => c.threshold), [70]);

        final report =
            (await service.read() as Success<HarnessUsageReport>).value;
        expect(
          report.harnesses.single.groups.single.windows.single.resetsAt,
          resetsAt,
        );

        // Once resetsAt has passed, the expired timestamp is not carried and a
        // new cycle can emit 70 again.
        currentTime = resetsAt.add(const Duration(minutes: 1));
        probeResetText = '8pm (UTC)';
        await service.refreshHarness(HarnessId.claudeCode);
        await pumpEventQueue();
        expect(crossings.map((c) => c.threshold), [70, 70]);
      },
    );
  });
}

final class _FakeSnapshotRepository implements UsageSnapshotRepository {
  final Map<HarnessId, HarnessUsage> _store = {};
  final List<HarnessUsage> saved = [];
  final List<HarnessId> deleted = [];
  Failure? loadFailure;

  void seed(List<HarnessUsage> usages) {
    for (final u in usages) {
      _store[u.harnessId] = u;
    }
  }

  @override
  Future<Result<List<HarnessUsage>>> loadAll() async {
    if (loadFailure != null) return FailureResult(loadFailure!);
    return Success(_store.values.toList());
  }

  @override
  Future<Result<void>> save(HarnessUsage usage) async {
    _store[usage.harnessId] = usage;
    saved.add(usage);
    return const Success<void>(null);
  }

  @override
  Future<Result<void>> delete(HarnessId harnessId) async {
    _store.remove(harnessId);
    deleted.add(harnessId);
    return const Success<void>(null);
  }
}

final class _FakeProbe extends HarnessUsageProbe {
  new(this.harnessId, {this.onProbe})
    : super(executableLocator: _NoopLocator());

  @override
  final HarnessId harnessId;

  final Future<Result<List<UsageLimitGroup>>> Function()? onProbe;
  int calls = 0;
  String? lastOverride;
  String? lastExecutablePath;

  @override
  String get executableName => harnessId.wireName;

  @override
  Future<Result<List<UsageLimitGroup>>> probe({
    String? executableOverride,
    String? executablePath,
  }) {
    calls++;
    lastOverride = executableOverride;
    lastExecutablePath = executablePath;
    return onProbe?.call() ?? Future.value(const Success([]));
  }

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

  void emitStatus(HarnessInfo info) {
    _cache[info.id] = info;
    if (!_statusUpdates.isClosed) {
      _statusUpdates.add(info);
    }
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
