import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'notification_sound_player.g.dart';

/// Run-activity notification sounds (ADR 0038).
enum NotificationSound {
  /// Played when a workflow run finishes with success.
  runSucceeded('assets/sounds/run_succeeded.mp3'),

  /// Played when a workflow run fails.
  runFailed('assets/sounds/run_failed.mp3'),

  /// Played when a workflow run pauses to ask the human.
  humanAsked('assets/sounds/human_asked.mp3');

  /// Creates a [NotificationSound] with its bundled [assetPath].
  new(this.assetPath);

  /// Flutter asset path for this sound.
  final String assetPath;
}

/// OS-abstracted notification sound playback (ADR 0012).
abstract interface class NotificationSoundPlayer {
  /// Plays [sound], stopping any notification sound still playing.
  ///
  /// Never throws.
  Future<void> play(NotificationSound sound);

  /// Releases audio engine resources.
  Future<void> dispose();
}

/// Thin seam over the native audio engine so playback logic is unit-testable.
abstract interface class NotificationAudioEngine {
  /// Initializes the audio engine.
  Future<void> init();

  /// Loads (cached per asset) and starts [assetPath], returning a voice handle.
  Future<Object> play(String assetPath);

  /// Stops a previously started voice [handle].
  Future<void> stop(Object handle);

  /// Releases all loaded assets and deinitializes the audio engine.
  Future<void> dispose();
}

/// [NotificationAudioEngine] backed by `flutter_soloud`.
final class SoLoudNotificationAudioEngine implements NotificationAudioEngine {
  final Map<String, AudioSource> _sources = <String, AudioSource>{};

  @override
  Future<void> init() => SoLoud.instance.init();

  @override
  Future<Object> play(String assetPath) async {
    final source = _sources[assetPath] ??= await SoLoud.instance.loadAsset(
      assetPath,
    );
    return SoLoud.instance.play(source).id;
  }

  @override
  Future<void> stop(Object handle) =>
      SoLoud.instance.stop(handle as SoundHandle);

  @override
  Future<void> dispose() async {
    _sources.clear();
    SoLoud.instance.deinit();
  }
}

/// [NotificationSoundPlayer] backed by a [NotificationAudioEngine].
///
/// Initialization is deferred until the first [play] call so widget tests that
/// construct this service without playing a sound never touch native audio.
final class SoLoudNotificationSoundPlayer implements NotificationSoundPlayer {
  /// Creates a [SoLoudNotificationSoundPlayer].
  new({NotificationAudioEngine? engine})
    : _engine = engine ?? SoLoudNotificationAudioEngine();

  final NotificationAudioEngine _engine;
  Future<void>? _init;
  Future<void> _queue = Future<void>.value();
  Object? _active;
  bool _disposed = false;

  @override
  Future<void> play(NotificationSound sound) {
    if (_disposed) return Future<void>.value();
    return _queue = _queue.then((_) => _play(sound));
  }

  Future<void> _play(NotificationSound sound) async {
    try {
      await (_init ??= _engine.init().catchError((
        Object error,
        StackTrace stackTrace,
      ) {
        _init = null;
        Error.throwWithStackTrace(error, stackTrace);
      }));
      if (_disposed) return;
      final previous = _active;
      _active = null;
      if (previous != null) {
        await _engine.stop(previous);
      }
      if (_disposed) return;
      _active = await _engine.play(sound.assetPath);
    } on Object catch (error, stackTrace) {
      debugPrint(
        'Failed to play notification sound ${sound.name}: '
        '$error\n$stackTrace',
      );
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _queue;
    if (_init == null) return;
    try {
      await _engine.dispose();
    } on Object catch (error, stackTrace) {
      debugPrint(
        'Failed to dispose notification sound player: $error\n$stackTrace',
      );
    }
  }
}

/// Provides the OS-abstracted [NotificationSoundPlayer].
///
/// Tests can override this provider with a fake [NotificationSoundPlayer].
@Riverpod(keepAlive: true)
NotificationSoundPlayer notificationSoundPlayer(Ref ref) {
  final player = SoLoudNotificationSoundPlayer();
  ref.onDispose(() => unawaited(player.dispose()));
  return player;
}
