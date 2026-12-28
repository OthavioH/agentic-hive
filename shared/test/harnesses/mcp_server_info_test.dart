import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  group('McpServerInfo', () {
    test('round-trips JSON with all enum values', () {
      const response = HarnessMcpServersResponse(
        harnessId: HarnessId.claudeCode,
        defaultReach: McpServerReach.thisFolder,
        supported: true,
        message: 'Partial status',
        servers: <McpServerInfo>[
          McpServerInfo(
            name: 'hive',
            status: McpServerStatus.connected,
            enabled: true,
            reach: McpServerReach.thisFolder,
            transport: McpServerTransport.stdio,
            isHive: true,
          ),
          McpServerInfo(
            name: 'docs',
            status: McpServerStatus.failed,
            enabled: true,
            reach: McpServerReach.thisFolder,
            transport: McpServerTransport.http,
            host: 'https://docs.example.com',
            reason: 'Connection closed',
          ),
          McpServerInfo(
            name: 'oauth-api',
            status: McpServerStatus.waitingForSignIn,
            enabled: true,
            reach: McpServerReach.allFolders,
            transport: McpServerTransport.sse,
            host: 'https://auth.example.com',
            reason: 'Sign in required.',
          ),
          McpServerInfo(
            name: 'disabled-srv',
            status: McpServerStatus.off,
            enabled: false,
            reach: McpServerReach.thisFolder,
            reason: 'Disabled for this folder.',
          ),
          McpServerInfo(
            name: 'mystery',
            status: McpServerStatus.unknown,
            enabled: true,
            reach: McpServerReach.allFolders,
            canToggle: false,
            reason: 'Not checked.',
          ),
        ],
      );

      final encoded = response.toJson();
      final decoded = HarnessMcpServersResponse.fromJson(encoded);
      expect(decoded, response);

      final firstServer =
          (encoded['servers']! as List<Object?>).first! as Map<String, Object?>;
      expect(firstServer.containsKey('env'), isFalse);
      expect(firstServer.containsKey('headers'), isFalse);
      expect(firstServer.containsKey('command'), isFalse);
      expect(firstServer.containsKey('args'), isFalse);
      expect(firstServer.containsKey('url'), isFalse);
    });

    test('SetMcpServerEnabledRequest round-trips JSON', () {
      const request = SetMcpServerEnabledRequest(enabled: false);
      expect(SetMcpServerEnabledRequest.fromJson(request.toJson()), request);
    });
  });
}
