import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'desktop_notifier.g.dart';

/// OS-abstracted desktop notifications (ADR 0012).
abstract interface class DesktopNotifier {
  /// Shows one OS notification. [openLabel] is the localized default-action
  /// name (used on Linux).
  Future<void> show({
    required String title,
    required String body,
    required String openLabel,
  });

  /// Emits once each time the user clicks a notification shown by this app.
  Stream<void> get activations;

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
  final StreamController<void> _activations =
      StreamController<void>.broadcast();
  Future<bool?>? _init;
  int _nextId = 1;
  bool _disposed = false;

  @override
  Stream<void> get activations => _activations.stream;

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
          onDidReceiveNotificationResponse: (_) {
            if (!_activations.isClosed) {
              _activations.add(null);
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
  }) async {
    if (_disposed) return;
    try {
      final initialized = await _ensureInitialized(openLabel);
      if (initialized == false || _disposed) return;
      await _plugin.show(
        id: _nextId++,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          windows: WindowsNotificationDetails(),
          linux: LinuxNotificationDetails(),
          macOS: DarwinNotificationDetails(),
        ),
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
