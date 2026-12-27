import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  group('McpServerConfig', () {
    test('round-trips list response with masked secrets and args', () {
      const response = HarnessMcpConfigListResponse(
        harnessId: HarnessId.claudeCode,
        supported: true,
        reach: McpServerReach.allFolders,
        supportedTransports: <McpServerTransport>[
          McpServerTransport.stdio,
          McpServerTransport.http,
          McpServerTransport.sse,
        ],
        servers: <McpServerConfig>[
          McpServerConfig(
            name: 'local-srv',
            transport: McpServerTransport.stdio,
            enabled: true,
            command: 'npx',
            args: <McpServerArg>[
              McpServerArg.literal(value: '-y'),
              McpServerArg.literal(value: '--token'),
              McpServerArg.secret(originalIndex: 2),
              McpServerArg.secret(originalIndex: 3, prefix: '--api-key='),
            ],
            envKeys: <String>['API_KEY', 'DEBUG'],
          ),
          McpServerConfig(
            name: 'remote-srv',
            transport: McpServerTransport.http,
            enabled: true,
            host: 'https://api.example.com',
            urlMasked: true,
            headerKeys: <String>['Authorization'],
            hasPreservedExtras: true,
          ),
        ],
      );

      final encoded = response.toJson();
      final decoded = HarnessMcpConfigListResponse.fromJson(encoded);
      expect(decoded, response);

      final servers = encoded['servers']! as List<Object?>;
      final local = servers.first! as Map<String, Object?>;
      expect(local.containsKey('env'), isFalse);
      expect(local.containsKey('headers'), isFalse);
      expect(local.containsKey('url'), isFalse);
    });

    test('round-trips SaveMcpServerRequest with keepExisting patches', () {
      const request = SaveMcpServerRequest(
        name: 'local-srv',
        transport: McpServerTransport.stdio,
        command: 'node',
        args: <McpServerArgInput>[
          McpServerArgInput.literal(value: 'server.js'),
          McpServerArgInput.keepExisting(originalIndex: 1),
        ],
        env: <McpSecretEntryPatch>[
          McpSecretEntryPatch(key: 'KEEP_ME', keepExisting: true),
          McpSecretEntryPatch(key: 'REPLACE_ME', value: 'new-value'),
        ],
      );

      final encoded = request.toJson();
      expect(SaveMcpServerRequest.fromJson(encoded), request);
    });
  });
}
