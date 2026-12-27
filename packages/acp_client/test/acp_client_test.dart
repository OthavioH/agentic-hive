import 'dart:async';

import 'package:acp_client/acp_client.dart';
import 'package:test/test.dart';

import 'support/in_memory_pipe.dart';

void main() {
  late InMemoryPipe pipe;
  late AcpClient client;
  late List<AcpAgentRequest> agentRequests;
  FutureOr<Map<String, Object?>> Function(AcpAgentRequest)? answer;

  void startClient() {
    client = AcpClient(
      input: pipe.input,
      output: pipe.output,
      onAgentRequest: (request) {
        agentRequests.add(request);
        final handler = answer;
        if (handler == null) throw AcpRpcError.methodNotFound(request.method);
        return handler(request);
      },
    );
  }

  setUp(() {
    pipe = InMemoryPipe();
    agentRequests = [];
    answer = null;
    startClient();
  });

  tearDown(() async {
    await client.close();
    pipe.dispose();
  });

  group('calls', () {
    test('initialize sends protocolVersion 1 and clientInfo', () async {
      final result = client.initialize(
        clientName: 'agentic-hive',
        clientVersion: '1.2.3',
      );

      final request = await pipe.nextMessage();
      expect(request['method'], 'initialize');
      expect(request['params'], {
        'protocolVersion': 1,
        'clientCapabilities': {
          'fs': {'readTextFile': false, 'writeTextFile': false},
          'terminal': false,
        },
        'clientInfo': {'name': 'agentic-hive', 'version': '1.2.3'},
      });
      pipe.reply(request['id']! as int, {
        'protocolVersion': 1,
        'agentCapabilities': {'loadSession': true},
        'authMethods': <Object?>[],
      });

      final parsed = await result;
      expect(parsed.protocolVersion, 1);
      expect(parsed.agentCapabilities, {'loadSession': true});
    });

    test('initialize asks for compaction updates on request', () async {
      unawaited(
        client
            .initialize(
              clientName: 'n',
              clientVersion: '1',
              compactionUpdates: true,
            )
            .then<void>((_) {}, onError: (Object _) {}),
      );
      final request = await pipe.nextMessage();
      final params = request['params']! as Map<String, Object?>;
      final caps = params['clientCapabilities']! as Map<String, Object?>;
      expect(caps['session'], {'compaction': <String, Object?>{}});
    });

    test('compaction updates are typed, and unreadable ones are unknown', () {
      AcpSessionUpdate parse(Map<String, Object?> update) =>
          AcpSessionUpdate.fromParams({'sessionId': 's', 'update': update});

      final done = parse({
        'sessionUpdate': 'compaction_update',
        'compactionId': 'c-1',
        'status': 'completed',
        'summary': [
          {'type': 'text', 'text': 'One'},
          {'type': 'image', 'data': ''},
          {'type': 'text', 'text': 'Two'},
        ],
      });
      expect(done, isA<AcpCompactionUpdate>());
      expect((done as AcpCompactionUpdate).summary, 'One\nTwo');

      final chunk = parse({
        'sessionUpdate': 'compaction_summary_chunk',
        'compactionId': 'c-1',
        'content': {'type': 'text', 'text': 'Part'},
      });
      expect((chunk as AcpCompactionSummaryChunk).text, 'Part');

      expect(
        parse({'sessionUpdate': 'compaction_update', 'compactionId': 'c-1'}),
        isA<AcpUnknownUpdate>(),
      );
    });

    test('initialize without protocolVersion is AcpRpcError', () async {
      final result = client.initialize(clientName: 'n', clientVersion: '1');
      final request = await pipe.nextMessage();
      pipe.reply(request['id']! as int, {
        'agentCapabilities': <String, Object?>{},
      });

      await expectLater(
        result,
        throwsA(
          isA<AcpRpcError>().having(
            (e) => e.message,
            'message',
            'Malformed initialize response',
          ),
        ),
      );
    });

    test('malformed config option entries are skipped', () async {
      final result = client.newSession(cwd: '/work');
      final request = await pipe.nextMessage();
      pipe.reply(request['id']! as int, {
        'sessionId': 's1',
        'configOptions': [
          'not a map',
          {'name': 'No id'},
          {'id': 'no-name'},
          {'id': 'model', 'name': 'Model'},
        ],
      });

      expect((await result).configOptions.map((o) => o.id), ['model']);
    });

    test('newSession sends cwd, mcpServers with env pairs and dirs', () async {
      final result = client.newSession(
        cwd: '/work',
        mcpServers: const [
          AcpStdioMcpServer(
            name: 'hive',
            command: 'hive-mcp',
            args: ['--stdio'],
            env: {'HIVE_RUN': 'r1'},
          ),
        ],
        additionalDirectories: const ['/results'],
      );

      final request = await pipe.nextMessage();
      expect(request['params'], {
        'cwd': '/work',
        'mcpServers': [
          {
            'name': 'hive',
            'command': 'hive-mcp',
            'args': ['--stdio'],
            'env': [
              {'name': 'HIVE_RUN', 'value': 'r1'},
            ],
          },
        ],
        'additionalDirectories': ['/results'],
      });
      pipe.reply(request['id']! as int, {'sessionId': 's1'});
      expect((await result).sessionId, 's1');
    });

    test('newSession omits additionalDirectories when empty', () async {
      final result = client.newSession(cwd: '/work');

      final request = await pipe.nextMessage();
      expect(request['params'], {'cwd': '/work', 'mcpServers': <Object?>[]});
      pipe.reply(request['id']! as int, {'sessionId': 's1'});
      await result;
    });

    test('newSession parses grouped options, flattens them and maps '
        'missing category to null', () async {
      final result = client.newSession(cwd: '/work');
      final request = await pipe.nextMessage();
      pipe.reply(request['id']! as int, {
        'sessionId': 's1',
        'configOptions': [
          {
            'id': 'model',
            'name': 'Model',
            'category': 'model',
            'currentValue': 'fast',
            'type': 'select',
            'options': [
              {'value': 'fast', 'name': 'Fast'},
              {
                'group': 'g',
                'name': 'Group',
                'options': [
                  {'value': 'deep', 'name': 'Deep'},
                ],
              },
            ],
          },
          {
            'id': 'thinking',
            'name': 'Thinking',
            'category': 'not_a_category',
            'options': [
              {'value': 'high', 'name': 'High'},
            ],
          },
        ],
      });

      final session = await result;
      expect(session.configOptions, hasLength(2));
      final model = session.configOptions.first;
      expect(model.category, 'model');
      expect(model.currentValue, 'fast');
      expect(model.values.map((v) => v.value), ['fast', 'deep']);
      expect(session.configOptions.last.category, isNull);
    });

    test('newSession with no configOptions gives an empty list', () async {
      final result = client.newSession(cwd: '/work');
      final request = await pipe.nextMessage();
      pipe.reply(request['id']! as int, {'sessionId': 's1'});

      expect((await result).configOptions, isEmpty);
    });

    test('setConfigOption sends the ids and parses the options', () async {
      final result = client.setConfigOption(
        sessionId: 's1',
        configId: 'model',
        value: 'deep',
      );

      final request = await pipe.nextMessage();
      expect(request['method'], 'session/set_config_option');
      expect(request['params'], {
        'sessionId': 's1',
        'configId': 'model',
        'value': 'deep',
        'type': 'id',
      });
      pipe.reply(request['id']! as int, {
        'configOptions': [
          {
            'id': 'model',
            'name': 'Model',
            'options': [
              {'value': 'deep', 'name': 'Deep'},
            ],
          },
        ],
      });

      final options = await result;
      expect(options.single.values.single.value, 'deep');
    });

    test('prompt sends a text block and parses stopReason and usage', () async {
      final result = client.prompt(sessionId: 's1', text: 'hello');

      final request = await pipe.nextMessage();
      expect(request['params'], {
        'sessionId': 's1',
        'prompt': [
          {'type': 'text', 'text': 'hello'},
        ],
      });
      pipe.reply(request['id']! as int, {
        'stopReason': 'end_turn',
        'usage': {
          'totalTokens': 30,
          'inputTokens': 10,
          'outputTokens': 20,
          'thoughtTokens': 4,
        },
      });

      final prompt = await result;
      expect(prompt.stopReason, 'end_turn');
      expect(prompt.usage?.totalTokens, 30);
      expect(prompt.usage?.thoughtTokens, 4);
      expect(prompt.usage?.cachedReadTokens, isNull);
    });

    test('prompt without usage gives a null usage', () async {
      final result = client.prompt(sessionId: 's1', text: 'hi');
      final request = await pipe.nextMessage();
      pipe.reply(request['id']! as int, {'stopReason': 'cancelled'});

      final prompt = await result;
      expect(prompt.stopReason, 'cancelled');
      expect(prompt.usage, isNull);
    });

    test('cancel writes a session/cancel notification with no id', () async {
      client.cancel('s1');

      final message = await pipe.nextMessage();
      expect(message, {
        'jsonrpc': '2.0',
        'method': 'session/cancel',
        'params': {'sessionId': 's1'},
      });
    });

    test(
      'an error response reaches the caller with code, message and data',
      () async {
        final result = client.prompt(sessionId: 's1', text: 'hi');
        final request = await pipe.nextMessage();
        pipe.replyError(request['id']! as int, -32000, 'quota', {'retry': 5});

        await expectLater(
          result,
          throwsA(
            isA<AcpRpcError>()
                .having((e) => e.code, 'code', -32000)
                .having((e) => e.message, 'message', 'quota')
                .having((e) => e.data, 'data', {'retry': 5}),
          ),
        );
      },
    );

    test(
      'the stream closing mid-prompt fails with AcpConnectionClosed',
      () async {
        final result = client.prompt(sessionId: 's1', text: 'hi');
        await pipe.nextMessage();

        await pipe.endInput();

        await expectLater(result, throwsA(isA<AcpConnectionClosed>()));
      },
    );

    test(
      'a malformed session/new result is AcpRpcError, not a TypeError',
      () async {
        final result = client.newSession(cwd: '/work');
        final request = await pipe.nextMessage();
        pipe.reply(request['id']! as int, {'nothing': true});

        await expectLater(
          result,
          throwsA(
            isA<AcpRpcError>()
                .having((e) => e.code, 'code', AcpRpcError.internalErrorCode)
                .having(
                  (e) => e.message,
                  'message',
                  'Malformed session/new response',
                ),
          ),
        );
      },
    );

    test('a non-map result is AcpRpcError', () async {
      final result = client.prompt(sessionId: 's1', text: 'hi');
      final request = await pipe.nextMessage();
      pipe.reply(request['id']! as int, 'oops');

      await expectLater(result, throwsA(isA<AcpRpcError>()));
    });

    test('initialize exposes typed capabilities', () async {
      final result = client.initialize(clientName: 'n', clientVersion: '1');
      final request = await pipe.nextMessage();
      pipe.reply(request['id']! as int, {
        'protocolVersion': 1,
        'agentCapabilities': {
          'loadSession': true,
          'sessionCapabilities': {'resume': <String, Object?>{}},
          'promptCapabilities': {'image': true, 'embeddedContext': true},
        },
      });

      final parsed = await result;
      expect(parsed.capabilities.loadSession, isTrue);
      expect(parsed.capabilities.resumeSession, isTrue);
      expect(parsed.capabilities.promptImage, isTrue);
      expect(parsed.capabilities.promptEmbeddedContext, isTrue);
    });

    test(
      'initialize with empty agentCapabilities gives all-false capabilities',
      () async {
        final result1 = client.initialize(clientName: 'n', clientVersion: '1');
        final request1 = await pipe.nextMessage();
        pipe.reply(request1['id']! as int, {
          'protocolVersion': 1,
          'agentCapabilities': <String, Object?>{},
        });
        final parsed1 = await result1;
        expect(parsed1.capabilities.loadSession, isFalse);
        expect(parsed1.capabilities.resumeSession, isFalse);
        expect(parsed1.capabilities.promptImage, isFalse);
        expect(parsed1.capabilities.promptEmbeddedContext, isFalse);

        final result2 = client.initialize(clientName: 'n', clientVersion: '1');
        final request2 = await pipe.nextMessage();
        pipe.reply(request2['id']! as int, {'protocolVersion': 1});
        final parsed2 = await result2;
        expect(parsed2.capabilities.loadSession, isFalse);
        expect(parsed2.capabilities.resumeSession, isFalse);
        expect(parsed2.capabilities.promptImage, isFalse);
        expect(parsed2.capabilities.promptEmbeddedContext, isFalse);
      },
    );

    test('partial / wrong-typed capabilities are false', () async {
      final result1 = client.initialize(clientName: 'n', clientVersion: '1');
      final request1 = await pipe.nextMessage();
      pipe.reply(request1['id']! as int, {
        'protocolVersion': 1,
        'agentCapabilities': {
          'loadSession': 'yes',
          'sessionCapabilities': {'resume': null},
          'promptCapabilities': {'image': true},
        },
      });
      final parsed1 = await result1;
      expect(parsed1.capabilities.loadSession, isFalse);
      expect(parsed1.capabilities.resumeSession, isFalse);
      expect(parsed1.capabilities.promptImage, isTrue);
      expect(parsed1.capabilities.promptEmbeddedContext, isFalse);

      final result2 = client.initialize(clientName: 'n', clientVersion: '1');
      final request2 = await pipe.nextMessage();
      pipe.reply(request2['id']! as int, {
        'protocolVersion': 1,
        'agentCapabilities': {'promptCapabilities': 'x'},
      });
      final parsed2 = await result2;
      expect(parsed2.capabilities.promptImage, isFalse);
      expect(parsed2.capabilities.promptEmbeddedContext, isFalse);
    });

    test('resumeSession sends session/resume with sessionId, cwd, mcpServers, dirs', () async {
      final result = client.resumeSession(
        sessionId: 's-old',
        cwd: '/work',
        mcpServers: const [
          AcpStdioMcpServer(name: 'hive', command: 'hive-mcp'),
        ],
        additionalDirectories: const ['/extra'],
      );

      final request = await pipe.nextMessage();
      expect(request['method'], 'session/resume');
      expect(request['params'], {
        'sessionId': 's-old',
        'cwd': '/work',
        'mcpServers': [
          {
            'name': 'hive',
            'command': 'hive-mcp',
            'args': <String>[],
            'env': <Object?>[],
          },
        ],
        'additionalDirectories': ['/extra'],
      });
      pipe.reply(request['id']! as int, {
        'configOptions': [
          {'id': 'model', 'name': 'Model'},
        ],
      });

      final resumed = await result;
      expect(resumed.sessionId, 's-old');
      expect(resumed.configOptions.map((o) => o.id), ['model']);
    });

    test('loadSession sends session/load and omits additionalDirectories when empty', () async {
      final result = client.loadSession(sessionId: 's-old', cwd: '/work');

      final request = await pipe.nextMessage();
      expect(request['method'], 'session/load');
      expect(request['params'], {
        'sessionId': 's-old',
        'cwd': '/work',
        'mcpServers': <Object?>[],
      });
      pipe.reply(request['id']! as int, {
        'configOptions': [
          {'id': 'mode', 'name': 'Mode'},
        ],
      });

      final loaded = await result;
      expect(loaded.sessionId, 's-old');
      expect(loaded.configOptions.map((o) => o.id), ['mode']);
    });

    test('resumeSession error reply is AcpRpcError', () async {
      final result = client.resumeSession(sessionId: 's-old', cwd: '/work');
      final request = await pipe.nextMessage();
      pipe.replyError(request['id']! as int, -32601, 'Method not found');

      await expectLater(
        result,
        throwsA(isA<AcpRpcError>().having((e) => e.code, 'code', -32601)),
      );
    });

    test('loadSession non-map result is AcpRpcError', () async {
      final result = client.loadSession(sessionId: 's-old', cwd: '/work');
      final request = await pipe.nextMessage();
      pipe.reply(request['id']! as int, 'oops');

      await expectLater(
        result,
        throwsA(
          isA<AcpRpcError>().having(
            (e) => e.message,
            'message',
            'Malformed session/load response',
          ),
        ),
      );
    });

    test(
      'loadSession forwards history session/update notifications on updates',
      () async {
        final updates = <AcpSessionUpdate>[];
        final subscription = client.updates.listen(updates.add);

        final result = client.loadSession(sessionId: 's-old', cwd: '/work');
        final request = await pipe.nextMessage();
        pipe
          ..notify('session/update', {
            'sessionId': 's-old',
            'update': {
              'sessionUpdate': 'agent_message_chunk',
              'content': {'type': 'text', 'text': 'history'},
            },
          })
          ..reply(request['id']! as int, <String, Object?>{});

        await result;
        await Future<void>.delayed(Duration.zero);
        expect(updates.single, isA<AcpMessageChunk>());
        expect((updates.single as AcpMessageChunk).text, 'history');
        await subscription.cancel();
      },
    );

    test('prompt sends text then content blocks', () async {
      final result = client.prompt(
        sessionId: 's1',
        text: 'look',
        content: const [
          AcpImageBlock(data: 'aGk=', mimeType: 'image/png'),
          AcpTextResourceBlock(
            uri: 'file:///a.txt',
            text: 'hi',
            mimeType: 'text/plain',
          ),
          AcpBlobResourceBlock(
            uri: 'file:///a.pdf',
            blob: 'JVBE',
            mimeType: 'application/pdf',
          ),
        ],
      );

      final request = await pipe.nextMessage();
      expect(request['params'], {
        'sessionId': 's1',
        'prompt': [
          {'type': 'text', 'text': 'look'},
          {'type': 'image', 'data': 'aGk=', 'mimeType': 'image/png'},
          {
            'type': 'resource',
            'resource': {
              'uri': 'file:///a.txt',
              'text': 'hi',
              'mimeType': 'text/plain',
            },
          },
          {
            'type': 'resource',
            'resource': {
              'uri': 'file:///a.pdf',
              'blob': 'JVBE',
              'mimeType': 'application/pdf',
            },
          },
        ],
      });
      pipe.reply(request['id']! as int, {'stopReason': 'end_turn'});
      await result;
    });

    test('prompt with only content blocks has no text block', () async {
      final result = client.prompt(
        sessionId: 's1',
        content: const [
          AcpImageBlock(
            data: 'aGk=',
            mimeType: 'image/png',
            uri: 'file:///img.png',
          ),
          AcpTextBlock('after'),
        ],
      );

      final request = await pipe.nextMessage();
      expect(request['params'], {
        'sessionId': 's1',
        'prompt': [
          {
            'type': 'image',
            'data': 'aGk=',
            'mimeType': 'image/png',
            'uri': 'file:///img.png',
          },
          {'type': 'text', 'text': 'after'},
        ],
      });
      pipe.reply(request['id']! as int, {'stopReason': 'end_turn'});
      await result;
    });

    test('prompt with neither text nor content throws ArgumentError and writes '
        'nothing', () async {
      expect(() => client.prompt(sessionId: 's1'), throwsArgumentError);

      final valid = client.prompt(sessionId: 's1', text: 'after');
      final request = await pipe.nextMessage();
      expect(request['params'], {
        'sessionId': 's1',
        'prompt': [
          {'type': 'text', 'text': 'after'},
        ],
      });
      pipe.reply(request['id']! as int, {'stopReason': 'end_turn'});
      await valid;
    });
  });

  group('session/update', () {
    Future<AcpSessionUpdate> nextUpdate(Map<String, Object?> update) {
      final received = client.updates.first;
      pipe.notify('session/update', {'sessionId': 's1', 'update': update});
      return received;
    }

    test('agent_message_chunk is a message chunk with its text', () async {
      final update = await nextUpdate({
        'sessionUpdate': 'agent_message_chunk',
        'content': {'type': 'text', 'text': 'Hi'},
      });
      expect(update, isA<AcpMessageChunk>());
      expect((update as AcpMessageChunk).text, 'Hi');
      expect(update.sessionId, 's1');
    });

    test('agent_thought_chunk is a thought chunk', () async {
      final update = await nextUpdate({
        'sessionUpdate': 'agent_thought_chunk',
        'content': {'type': 'text', 'text': 'hmm'},
      });
      expect(update, isA<AcpThoughtChunk>());
      expect((update as AcpThoughtChunk).text, 'hmm');
    });

    test('a non-text content chunk has empty text', () async {
      final update = await nextUpdate({
        'sessionUpdate': 'agent_message_chunk',
        'content': {'type': 'image', 'data': 'x'},
      });
      expect((update as AcpMessageChunk).text, isEmpty);
    });

    test('tool_call is an initial tool call update', () async {
      final update = await nextUpdate({
        'sessionUpdate': 'tool_call',
        'toolCallId': 't1',
        'title': 'Read file',
        'kind': 'read',
        'status': 'pending',
      });
      expect(update, isA<AcpToolCallUpdate>());
      final tool = update as AcpToolCallUpdate;
      expect(tool.isInitial, isTrue);
      expect(tool.toolCallId, 't1');
      expect(tool.title, 'Read file');
      expect(tool.kind, 'read');
      expect(tool.status, 'pending');
    });

    test('tool_call_update is a later tool call update', () async {
      final update = await nextUpdate({
        'sessionUpdate': 'tool_call_update',
        'toolCallId': 't1',
        'status': 'completed',
      });
      final tool = update as AcpToolCallUpdate;
      expect(tool.isInitial, isFalse);
      expect(tool.title, isNull);
      expect(tool.status, 'completed');
    });

    test('plan lists its entries', () async {
      final update = await nextUpdate({
        'sessionUpdate': 'plan',
        'entries': [
          {'content': 'Read', 'priority': 'high', 'status': 'done'},
          {'content': 'Write', 'priority': 'low', 'status': 'pending'},
        ],
      });
      final plan = update as AcpPlanUpdate;
      expect(plan.entries.map((e) => e.content), ['Read', 'Write']);
      expect(plan.entries.first.status, 'done');
    });

    test('usage_update is the context window, not token totals', () async {
      final update = await nextUpdate({
        'sessionUpdate': 'usage_update',
        'used': 1200,
        'size': 200000,
      });
      final usage = update as AcpUsageUpdate;
      expect(usage.used, 1200);
      expect(usage.size, 200000);
    });

    test('usage_update allows missing size without throwing', () async {
      final update = await nextUpdate({
        'sessionUpdate': 'usage_update',
        'used': 1200,
      });
      final usage = update as AcpUsageUpdate;
      expect(usage.used, 1200);
      expect(usage.size, isNull);
    });

    test('usage_update with bad size becomes AcpUnknownUpdate', () async {
      final update = await nextUpdate({
        'sessionUpdate': 'usage_update',
        'used': 1200,
        'size': 'bad',
      });
      expect(update, isA<AcpUnknownUpdate>());
      expect((update as AcpUnknownUpdate).kind, 'usage_update');
    });

    test('session/prompt usage parses partial counts tolerantly', () async {
      final result = client.prompt(sessionId: 's1', text: 'hi');
      final request = await pipe.nextMessage();
      pipe.reply(request['id']! as int, {
        'stopReason': 'end_turn',
        'usage': {'inputTokens': 120, 'outputTokens': 45},
      });
      final promptResult = await result;
      expect(promptResult.usage, isNotNull);
      expect(promptResult.usage!.inputTokens, 120);
      expect(promptResult.usage!.outputTokens, 45);
      expect(promptResult.usage!.totalTokens, isNull);
      expect(promptResult.usage!.cachedReadTokens, isNull);
      expect(promptResult.usage!.cachedWriteTokens, isNull);
      expect(promptResult.usage!.thoughtTokens, isNull);

      expect(AcpTokenUsage.fromJson(<String, Object?>{}), isNull);
      expect(AcpTokenUsage.fromJson('not-a-map'), isNull);
    });

    test('available_commands_update lists the commands', () async {
      final update = await nextUpdate({
        'sessionUpdate': 'available_commands_update',
        'availableCommands': [
          {
            'name': 'review',
            'description': 'Review code',
            'input': {'hint': 'PR number'},
          },
          {
            'name': 'my-skill',
            'description': 'Run skill',
            'input': null,
            '_meta': {
              'jetbrains': {
                'air': {
                  'version': 1,
                  'kind': 'skill',
                  'skillPath': '/home/u/.claude/skills/my-skill/SKILL.md',
                },
              },
            },
          },
          {'name': 'plain', 'input': 'bad', '_meta': 'bad'},
        ],
      });
      final commands = (update as AcpAvailableCommandsUpdate).commands;
      expect(commands.map((c) => c.name), ['review', 'my-skill', 'plain']);
      expect(commands[0].inputHint, 'PR number');
      expect(commands[0].kind, isNull);
      expect(commands[0].skillPath, isNull);
      expect(commands[1].inputHint, isNull);
      expect(commands[1].kind, 'skill');
      expect(commands[1].skillPath, '/home/u/.claude/skills/my-skill/SKILL.md');
      expect(commands.last.description, isEmpty);
      expect(commands.last.inputHint, isNull);
      expect(commands.last.kind, isNull);
      expect(commands.last.skillPath, isNull);
    });

    test(
      'an unknown kind is AcpUnknownUpdate, and later calls still work',
      () async {
        final received = <AcpSessionUpdate>[];
        final subscription = client.updates.listen(received.add);
        final result = client.prompt(sessionId: 's1', text: 'hi');
        final request = await pipe.nextMessage();

        pipe
          ..notify('session/update', {
            'sessionId': 's1',
            'update': {'sessionUpdate': 'future_kind', 'x': 1},
          })
          ..reply(request['id']! as int, {'stopReason': 'end_turn'});

        expect((await result).stopReason, 'end_turn');
        await Future<void>.delayed(Duration.zero);
        expect(received.single, isA<AcpUnknownUpdate>());
        expect((received.single as AcpUnknownUpdate).kind, 'future_kind');
        await subscription.cancel();
      },
    );

    test(
      'a known kind with bad fields is AcpUnknownUpdate, not a throw',
      () async {
        final update = await nextUpdate({
          'sessionUpdate': 'usage_update',
          'used': 'x',
          'size': 10,
        });
        expect(update, isA<AcpUnknownUpdate>());
        expect((update as AcpUnknownUpdate).kind, 'usage_update');
      },
    );

    test('a user_message_chunk is unknown', () async {
      final update = await nextUpdate({
        'sessionUpdate': 'user_message_chunk',
        'content': {'type': 'text', 'text': 'me'},
      });
      expect(update, isA<AcpUnknownUpdate>());
    });

    test('tool_call parses content, diff, terminal and locations', () async {
      final update = await nextUpdate({
        'sessionUpdate': 'tool_call',
        'toolCallId': 't1',
        'content': [
          {
            'type': 'content',
            'content': {'type': 'text', 'text': 'out'},
          },
          {'type': 'diff', 'path': '/a.dart', 'oldText': 'x', 'newText': 'y'},
          {'type': 'diff', 'path': '/new.dart', 'newText': 'z'},
          {'type': 'terminal', 'terminalId': 'term1'},
          {'type': 'weird'},
        ],
        'locations': [
          {'path': '/a.dart', 'line': 3},
          {'path': '/b.dart'},
        ],
      });

      final tool = update as AcpToolCallUpdate;
      expect(tool.content, hasLength(5));
      expect(tool.content![0], isA<AcpToolCallContentBlock>());
      expect((tool.content![0] as AcpToolCallContentBlock).text, 'out');
      final diff1 = tool.content![1] as AcpToolCallDiff;
      expect(diff1.path, '/a.dart');
      expect(diff1.oldText, 'x');
      expect(diff1.newText, 'y');
      final diff2 = tool.content![2] as AcpToolCallDiff;
      expect(diff2.path, '/new.dart');
      expect(diff2.oldText, isNull);
      expect(diff2.newText, 'z');
      final term = tool.content![3] as AcpToolCallTerminal;
      expect(term.terminalId, 'term1');
      expect(tool.content![4], isA<AcpToolCallUnknownContent>());

      expect(tool.locations, hasLength(2));
      expect(tool.locations![0].path, '/a.dart');
      expect(tool.locations![0].line, 3);
      expect(tool.locations![1].path, '/b.dart');
      expect(tool.locations![1].line, isNull);
    });

    test('tool_call_update without content/locations has null content and locations', () async {
      final update = await nextUpdate({
        'sessionUpdate': 'tool_call_update',
        'toolCallId': 't1',
        'status': 'completed',
      });
      final tool = update as AcpToolCallUpdate;
      expect(tool.content, isNull);
      expect(tool.locations, isNull);
    });

    test('tool_call_update with content: [] has an empty list', () async {
      final update = await nextUpdate({
        'sessionUpdate': 'tool_call_update',
        'toolCallId': 't1',
        'content': <Object?>[],
      });
      final tool = update as AcpToolCallUpdate;
      expect(tool.content, isEmpty);
      expect(tool.locations, isNull);
    });

    test('malformed content and location entries are skipped', () async {
      final update = await nextUpdate({
        'sessionUpdate': 'tool_call_update',
        'toolCallId': 't1',
        'content': [
          'str',
          {'type': 'diff'},
          {'type': 'diff', 'path': '/p', 'newText': 'n'},
        ],
        'locations': [
          {'line': 1},
          5,
          {'path': '/ok'},
        ],
      });
      final tool = update as AcpToolCallUpdate;
      expect(tool.content, hasLength(1));
      expect((tool.content!.single as AcpToolCallDiff).path, '/p');
      expect(tool.locations, hasLength(1));
      expect(tool.locations!.single.path, '/ok');
    });

    test('non-list content is null', () async {
      final update = await nextUpdate({
        'sessionUpdate': 'tool_call_update',
        'toolCallId': 't1',
        'content': 'x',
      });
      final tool = update as AcpToolCallUpdate;
      expect(tool.content, isNull);
    });

    test('plan with partial entries', () async {
      final update = await nextUpdate({
        'sessionUpdate': 'plan',
        'entries': [
          {'content': 'Only content'},
        ],
      });
      final plan = update as AcpPlanUpdate;
      expect(plan.entries.single.content, 'Only content');
      expect(plan.entries.single.priority, isNull);
      expect(plan.entries.single.status, isNull);
    });
  });

  group('agent requests', () {
    test(
      'a permission request is typed and the selected option is written',
      () async {
        answer = (request) {
          final permission = request as AcpPermissionRequest;
          expect(permission.sessionId, 's1');
          expect(permission.toolTitle, 'Run ls');
          expect(permission.options.map((o) => o.optionId), ['allow', 'deny']);
          expect(permission.options.first.kind, 'allow_once');
          return AcpPermissionRequest.selected('allow');
        };

        pipe.request(41, 'session/request_permission', {
          'sessionId': 's1',
          'toolCall': {'toolCallId': 't1', 'title': 'Run ls'},
          'options': [
            {'optionId': 'allow', 'name': 'Allow', 'kind': 'allow_once'},
            {'optionId': 'deny', 'name': 'Deny', 'kind': 'reject_once'},
          ],
        });

        expect(await pipe.nextMessage(), {
          'jsonrpc': '2.0',
          'id': 41,
          'result': {
            'outcome': {'outcome': 'selected', 'optionId': 'allow'},
          },
        });
      },
    );

    test(
      'a malformed permission request is AcpOtherRequest and still answered',
      () async {
        answer = (request) => {
          'outcome': {'outcome': 'cancelled'},
        };

        pipe.request(5, 'session/request_permission', {'sessionId': 's1'});

        final reply = await pipe.nextMessage();
        expect(reply['id'], 5);
        expect(agentRequests.single, isA<AcpOtherRequest>());
        expect(reply['result'], {
          'outcome': {'outcome': 'cancelled'},
        });
      },
    );

    test('elicitation/create is a question, answered with decline', () async {
      answer = (request) {
        expect(request, isA<AcpQuestionRequest>());
        expect((request as AcpQuestionRequest).message, 'Which branch?');
        return AcpQuestionRequest.declined();
      };

      pipe.request(9, 'elicitation/create', {
        'sessionId': 's1',
        'mode': 'form',
        'message': 'Which branch?',
      });

      expect(await pipe.nextMessage(), {
        'jsonrpc': '2.0',
        'id': 9,
        'result': {'action': 'decline'},
      });
    });

    test('an unknown method is AcpOtherRequest and a methodNotFound throw '
        'becomes -32601', () async {
      pipe.request(2, 'fs/read_text_file', {'path': '/x'});

      final reply = await pipe.nextMessage();
      expect(agentRequests.single, isA<AcpOtherRequest>());
      expect(agentRequests.single.params, {'path': '/x'});
      expect(reply['id'], 2);
      expect(reply['error'], containsPair('code', -32601));
    });

    test(
      'a handler that throws a plain error is answered with -32603',
      () async {
        answer = (request) => throw StateError('nope');

        pipe.request(3, 'elicitation/create', {'message': 'q'});

        final reply = await pipe.nextMessage();
        expect(reply['error'], containsPair('code', -32603));
      },
    );
  });
}
