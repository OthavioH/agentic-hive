import 'dart:convert';
import 'dart:io';

import 'package:acp_client/acp_client.dart';
import 'package:test/test.dart';

import 'acp_capture.dart';

/// One decoded fixture line: `direction` plus the JSON-RPC `message`.
typedef _Entry = ({String direction, Map<String, Object?> message});

_Entry _decode(String line) {
  final json = jsonDecode(line) as Map<String, Object?>;
  return (
    direction: json['direction']! as String,
    message: json['message']! as Map<String, Object?>,
  );
}

void main() {
  group('real ACP captures', () {
    final files = Directory('test/fixtures/acp/captures')
        .listSync()
        .whereType<File>()
        .toList();

    test('exist', () => expect(files, isNotEmpty));

    for (final file in files) {
      test('${file.uri.pathSegments.last} is sanitized and parses', () {
        final text = file.readAsStringSync();
        expect(
          text,
          isNot(
            matches(
              RegExp(
                r'[\\/](Users|home|AppData)[\\/]|https?://|\w@\w+\.\w',
                caseSensitive: false,
              ),
            ),
          ),
        );
        for (final line in text.trim().split('\n')) {
          final entry = _decode(line);
          expect(entry.direction, anyOf('incoming', 'outgoing'));
          expect(entry.message['jsonrpc'], '2.0');
          if (entry.message['method'] == 'session/update') {
            AcpSessionUpdate.fromParams(
              entry.message['params']! as Map<String, Object?>,
            );
          }
        }
      });
    }
  });

  for (final harness in acpFixtureHarnesses) {
    group('ACP fixture $harness', () {
      late List<String> lines;
      late List<_Entry> entries;

      setUpAll(() {
        final file = File(acpFixturePath(harness));
        lines = file.existsSync()
            ? file.readAsLinesSync().where((l) => l.trim().isNotEmpty).toList()
            : const <String>[];
        entries = [for (final line in lines) _decode(line)];
      });

      test('exists and is not empty', () {
        expect(File(acpFixturePath(harness)).existsSync(), isTrue);
        expect(lines, isNotEmpty);
      });

      test('every line is a directed JSON-RPC 2.0 message', () {
        for (final entry in entries) {
          expect(entry.direction, anyOf('incoming', 'outgoing'));
          expect(entry.message['jsonrpc'], '2.0');
        }
      });

      test('every line is already sanitized', () {
        for (final line in lines) {
          expect(
            sanitizeAcpCaptureLine(line, replacements: const {}),
            line,
            reason: 'Line is not sanitized: $line',
          );
        }
      });

      test('every session/update parses to a typed update', () {
        for (final entry in entries) {
          if (entry.message['method'] != 'session/update') continue;
          final params = entry.message['params']! as Map<String, Object?>;

          expect(
            AcpSessionUpdate.fromParams(params),
            isNot(isA<AcpUnknownUpdate>()),
            reason: 'Unknown update: ${jsonEncode(params)}',
          );
        }
      });

      test('every agent request parses, and permissions are typed', () {
        for (final entry in entries) {
          final method = entry.message['method'];
          if (entry.direction != 'incoming' || method is! String) continue;
          if (!entry.message.containsKey('id')) continue;
          final params = entry.message['params']! as Map<String, Object?>;
          final request = AcpAgentRequest.fromJsonRpc(method, params);

          if (method == 'session/request_permission') {
            expect(request, isA<AcpPermissionRequest>());
          } else {
            expect(request, isNot(isA<AcpOtherRequest>()));
          }
        }
      });

      test('every response is an answer to a request, and parses', () {
        // Requests the client sent, by id.
        final sent = <Object?, String>{};
        // Requests the agent sent, by id.
        final asked = <Object?, String>{};
        for (final entry in entries) {
          final message = entry.message;
          final method = message['method'];
          if (method is String && message.containsKey('id')) {
            (entry.direction == 'outgoing' ? sent : asked)[message['id']] =
                method;
          }
        }

        for (final entry in entries) {
          final message = entry.message;
          if (message.containsKey('method')) continue;
          expect(
            message.containsKey('error'),
            isFalse,
            reason: 'Fixture contains an error: ${jsonEncode(message)}',
          );
          final id = message['id'];
          if (entry.direction == 'outgoing') {
            // The client's answer to an agent request.
            expect(asked[id], 'session/request_permission');
            continue;
          }
          final method = sent[id];
          expect(method, isNotNull, reason: 'No request for id $id');
          final result = message['result']! as Map<String, Object?>;
          final parsed = switch (method) {
            'initialize' => AcpInitializeResult.fromJson(result) != null,
            'session/new' => AcpNewSessionResult.fromJson(result) != null,
            'session/prompt' => AcpPromptResult.fromJson(result) != null,
            _ => true,
          };
          expect(parsed, isTrue, reason: 'Response to $method does not parse');
        }
      });

      test('covers permission, plan, tool call and the Hive report_result', () {
        var permissions = 0;
        var plans = 0;
        var toolCalls = 0;
        var reportResult = false;
        for (final entry in entries) {
          if (entry.message['method'] != 'session/update') continue;
          final params = entry.message['params']! as Map<String, Object?>;
          final update = AcpSessionUpdate.fromParams(params);
          if (update is AcpPlanUpdate) plans++;
          if (update is AcpToolCallUpdate) {
            toolCalls++;
            if (jsonEncode(update.raw).contains('report_result')) {
              reportResult = true;
            }
          }
        }
        for (final entry in entries) {
          if (entry.message['method'] == 'session/request_permission') {
            permissions++;
          }
        }

        expect(permissions, greaterThanOrEqualTo(1));
        expect(plans, greaterThanOrEqualTo(1));
        expect(toolCalls, greaterThanOrEqualTo(1));
        expect(reportResult, isTrue);
      });
    });
  }
}
