import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/domain/nodes/acp_permission_policy.dart';
import 'package:test/test.dart';

AcpPermissionRequest _request({
  required String title,
  String kind = 'other',
  List<AcpPermissionOption> options = const [
    AcpPermissionOption(
      optionId: 'allow-1',
      name: 'Allow once',
      kind: 'allow_once',
    ),
    AcpPermissionOption(
      optionId: 'allow-always',
      name: 'Allow always',
      kind: 'allow_always',
    ),
    AcpPermissionOption(
      optionId: 'reject-1',
      name: 'Reject once',
      kind: 'reject_once',
    ),
  ],
}) =>
    AcpAgentRequest.fromJsonRpc('session/request_permission', <String, Object?>{
      'sessionId': 'sess-1',
      'toolCall': <String, Object?>{'title': title, 'kind': kind},
      'options': [
        for (final o in options)
          <String, Object?>{
            'optionId': o.optionId,
            'name': o.name,
            'kind': o.kind,
          },
      ],
    }) as AcpPermissionRequest;

void main() {
  group('Chat permission rules (ADR 0034)', () {
    test('denied tool is rejected even with fullPermissions on', () {
      final reply = answerPermission(
        _request(title: 'bash'),
        fullPermissions: true,
        allowedTools: const ['bash'],
        deniedTools: const ['bash'],
      );
      expect(reply, AcpPermissionRequest.selected('reject-1'));
    });

    test('allowed tool resolves to allow_once when fullPermissions is off', () {
      final reply = answerPermission(
        _request(title: 'Read', kind: 'read'),
        fullPermissions: false,
        allowedTools: const ['Read'],
        deniedTools: const [],
      );
      expect(reply, AcpPermissionRequest.selected('allow-1'));
    });

    test(
      'mcp__hive__ask_human is auto-allowed when fullPermissions is off',
      () {
        final reply = answerPermission(
          _request(title: 'mcp__hive__ask_human'),
          fullPermissions: false,
          allowedTools: const [],
          deniedTools: const [],
        );
        expect(reply, AcpPermissionRequest.selected('allow-1'));
      },
    );

    test(
      'fullPermissions on prefers allow_once and falls back to allow_always',
      () {
        final preferred = answerPermission(
          _request(title: 'Edit', kind: 'edit'),
          fullPermissions: true,
          allowedTools: const [],
          deniedTools: const [],
        );
        expect(preferred, AcpPermissionRequest.selected('allow-1'));

        final fallback = answerPermission(
          _request(
            title: 'Edit',
            kind: 'edit',
            options: const [
              AcpPermissionOption(
                optionId: 'allow-always',
                name: 'Allow always',
                kind: 'allow_always',
              ),
              AcpPermissionOption(
                optionId: 'reject-1',
                name: 'Reject once',
                kind: 'reject_once',
              ),
            ],
          ),
          fullPermissions: true,
          allowedTools: const [],
          deniedTools: const [],
        );
        expect(fallback, AcpPermissionRequest.selected('allow-always'));
      },
    );

    test('fullPermissions off with unknown tool returns null', () {
      final reply = answerPermission(
        _request(title: 'Write', kind: 'edit'),
        fullPermissions: false,
        allowedTools: const ['Read'],
        deniedTools: const [],
      );
      expect(reply, isNull);
    });

    test(
      'execute kind whose command line names an allowed tool returns null',
      () {
        final reply = answerPermission(
          _request(title: 'Read /etc/passwd', kind: 'execute'),
          fullPermissions: false,
          allowedTools: const ['Read'],
          deniedTools: const [],
        );
        expect(reply, isNull);
      },
    );
  });
}
