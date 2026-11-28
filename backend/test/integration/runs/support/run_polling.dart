import 'dart:async';

import 'package:test/test.dart';

import '../../http/support/harness.dart';

/// Polls [condition] until it returns `true`, or fails after [timeout].
Future<void> pollUntil(
  FutureOr<bool> Function() condition, {
  Duration timeout = ioTimeout,
  Duration interval = const Duration(milliseconds: 50),
  String? reason,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (await condition()) return;
    await Future<void>.delayed(interval);
  }
  fail(reason ?? 'Condition was not met within $timeout.');
}

/// Polls `GET /api/v1/runs/$runId` until its status is no longer `preparing`,
/// returning the final JSON body.
Future<Map<String, Object?>> waitUntilNotPreparing(
  SocketHttpClient http,
  String runId, {
  Duration timeout = ioTimeout,
}) async {
  final deadline = DateTime.now().add(timeout);
  Map<String, Object?>? last;
  while (DateTime.now().isBefore(deadline)) {
    final res = await http.get('/api/v1/runs/$runId');
    if (res.statusCode == 200) {
      last = res.json;
      if (last['status'] != 'preparing') return last;
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  fail(
    'Run "$runId" stayed in preparing for $timeout '
    '(last status: ${last?['status']}).',
  );
}

/// Polls `GET /api/v1/runs/$runId` until its status is in [statuses],
/// returning the matching JSON body.
Future<Map<String, Object?>> waitUntilRunStatus(
  SocketHttpClient http,
  String runId,
  Set<String> statuses, {
  Duration timeout = ioTimeout,
}) async {
  final deadline = DateTime.now().add(timeout);
  String? lastStatus;
  while (DateTime.now().isBefore(deadline)) {
    final res = await http.get('/api/v1/runs/$runId');
    expect(res.statusCode, 200);
    lastStatus = res.json['status'] as String?;
    if (lastStatus != null && statuses.contains(lastStatus)) {
      return res.json;
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  fail(
    'Run "$runId" did not reach any of $statuses within $timeout '
    '(last status: $lastStatus).',
  );
}
