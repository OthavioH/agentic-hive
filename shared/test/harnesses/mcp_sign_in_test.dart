import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  final started = DateTime.utc(2026, 12, 27, 15);
  final finished = DateTime.utc(2026, 12, 27, 15, 1);

  group('McpSignIn contracts', () {
    test('McpSignInStatus terminal and active flags are exhaustive', () {
      expect(McpSignInStatus.inProgress.isActive, isTrue);
      expect(McpSignInStatus.inProgress.isTerminal, isFalse);
      expect(McpSignInStatus.cancelling.isActive, isTrue);
      expect(McpSignInStatus.cancelling.isTerminal, isFalse);

      for (final status in const <McpSignInStatus>[
        McpSignInStatus.succeeded,
        McpSignInStatus.failed,
        McpSignInStatus.cancelled,
        McpSignInStatus.cancelUncertain,
      ]) {
        expect(status.isTerminal, isTrue);
        expect(status.isActive, isFalse);
      }
    });

    test('round-trips every McpSignInStatus through JSON', () {
      for (final status in McpSignInStatus.values) {
        final state = McpSignInState(
          sessionId: 'sess-1',
          harnessId: HarnessId.claudeCode,
          serverName: 'docs',
          status: status,
          startedAt: started,
          finishedAt: status.isTerminal ? finished : null,
          message: status == McpSignInStatus.failed ? 'Failed (exit 1).' : null,
        );
        final decoded = McpSignInState.fromJson(state.toJson());
        expect(decoded, state);
      }
    });

    test('round-trips list response and optional start request', () {
      final list = HarnessMcpSignInListResponse(
        sessions: <McpSignInState>[
          McpSignInState(
            sessionId: 'sess-2',
            harnessId: HarnessId.codex,
            serverName: 'linear',
            status: McpSignInStatus.inProgress,
            startedAt: started,
          ),
        ],
      );
      expect(HarnessMcpSignInListResponse.fromJson(list.toJson()), list);

      const startWithChat = StartMcpSignInRequest(chatId: 'chat-1');
      expect(
        StartMcpSignInRequest.fromJson(startWithChat.toJson()),
        startWithChat,
      );
      expect(
        StartMcpSignInRequest.fromJson(const <String, Object?>{}),
        const StartMcpSignInRequest(),
      );
    });

    test('defaults supportsSignIn to false on legacy MCP payloads', () {
      final infoResponse = HarnessMcpServersResponse.fromJson(
        const <String, Object?>{
          'harnessId': 'claude_code',
          'defaultReach': 'this_folder',
          'supported': true,
          'servers': <Object?>[],
        },
      );
      expect(infoResponse.supportsSignIn, isFalse);
      expect(infoResponse.signInInstructions, isNull);

      final configResponse = HarnessMcpConfigListResponse.fromJson(
        const <String, Object?>{
          'harnessId': 'codex',
          'supported': true,
          'reach': 'all_folders',
        },
      );
      expect(configResponse.supportsSignIn, isFalse);
      expect(configResponse.signInInstructions, isNull);
    });
  });
}
