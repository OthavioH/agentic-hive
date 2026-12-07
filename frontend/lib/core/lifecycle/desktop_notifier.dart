import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'desktop_notifier.g.dart';

/// Where a click on a desktop notification should take the user.
@immutable
sealed class NotificationTarget {
  /// Creates a [NotificationTarget].
  const new();

  /// Parses a plugin payload; returns `null` for `null` or unknown payloads.
  static NotificationTarget? fromPayload(String? payload) => switch (payload) {
    UsageLimitsNotificationTarget._payload =>
      const UsageLimitsNotificationTarget(),
    final String p
        when p.startsWith(RunNotificationTarget._prefix) &&
            p.length > RunNotificationTarget._prefix.length =>
      RunNotificationTarget(p.substring(RunNotificationTarget._prefix.length)),
    final String p
        when p.startsWith(ChatNotificationTarget._prefix) &&
            p.length > ChatNotificationTarget._prefix.length =>
      ChatNotificationTarget(
        p.substring(ChatNotificationTarget._prefix.length),
      ),
    _ => null,
  };

  /// Plugin payload string for this target.
  String toPayload();
}

/// Opens the Overview screen for usage-limit notifications.
final class UsageLimitsNotificationTarget extends NotificationTarget {
  /// Creates a [UsageLimitsNotificationTarget].
  const new();

  static const _payload = 'usage-limits';

  @override
  String toPayload() => _payload;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is UsageLimitsNotificationTarget;

  @override
  int get hashCode => runtimeType.hashCode;
}

/// Opens the run detail screen for [runId].
final class RunNotificationTarget extends NotificationTarget {
  /// Creates a [RunNotificationTarget] for [runId].
  const new(this.runId);

  static const _prefix = 'run:';

  /// Identifier of the target run.
  final String runId;

  @override
  String toPayload() => '$_prefix$runId';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RunNotificationTarget && other.runId == runId;

  @override
  int get hashCode => runId.hashCode;
}

/// Opens the chat screen for [chatId].
final class ChatNotificationTarget extends NotificationTarget {
  /// Creates a [ChatNotificationTarget] for [chatId].
  const new(this.chatId);

  static const _prefix = 'chat:';

  /// Identifier of the target chat.
  final String chatId;

  @override
  String toPayload() => '$_prefix$chatId';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChatNotificationTarget && other.chatId == chatId;

  @override
  int get hashCode => chatId.hashCode;
}

/// OS-abstracted desktop notifications (ADR 0012).
abstract interface class DesktopNotifier {
  /// Shows one OS notification.
  ///
  /// [openLabel] is the localized default-action name (used on Linux).
  /// When [silent] is `true`, the OS sound is muted on Windows, Linux, and
  /// macOS. [target] is encoded as the notification payload so clicks can route
  /// via [activations].
  Future<void> show({
    required String title,
    required String body,
    required String openLabel,
    bool silent = false,
    NotificationTarget? target,
  });

  /// Emits the clicked notification's [NotificationTarget], or `null` when it
  /// had none or the payload is unrecognized.
  Stream<NotificationTarget?> get activations;

  /// Releases stream resources.
  Future<void> dispose();
}

/// [DesktopNotifier] backed by `flutter_local_notifications`.
///
/// Initialization is deferred until the first [show] call so widget tests that
/// construct this service without showing a notification do not touch platform
/// channels.
final class LocalNotificationsDesktopNotifier implements DesktopNotifier {
  /// Creates a [LocalNotificationsDesktopNotifier].
  new({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const _windowsGuid = 'b5b49b72-7c9c-4e1e-9a4e-3d5c8c7f1a2b';

  final FlutterLocalNotificationsPlugin _plugin;
  final StreamController<NotificationTarget?> _activations =
      StreamController<NotificationTarget?>.broadcast();
  Future<bool?>? _init;
  int _nextId = 1;
  bool _disposed = false;

  @override
  Stream<NotificationTarget?> get activations => _activations.stream;

  Future<bool?> _ensureInitialized(String openLabel) {
    return _init ??= _plugin
        .initialize(
          settings: InitializationSettings(
            windows: const WindowsInitializationSettings(
              appName: 'Agentic Hive',
              appUserModelId: 'dev.othavioh.AgenticHive',
              guid: _windowsGuid,
            ),
            linux: LinuxInitializationSettings(defaultActionName: openLabel),
            macOS: const DarwinInitializationSettings(),
          ),
          onDidReceiveNotificationResponse: (response) {
            if (!_activations.isClosed) {
              _activations.add(
                NotificationTarget.fromPayload(response.payload),
              );
            }
          },
        )
        .catchError((Object error, StackTrace stackTrace) {
          debugPrint('Failed to initialize desktop notifications: $error');
          _init = null;
          return false;
        });
  }

  @override
  Future<void> show({
    required String title,
    required String body,
    required String openLabel,
    bool silent = false,
    NotificationTarget? target,
  }) async {
    if (_disposed) return;
    try {
      final initialized = await _ensureInitialized(openLabel);
      if (initialized == false || _disposed) return;
      await _plugin.show(
        id: _nextId++,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          windows: WindowsNotificationDetails(
            audio: silent ? WindowsNotificationAudio.silent() : null,
          ),
          linux: LinuxNotificationDetails(suppressSound: silent),
          macOS: DarwinNotificationDetails(presentSound: silent ? false : null),
        ),
        payload: target?.toPayload(),
      );
    } on Object catch (error, stackTrace) {
      debugPrint('Failed to show desktop notification: $error\n$stackTrace');
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _activations.close();
  }
}

/// Provides the OS-abstracted [DesktopNotifier].
///
/// Tests can override this provider with a fake [DesktopNotifier].
@Riverpod(keepAlive: true)
DesktopNotifier desktopNotifier(Ref ref) {
  final notifier = LocalNotificationsDesktopNotifier();
  ref.onDispose(() => unawaited(notifier.dispose()));
  return notifier;
}

/// Alias for [desktopProvider] matching the [DesktopNotifier] type name.
final DesktopNotifierProvider desktopNotifierProvider = desktopProvider;
