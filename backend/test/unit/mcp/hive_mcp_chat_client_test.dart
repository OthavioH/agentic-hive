import 'dart:async';

import 'package:agentic_hive_backend/src/mcp/hive_mcp_backend_client.dart';
import 'package:agentic_hive_backend/src/mcp/hive_mcp_locator.dart';
import 'package:agentic_hive_backend/src/mcp/hive_mcp_server.dart';
import 'package:agentic_hive_backend/src/mcp/hive_mcp_tools_client.dart';
import 'package:dart_mcp/client.dart';
import 'package:dart_mcp/stdio.dart';
import 'package:test/test.dart';

final class _FakeForwarder implements HiveMcpToolForwarder {
  @override
  Future<BackendToolCallResponse> callTool(
    String name,
    Map<String, Object?> arguments,
  ) async => const BackendToolCallResponse(isError: false, message: 'ok');
}

void main() {
  group('HiveMcpLaunchCommand.chatArgumentsFor', () {
    test('appends --socket and --chat-id after baseArguments', () {
      const cmd = HiveMcpLaunchCommand(
        executable: 'dart',
        baseArguments: ['run', 'bin/hive_mcp.dart'],
      );
      expect(
        cmd.chatArgumentsFor(socketPath: '/tmp/hive.sock', chatId: 'chat-1'),
        [
          'run',
          'bin/hive_mcp.dart',
          '--socket',
          '/tmp/hive.sock',
          '--chat-id',
          'chat-1',
        ],
      );
    });
  });

  group('ChatHiveMcpBackendClient', () {
    test('reportResult returns isError without touching the socket', () async {
      const client = ChatHiveMcpBackendClient(
        socketPath: '/nonexistent/path/that/must/not/be/dialed.sock',
        chatId: 'chat-1',
      );
      final response = await client.reportResult(<String, Object?>{
        'status': 'success',
        'summary': 'done',
      });
      expect(response.isError, isTrue);
      expect(response.message, contains('no result contract'));
    });

    test('HiveMcpServer report_result returns isError in chat mode', () async {
      const client = ChatHiveMcpBackendClient(
        socketPath: '/nonexistent/path/that/must/not/be/dialed.sock',
        chatId: 'chat-1',
      );
      final clientToServer = StreamController<List<int>>();
      final serverToClient = StreamController<List<int>>();
      final server = HiveMcpServer(
        stdioChannel(input: clientToServer.stream, output: serverToClient.sink),
        client: client,
        tools: _FakeForwarder(),
      );
      addTearDown(server.shutdown);

      final mcpClient = MCPClient(
        Implementation(name: 'test-client', version: '0.1.0'),
      );
      final connection = mcpClient.connectServer(
        stdioChannel(input: serverToClient.stream, output: clientToServer.sink),
      );
      addTearDown(connection.shutdown);

      await connection.initialize(
        InitializeRequest(
          protocolVersion: ProtocolVersion.latestSupported,
          capabilities: ClientCapabilities(),
          clientInfo: Implementation(name: 'test-client', version: '0.1.0'),
        ),
      );

      final result = await connection.callTool(
        CallToolRequest(
          name: 'report_result',
          arguments: const <String, Object?>{
            'status': 'success',
            'summary': 'done',
          },
        ),
      );
      expect(result.isError, isTrue);
      expect(
        result.content.whereType<TextContent>().first.text,
        contains('no result contract'),
      );
    });
  });
}
