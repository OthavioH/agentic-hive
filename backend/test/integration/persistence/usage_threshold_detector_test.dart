import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_backend/src/data/harnesses/drift_usage_limit_announcement_repository.dart';
import 'package:agentic_hive_backend/src/db/app_database.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/usage_threshold_detector.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

import 'support/persistence_harness.dart';

void main() {
  late File dbFile;
  late AppDatabase db;
  late UsageThresholdDetector detector;
  late List<UsageLimitThresholdCrossed> crossings;
  late StreamSubscription<UsageLimitThresholdCrossed> sub;
  late DateTime currentTime;

  setUp(() {
    final dir = createTestDir();
    dbFile = databaseFileIn(dir);
    db = AppDatabase.open(dbFile);
    addTearDown(db.close);

    currentTime = DateTime.utc(2026, 12, 4, 12);
    final repo = DriftUsageLimitAnnouncementRepository(
      db,
      now: () => currentTime,
    );
    detector = UsageThresholdDetector(repository: repo, now: () => currentTime);
    crossings = <UsageLimitThresholdCrossed>[];
    sub = detector.crossings.listen(crossings.add);
  });

  tearDown(() async {
    await sub.cancel();
    await detector.dispose();
  });

  HarnessUsage usageFor({
    HarnessId harnessId = HarnessId.antigravity,
    List<UsageLimitGroup>? groups,
  }) => HarnessUsage(
    harnessId: harnessId,
    checkedAt: currentTime,
    groups:
        groups ??
        [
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
        ],
  );

  group('UsageThresholdDetector', () {
    test(
      '0.75 emits a single 70 and repeats on same resetsAt emit nothing',
      () async {
        await detector.check(usageFor());
        await Future<void>.delayed(Duration.zero);

        expect(crossings, hasLength(1));
        expect(crossings.single.threshold, 70);
        expect(crossings.single.harnessId, HarnessId.antigravity);
        expect(crossings.single.windowId, 'gemini-5h');
        expect(crossings.single.groupName, 'Gemini Models');
        expect(crossings.single.durationMinutes, 300);
        expect(crossings.single.usedFraction, 0.75);

        await detector.check(usageFor());
        await Future<void>.delayed(Duration.zero);
        expect(crossings, hasLength(1));
      },
    );

    test('0.70 boundary emits 70 and 0.69 emits nothing', () async {
      final reset = currentTime.add(const Duration(hours: 2));
      await detector.check(
        usageFor(
          groups: [
            UsageLimitGroup(
              windows: [
                UsageLimitWindow(
                  id: 'below',
                  durationMinutes: 60,
                  usedFraction: 0.69,
                  resetsAt: reset,
                ),
                UsageLimitWindow(
                  id: 'exact',
                  durationMinutes: 60,
                  usedFraction: 0.70,
                  resetsAt: reset,
                ),
              ],
            ),
          ],
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(crossings, hasLength(1));
      expect(crossings.single.windowId, 'exact');
      expect(crossings.single.threshold, 70);
    });

    test('0.95 in one check emits only 90 and stores 90', () async {
      final reset = currentTime.add(const Duration(hours: 2));
      await detector.check(
        usageFor(
          groups: [
            UsageLimitGroup(
              windows: [
                UsageLimitWindow(
                  id: 'w1',
                  durationMinutes: 300,
                  usedFraction: 0.95,
                  resetsAt: reset,
                ),
              ],
            ),
          ],
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(crossings, hasLength(1));
      expect(crossings.single.threshold, 90);

      // Lower fraction on same cycle emits nothing.
      await detector.check(
        usageFor(
          groups: [
            UsageLimitGroup(
              windows: [
                UsageLimitWindow(
                  id: 'w1',
                  durationMinutes: 300,
                  usedFraction: 0.75,
                  resetsAt: reset,
                ),
              ],
            ),
          ],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(crossings, hasLength(1));

      // Crossing 1.0 afterwards emits 100.
      await detector.check(
        usageFor(
          groups: [
            UsageLimitGroup(
              windows: [
                UsageLimitWindow(
                  id: 'w1',
                  durationMinutes: 300,
                  usedFraction: 1,
                  resetsAt: reset,
                ),
              ],
            ),
          ],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(crossings, hasLength(2));
      expect(crossings.last.threshold, 100);
    });

    test('1.2 emits 100', () async {
      await detector.check(
        usageFor(
          groups: [
            UsageLimitGroup(
              windows: [
                UsageLimitWindow(
                  id: 'w1',
                  durationMinutes: 300,
                  usedFraction: 1.2,
                  resetsAt: currentTime.add(const Duration(hours: 2)),
                ),
              ],
            ),
          ],
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(crossings, hasLength(1));
      expect(crossings.single.threshold, 100);
    });

    test('a new resetsAt emits 70 again', () async {
      final firstReset = currentTime.add(const Duration(hours: 2));
      final secondReset = currentTime.add(const Duration(hours: 7));

      await detector.check(
        usageFor(
          groups: [
            UsageLimitGroup(
              windows: [
                UsageLimitWindow(
                  id: 'w1',
                  durationMinutes: 300,
                  usedFraction: 0.75,
                  resetsAt: firstReset,
                ),
              ],
            ),
          ],
        ),
      );
      await detector.check(
        usageFor(
          groups: [
            UsageLimitGroup(
              windows: [
                UsageLimitWindow(
                  id: 'w1',
                  durationMinutes: 300,
                  usedFraction: 0.75,
                  resetsAt: secondReset,
                ),
              ],
            ),
          ],
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(crossings, hasLength(2));
      expect(crossings[0].resetsAt, firstReset);
      expect(crossings[1].resetsAt, secondReset);
    });

    test('persists announcements across database reopen', () async {
      final reset = currentTime.add(const Duration(hours: 2));
      await detector.check(
        usageFor(
          groups: [
            UsageLimitGroup(
              windows: [
                UsageLimitWindow(
                  id: 'w1',
                  durationMinutes: 300,
                  usedFraction: 0.75,
                  resetsAt: reset,
                ),
              ],
            ),
          ],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(crossings, hasLength(1));

      await sub.cancel();
      await detector.dispose();
      await db.close();

      db = AppDatabase.open(dbFile);
      addTearDown(db.close);
      detector = UsageThresholdDetector(
        repository: DriftUsageLimitAnnouncementRepository(
          db,
          now: () => currentTime,
        ),
        now: () => currentTime,
      );
      final reopenedCrossings = <UsageLimitThresholdCrossed>[];
      sub = detector.crossings.listen(reopenedCrossings.add);

      await detector.check(
        usageFor(
          groups: [
            UsageLimitGroup(
              windows: [
                UsageLimitWindow(
                  id: 'w1',
                  durationMinutes: 300,
                  usedFraction: 0.75,
                  resetsAt: reset,
                ),
              ],
            ),
          ],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(reopenedCrossings, isEmpty);
    });

    test('uses resetText as cycle key when resetsAt is null', () async {
      await detector.check(
        usageFor(
          groups: [
            const UsageLimitGroup(
              windows: [
                UsageLimitWindow(
                  id: 'w1',
                  durationMinutes: 300,
                  usedFraction: 0.75,
                  resetText: 'Dec 2, 2:50pm',
                ),
              ],
            ),
          ],
        ),
      );
      await detector.check(
        usageFor(
          groups: [
            const UsageLimitGroup(
              windows: [
                UsageLimitWindow(
                  id: 'w1',
                  durationMinutes: 300,
                  usedFraction: 0.75,
                  resetText: 'Dec 2, 2:50pm',
                ),
              ],
            ),
          ],
        ),
      );
      await detector.check(
        usageFor(
          groups: [
            const UsageLimitGroup(
              windows: [
                UsageLimitWindow(
                  id: 'w1',
                  durationMinutes: 300,
                  usedFraction: 0.75,
                  resetText: 'Dec 2, 7:50pm',
                ),
              ],
            ),
          ],
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(crossings, hasLength(2));
    });

    test('two windows crossing in one check emit two events', () async {
      final reset = currentTime.add(const Duration(hours: 2));
      await detector.check(
        usageFor(
          groups: [
            UsageLimitGroup(
              name: 'Group A',
              windows: [
                UsageLimitWindow(
                  id: 'a-5h',
                  durationMinutes: 300,
                  usedFraction: 0.75,
                  resetsAt: reset,
                ),
              ],
            ),
            UsageLimitGroup(
              name: 'Group B',
              windows: [
                UsageLimitWindow(
                  id: 'b-7d',
                  durationMinutes: 10080,
                  usedFraction: 0.92,
                  resetsAt: reset,
                ),
              ],
            ),
          ],
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(crossings, hasLength(2));
      expect(crossings[0].groupName, 'Group A');
      expect(crossings[0].durationMinutes, 300);
      expect(crossings[0].threshold, 70);
      expect(crossings[1].groupName, 'Group B');
      expect(crossings[1].durationMinutes, 10080);
      expect(crossings[1].threshold, 90);
    });

    test('prunes rows whose resetsAt is before now on next check', () async {
      final pastReset = currentTime.add(const Duration(minutes: 10));
      await detector.check(
        usageFor(
          groups: [
            UsageLimitGroup(
              windows: [
                UsageLimitWindow(
                  id: 'w1',
                  durationMinutes: 300,
                  usedFraction: 0.75,
                  resetsAt: pastReset,
                ),
              ],
            ),
          ],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(crossings, hasLength(1));

      // Advance past pastReset and run another check with no crossing windows.
      currentTime = pastReset.add(const Duration(minutes: 1));
      await detector.check(usageFor(groups: const []));

      final rows = await selectFromFile(
        dbFile,
        'SELECT * FROM usage_limit_announcements',
      );
      expect(rows, isEmpty);
    });

    test(
      'repository failure logs warning, never throws and emits nothing',
      () async {
        await db.close();

        await expectLater(detector.check(usageFor()), completes);
        await Future<void>.delayed(Duration.zero);
        expect(crossings, isEmpty);
      },
    );
  });
}
