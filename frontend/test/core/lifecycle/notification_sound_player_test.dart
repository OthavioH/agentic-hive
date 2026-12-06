import 'dart:async';
import 'dart:io';

import 'package:agentic_hive_frontend/core/lifecycle/notification_sound_player.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeNotificationAudioEngine implements NotificationAudioEngine {
  final List<String> log = <String>[];
  int _nextHandle = 1;

  bool failInit = false;
  bool failPlay = false;
  bool failStop = false;
  bool failDispose = false;
  Completer<void>? playGate;

  @override
  Future<void> init() async {
    log.add('init');
    if (failInit) throw StateError('init failed');
  }

  @override
  Future<Object> play(String assetPath) async {
    if (playGate != null) {
      await playGate!.future;
    }
    log.add('play:$assetPath');
    if (failPlay) throw StateError('play failed');
    return _nextHandle++;
  }

  @override
  Future<void> stop(Object handle) async {
    log.add('stop:$handle');
    if (failStop) throw StateError('stop failed');
  }

  @override
  Future<void> dispose() async {
    log.add('dispose');
    if (failDispose) throw StateError('dispose failed');
  }
}

final class _FakeNotificationSoundPlayer implements NotificationSoundPlayer {
  @override
  Future<void> play(NotificationSound sound) async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  group('SoLoudNotificationSoundPlayer', () {
    late _FakeNotificationAudioEngine engine;
    late SoLoudNotificationSoundPlayer player;
    late DebugPrintCallback originalDebugPrint;
    late List<String> logs;

    setUp(() {
      engine = _FakeNotificationAudioEngine();
      player = SoLoudNotificationSoundPlayer(engine: engine);
      originalDebugPrint = debugPrint;
      logs = <String>[];
      debugPrint = (message, {wrapWidth}) {
        if (message != null) logs.add(message);
      };
    });

    tearDown(() {
      debugPrint = originalDebugPrint;
    });

    test('maps every NotificationSound to an existing asset file', () async {
      expect(
        NotificationSound.runSucceeded.assetPath,
        'assets/sounds/run_succeeded.mp3',
      );
      expect(
        NotificationSound.runFailed.assetPath,
        'assets/sounds/run_failed.mp3',
      );
      expect(
        NotificationSound.humanAsked.assetPath,
        'assets/sounds/human_asked.mp3',
      );

      for (final sound in NotificationSound.values) {
        expect(File(sound.assetPath).existsSync(), isTrue);
        await player.play(sound);
      }

      expect(engine.log, <String>[
        'init',
        'play:assets/sounds/run_succeeded.mp3',
        'stop:1',
        'play:assets/sounds/run_failed.mp3',
        'stop:2',
        'play:assets/sounds/human_asked.mp3',
      ]);
    });

    test('initializes lazily on first play and only once', () async {
      await player.dispose();
      expect(engine.log, isEmpty);

      final activePlayer = SoLoudNotificationSoundPlayer(engine: engine);
      await activePlayer.play(NotificationSound.runSucceeded);
      await activePlayer.play(NotificationSound.runSucceeded);

      expect(engine.log.where((entry) => entry == 'init'), hasLength(1));
    });

    test('stops active sound before playing the next one', () async {
      await player.play(NotificationSound.runSucceeded);
      await player.play(NotificationSound.runFailed);

      expect(engine.log, <String>[
        'init',
        'play:assets/sounds/run_succeeded.mp3',
        'stop:1',
        'play:assets/sounds/run_failed.mp3',
      ]);

      engine.log.clear();
      final gate = Completer<void>();
      engine.playGate = gate;

      final first = player.play(NotificationSound.humanAsked);
      final second = player.play(NotificationSound.runSucceeded);
      gate.complete();
      await Future.wait(<Future<void>>[first, second]);

      expect(engine.log, <String>[
        'stop:2',
        'play:assets/sounds/human_asked.mp3',
        'stop:3',
        'play:assets/sounds/run_succeeded.mp3',
      ]);
    });

    test('catches init failure, logs it, and retries on next play', () async {
      engine.failInit = true;
      await player.play(NotificationSound.runSucceeded);

      expect(engine.log, <String>['init']);
      expect(logs, isNotEmpty);

      engine.failInit = false;
      await player.play(NotificationSound.runFailed);

      expect(engine.log, <String>[
        'init',
        'init',
        'play:assets/sounds/run_failed.mp3',
      ]);
    });

    test('catches playback failure and skips stop on next play', () async {
      engine.failPlay = true;
      await player.play(NotificationSound.runSucceeded);

      expect(engine.log, <String>[
        'init',
        'play:assets/sounds/run_succeeded.mp3',
      ]);
      expect(logs, isNotEmpty);

      engine.failPlay = false;
      await player.play(NotificationSound.runFailed);

      expect(engine.log, <String>[
        'init',
        'play:assets/sounds/run_succeeded.mp3',
        'play:assets/sounds/run_failed.mp3',
      ]);
    });

    test('catches stop failure and logs it without throwing', () async {
      await player.play(NotificationSound.runSucceeded);
      engine.failStop = true;

      await player.play(NotificationSound.runFailed);

      expect(engine.log, <String>[
        'init',
        'play:assets/sounds/run_succeeded.mp3',
        'stop:1',
      ]);
      expect(logs, isNotEmpty);
    });

    test(
      'dispose is idempotent, ignores later plays, and logs errors',
      () async {
        await player.play(NotificationSound.runSucceeded);
        engine.failDispose = true;

        await player.dispose();
        await player.dispose();
        await player.play(NotificationSound.runFailed);

        expect(engine.log, <String>[
          'init',
          'play:assets/sounds/run_succeeded.mp3',
          'dispose',
        ]);
        expect(logs, isNotEmpty);
      },
    );
  });

  group('notificationSoundPlayerProvider', () {
    test('can be overridden in tests', () {
      final fake = _FakeNotificationSoundPlayer();
      final container = ProviderContainer.test(
        overrides: [notificationSoundPlayerProvider.overrideWithValue(fake)],
      );

      expect(container.read(notificationSoundPlayerProvider), same(fake));
    });

    test('provides SoLoudNotificationSoundPlayer and disposes cleanly', () {
      final container = ProviderContainer.test();

      final player = container.read(notificationSoundPlayerProvider);
      expect(player, isA<SoLoudNotificationSoundPlayer>());

      container.dispose();
    });
  });
}
