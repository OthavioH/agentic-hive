import 'package:agentic_hive_frontend/core/lifecycle/desktop_notifier.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _ShownCall = ({
  int id,
  String? title,
  String? body,
  NotificationDetails? details,
  String? payload,
});

final class _FakePlugin implements FlutterLocalNotificationsPlugin {
  DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse;
  final List<_ShownCall> shown = <_ShownCall>[];
  bool initializeResult = true;

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
    onDidReceiveBackgroundNotificationResponse,
  }) async {
    this.onDidReceiveNotificationResponse = onDidReceiveNotificationResponse;
    return initializeResult;
  }

  @override
  Future<void> show({
    required int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails,
    String? payload,
  }) async {
    shown.add((
      id: id,
      title: title,
      body: body,
      details: notificationDetails,
      payload: payload,
    ));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('LocalNotificationsDesktopNotifier', () {
    late _FakePlugin plugin;
    late LocalNotificationsDesktopNotifier notifier;

    setUp(() {
      plugin = _FakePlugin();
      notifier = LocalNotificationsDesktopNotifier(plugin: plugin);
    });

    tearDown(() async {
      await notifier.dispose();
    });

    test('silent: true mutes OS sound on Windows, Linux, and macOS', () async {
      await notifier.show(
        title: 'Run finished',
        body: 'Completed',
        openLabel: 'Open',
        silent: true,
      );

      final details = plugin.shown.single.details!;
      expect(details.windows?.audio?.isSilent, isTrue);
      expect(details.linux?.suppressSound, isTrue);
      expect(details.macOS?.presentSound, isFalse);
    });

    test('default silent: false preserves default OS sound behavior', () async {
      await notifier.show(
        title: 'Usage limit',
        body: 'At 90%',
        openLabel: 'Open',
      );

      final details = plugin.shown.single.details!;
      expect(details.windows?.audio, isNull);
      expect(details.linux?.suppressSound, isFalse);
      expect(details.macOS?.presentSound, isNull);
    });

    test('encodes target payload and decodes activations for '
        'RunNotificationTarget', () async {
      final emitted = <NotificationTarget?>[];
      final sub = notifier.activations.listen(emitted.add);
      addTearDown(sub.cancel);

      await notifier.show(
        title: 'Run',
        body: 'Body',
        openLabel: 'Open',
        target: const RunNotificationTarget('run-1'),
      );

      expect(plugin.shown.single.payload, 'run:run-1');

      plugin.onDidReceiveNotificationResponse!(
        const NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotification,
          payload: 'run:run-1',
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(emitted, <NotificationTarget?>[
        const RunNotificationTarget('run-1'),
      ]);
    });

    test('encodes target payload and decodes activations for '
        'UsageLimitsNotificationTarget', () async {
      final emitted = <NotificationTarget?>[];
      final sub = notifier.activations.listen(emitted.add);
      addTearDown(sub.cancel);

      await notifier.show(
        title: 'Usage',
        body: 'Body',
        openLabel: 'Open',
        target: const UsageLimitsNotificationTarget(),
      );

      expect(plugin.shown.single.payload, 'usage-limits');

      plugin.onDidReceiveNotificationResponse!(
        const NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotification,
          payload: 'usage-limits',
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(emitted, <NotificationTarget?>[
        const UsageLimitsNotificationTarget(),
      ]);
    });

    test('emits null for null, unknown, or empty run: payloads', () async {
      final emitted = <NotificationTarget?>[];
      final sub = notifier.activations.listen(emitted.add);
      addTearDown(sub.cancel);

      await notifier.show(title: 'Init', body: 'Body', openLabel: 'Open');

      for (final payload in <String?>[null, 'garbage', 'run:']) {
        plugin.onDidReceiveNotificationResponse!(
          NotificationResponse(
            notificationResponseType:
                NotificationResponseType.selectedNotification,
            payload: payload,
          ),
        );
      }
      await Future<void>.delayed(Duration.zero);

      expect(emitted, <NotificationTarget?>[null, null, null]);
    });

    test(
      'after dispose, show does nothing and callback does not throw',
      () async {
        await notifier.show(title: 'Init', body: 'Body', openLabel: 'Open');
        expect(plugin.shown, hasLength(1));

        await notifier.dispose();

        await notifier.show(
          title: 'After dispose',
          body: 'Ignored',
          openLabel: 'Open',
        );
        expect(plugin.shown, hasLength(1));

        expect(
          () => plugin.onDidReceiveNotificationResponse!(
            const NotificationResponse(
              notificationResponseType:
                  NotificationResponseType.selectedNotification,
              payload: 'usage-limits',
            ),
          ),
          returnsNormally,
        );
      },
    );

    test('ChatNotificationTarget round-trips payload and rejects empty id', () {
      const target = ChatNotificationTarget('chat-1');
      expect(target.toPayload(), 'chat:chat-1');
      expect(NotificationTarget.fromPayload('chat:chat-1'), target);
      expect(NotificationTarget.fromPayload('chat:'), isNull);
    });
  });
}
