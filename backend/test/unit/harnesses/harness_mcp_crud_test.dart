import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/antigravity_mcp_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/claude_code_mcp_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/codex_mcp_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/mcp_config_crud_helpers.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

final class _UnusedProcessRunner implements ProcessRunner {
  @override
  Future<ProcessRunResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
    String? workingDirectory,
    Map<String, String>? environment,
  }) => throw StateError('CRUD operations must not invoke CLI arguments');
}

void main() {
  group('maskMcpArgs & validateAndResolveMcpServerRequest', () {
    test('masks secret flags, headers, env flags, and secret URLs', () {
      final masked = maskMcpArgs(const <String>[
        '-y',
        '@example/mcp',
        '--token=tok-secret-1',
        '--api-key',
        'key-secret-2',
        '-H',
        'Authorization: Bearer hdr-secret-3',
        '-e',
        'MY_SECRET=env-secret-4',
        'https://user:pw@api.example.com/mcp?api_key=url-secret-5',
      ]);

      final serialized = jsonEncode(masked.map((a) => a.toJson()).toList());
      for (final secret in const <String>[
        'tok-secret-1',
        'key-secret-2',
        'hdr-secret-3',
        'env-secret-4',
        'url-secret-5',
        'user:pw',
      ]) {
        expect(serialized, isNot(contains(secret)));
      }
      expect(masked[0], const McpServerArg.literal(value: '-y'));
      expect(masked[1], const McpServerArg.literal(value: '@example/mcp'));
      expect(
        masked[2],
        const McpServerArg.secret(originalIndex: 2, prefix: '--token='),
      );
      expect(masked[3], const McpServerArg.literal(value: '--api-key'));
      expect(masked[4], const McpServerArg.secret(originalIndex: 4));
      expect(masked[5], const McpServerArg.literal(value: '-H'));
      expect(
        masked[6],
        const McpServerArg.secret(originalIndex: 6, prefix: 'Authorization: '),
      );
      expect(masked[7], const McpServerArg.literal(value: '-e'));
      expect(
        masked[8],
        const McpServerArg.secret(originalIndex: 8, prefix: 'MY_SECRET='),
      );
      expect(masked[9], const McpServerArg.secret(originalIndex: 9));
    });

    test('rejects keepExisting on create, bad URLs, unsupported transports, '
        'and duplicate keys', () {
      final keepOnCreate = validateAndResolveMcpServerRequest(
        request: const SaveMcpServerRequest(
          name: 'srv',
          transport: McpServerTransport.stdio,
          command: 'node',
          env: <McpSecretEntryPatch>[
            McpSecretEntryPatch(key: 'API_KEY', keepExisting: true),
          ],
        ),
        supportedTransports: const <McpServerTransport>[
          McpServerTransport.stdio,
          McpServerTransport.http,
        ],
        pathServerName: null,
      );
      expect((keepOnCreate as FailureResult).failure, isA<ValidationFailure>());

      final unsupportedSse = validateAndResolveMcpServerRequest(
        request: const SaveMcpServerRequest(
          name: 'srv',
          transport: McpServerTransport.sse,
          url: 'https://example.com/sse',
        ),
        supportedTransports: const <McpServerTransport>[
          McpServerTransport.stdio,
          McpServerTransport.http,
        ],
        pathServerName: null,
      );
      expect(
        (unsupportedSse as FailureResult).failure,
        isA<ValidationFailure>(),
      );

      final badScheme = validateAndResolveMcpServerRequest(
        request: const SaveMcpServerRequest(
          name: 'srv',
          transport: McpServerTransport.http,
          url: 'javascript:alert(1)',
        ),
        supportedTransports: const <McpServerTransport>[
          McpServerTransport.http,
        ],
        pathServerName: null,
      );
      expect((badScheme as FailureResult).failure, isA<ValidationFailure>());

      final dupHeaders = validateAndResolveMcpServerRequest(
        request: const SaveMcpServerRequest(
          name: 'srv',
          transport: McpServerTransport.http,
          url: 'https://example.com/mcp',
          headers: <McpSecretEntryPatch>[
            McpSecretEntryPatch(key: 'Authorization', value: 'Bearer a'),
            McpSecretEntryPatch(key: 'authorization', value: 'Bearer b'),
          ],
        ),
        supportedTransports: const <McpServerTransport>[
          McpServerTransport.http,
        ],
        pathServerName: null,
      );
      expect((dupHeaders as FailureResult).failure, isA<ValidationFailure>());
    });
  });

  group('ClaudeCodeMcpManager CRUD', () {
    late Directory tempDir;
    late File configFile;
    late ClaudeCodeMcpManager manager;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('claude_mcp_crud_');
      configFile = File(p.join(tempDir.path, '.claude.json'));
      manager = ClaudeCodeMcpManager(
        processRunner: _UnusedProcessRunner(),
        configPathOverride: configFile.path,
      );
    });

    tearDown(() async {
      if (tempDir.existsSync()) await tempDir.delete(recursive: true);
    });

    test('adds, lists masked, edits keeping/replacing/removing secrets, and '
        'removes stdio and remote servers', () async {
      await configFile.writeAsString(
        jsonEncode(<String, Object?>{
          'numStartups': 9,
          'projects': <String, Object?>{
            '/work': <String, Object?>{'trusted': true},
          },
          'mcpServers': <String, Object?>{
            'keep-local': <String, Object?>{
              'type': 'stdio',
              'command': 'node',
              'args': <String>['srv.js', '--token=arg-secret-1'],
              'env': <String, String>{
                'KEEP_ENV': 'keep-env-secret',
                'REPLACE_ENV': 'old-env-secret',
                'DROP_ENV': 'drop-env-secret',
              },
              'timeout': 90000,
            },
          },
        }),
      );

      // List must mask all secrets.
      final listed = (await manager.listServerConfigs()).valueOrNull!;
      expect(listed.supported, isTrue);
      expect(listed.supportedTransports, const <McpServerTransport>[
        McpServerTransport.stdio,
        McpServerTransport.http,
        McpServerTransport.sse,
      ]);
      final serializedList = jsonEncode(listed.toJson());
      for (final secret in const <String>[
        'arg-secret-1',
        'keep-env-secret',
        'old-env-secret',
        'drop-env-secret',
      ]) {
        expect(serializedList, isNot(contains(secret)));
      }
      final existing = listed.servers.single;
      expect(existing.envKeys, const <String>[
        'DROP_ENV',
        'KEEP_ENV',
        'REPLACE_ENV',
      ]);
      expect(existing.hasPreservedExtras, isTrue);

      // Edit: keep arg & KEEP_ENV, replace REPLACE_ENV, drop DROP_ENV, add NEW.
      final updated = await manager.updateServer(
        serverName: 'keep-local',
        request: const SaveMcpServerRequest(
          transport: McpServerTransport.stdio,
          command: 'node',
          args: <McpServerArgInput>[
            McpServerArgInput.literal(value: 'srv.js'),
            McpServerArgInput.keepExisting(originalIndex: 1),
          ],
          env: <McpSecretEntryPatch>[
            McpSecretEntryPatch(key: 'KEEP_ENV', keepExisting: true),
            McpSecretEntryPatch(key: 'REPLACE_ENV', value: 'new-env-secret'),
            McpSecretEntryPatch(key: 'NEW_ENV', value: 'brand-new-secret'),
          ],
        ),
      );
      expect(updated.isSuccess, isTrue);
      expect(File('${configFile.path}.bak').existsSync(), isTrue);

      final rawAfterEdit =
          jsonDecode(await configFile.readAsString()) as Map<String, Object?>;
      expect(rawAfterEdit['numStartups'], 9);
      expect(
        (rawAfterEdit['projects']! as Map<String, Object?>)['/work'],
        <String, Object?>{'trusted': true},
      );
      final localJson =
          (rawAfterEdit['mcpServers']! as Map<String, Object?>)['keep-local']!
              as Map<String, Object?>;
      expect(localJson['timeout'], 90000);
      expect(localJson['args'], <String>['srv.js', '--token=arg-secret-1']);
      expect(localJson['env'], <String, String>{
        'KEEP_ENV': 'keep-env-secret',
        'REPLACE_ENV': 'new-env-secret',
        'NEW_ENV': 'brand-new-secret',
      });

      // Add remote SSE server with query/path secret & header.
      final addedRemote = await manager.addServer(
        request: const SaveMcpServerRequest(
          name: 'remote-sse',
          transport: McpServerTransport.sse,
          url: 'https://hooks.example.com/secret-path?token=query-secret-99',
          headers: <McpSecretEntryPatch>[
            McpSecretEntryPatch(
              key: 'Authorization',
              value: 'Bearer hdr-secret-99',
            ),
          ],
        ),
      );
      expect(addedRemote.isSuccess, isTrue);

      final afterAdd = (await manager.listServerConfigs()).valueOrNull!;
      final remote = afterAdd.servers.firstWhere((s) => s.name == 'remote-sse');
      expect(remote.host, 'https://hooks.example.com');
      expect(remote.urlMasked, isTrue);
      expect(remote.headerKeys, const <String>['Authorization']);
      final afterAddJson = jsonEncode(afterAdd.toJson());
      expect(afterAddJson, isNot(contains('secret-path')));
      expect(afterAddJson, isNot(contains('query-secret-99')));
      expect(afterAddJson, isNot(contains('hdr-secret-99')));

      // Edit remote leaving URL null & header keepExisting preserves both.
      final editedRemote = await manager.updateServer(
        serverName: 'remote-sse',
        request: const SaveMcpServerRequest(
          transport: McpServerTransport.http,
          headers: <McpSecretEntryPatch>[
            McpSecretEntryPatch(key: 'Authorization', keepExisting: true),
            McpSecretEntryPatch(key: 'X-Custom', value: 'custom-val'),
          ],
        ),
      );
      expect(editedRemote.isSuccess, isTrue);
      final rawRemote =
          ((jsonDecode(await configFile.readAsString())
                      as Map<String, Object?>)['mcpServers']!
                  as Map<String, Object?>)['remote-sse']!
              as Map<String, Object?>;
      expect(rawRemote['type'], 'http');
      expect(
        rawRemote['url'],
        'https://hooks.example.com/secret-path?token=query-secret-99',
      );
      expect(rawRemote['headers'], <String, String>{
        'Authorization': 'Bearer hdr-secret-99',
        'X-Custom': 'custom-val',
      });

      // Duplicate add fails with ConflictFailure.
      final dup = await manager.addServer(
        request: const SaveMcpServerRequest(
          name: 'remote-sse',
          transport: McpServerTransport.http,
          url: 'https://other.example.com',
        ),
      );
      expect((dup as FailureResult).failure, isA<ConflictFailure>());

      // Remove server leaves the other entry intact.
      expect(
        (await manager.removeServer(serverName: 'remote-sse')).isSuccess,
        isTrue,
      );
      final afterRemove = (await manager.listServerConfigs()).valueOrNull!;
      expect(afterRemove.servers.map((s) => s.name), <String>['keep-local']);
    });

    test(
      'corrupt JSON is left completely unchanged on add/edit/remove',
      () async {
        const broken = '{broken json';
        await configFile.writeAsString(broken);

        expect(
          (await manager.addServer(
            request: const SaveMcpServerRequest(
              name: 'srv',
              transport: McpServerTransport.stdio,
              command: 'node',
            ),
          )).isFailure,
          isTrue,
        );
        expect(
          (await manager.removeServer(serverName: 'srv')).isFailure,
          isTrue,
        );
        expect(await configFile.readAsString(), broken);
      },
    );
  });

  group('CodexMcpManager CRUD', () {
    late Directory tempDir;
    late File configFile;
    late CodexMcpManager manager;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('codex_mcp_crud_');
      configFile = File(p.join(tempDir.path, 'config.toml'));
      manager = CodexMcpManager(
        processRunner: _UnusedProcessRunner(),
        configPathOverride: configFile.path,
      );
    });

    tearDown(() async {
      if (tempDir.existsSync()) await tempDir.delete(recursive: true);
    });

    test('adds, masks, edits preserving comments/extras/CRLF, and removes '
        'servers including sub-tables', () async {
      const original =
          'model = "gpt-6-luna"\r\n'
          '\r\n'
          '# Keep hive\r\n'
          '[mcp_servers.hive]\r\n'
          'command = "dart"\r\n'
          'args = [\r\n'
          '  "run",\r\n'
          '  "--token=hive-arg-secret"\r\n'
          ']\r\n'
          'env_vars = ["HIVE_SOCKET_PATH"]\r\n'
          'tool_timeout_sec = 86400\r\n'
          '\r\n'
          '[mcp_servers.hive.env]\r\n'
          'KEEP_KEY = "keep-val-123"\r\n'
          'DROP_KEY = "drop-val-456"\r\n'
          '\r\n'
          '[mcp_servers."remote-api"]\r\n'
          'url = "https://api.example.com/private?key=q-secret-789"\r\n'
          'bearer_token_env_var = "MY_TOKEN"\r\n'
          'env = { INLINE = "inline-secret" }\r\n'
          '\r\n'
          '[mcp_servers."remote-api".http_headers]\r\n'
          'Authorization = "Bearer hdr-secret-000"\r\n'
          '\r\n'
          '[mcp_servers."remote-api".env_http_headers]\r\n'
          'X-Env = "ENV_VAR"\r\n'
          '\r\n'
          '[mcp_servers]\r\n'
          'inline_srv = { command = "node" }\r\n'
          '\r\n'
          '[profiles.work]\r\n'
          'approval_policy = "never"\r\n';
      await configFile.writeAsString(original);

      final listed = (await manager.listServerConfigs()).valueOrNull!;
      expect(listed.supportedTransports, const <McpServerTransport>[
        McpServerTransport.stdio,
        McpServerTransport.http,
      ]);
      final serialized = jsonEncode(listed.toJson());
      for (final secret in const <String>[
        'hive-arg-secret',
        'keep-val-123',
        'drop-val-456',
        'q-secret-789',
        '/private',
        'hdr-secret-000',
        'inline-secret',
      ]) {
        expect(serialized, isNot(contains(secret)));
      }
      final inline = listed.servers.firstWhere((s) => s.name == 'inline_srv');
      expect(inline.canEdit, isFalse);
      expect(inline.canRemove, isFalse);

      // SSE is rejected for Codex.
      expect(
        (await manager.addServer(
          request: const SaveMcpServerRequest(
            name: 'sse-srv',
            transport: McpServerTransport.sse,
            url: 'https://example.com/sse',
          ),
        )).isFailure,
        isTrue,
      );

      // Inline entry cannot be edited or removed.
      expect(
        (await manager.updateServer(
          serverName: 'inline_srv',
          request: const SaveMcpServerRequest(
            transport: McpServerTransport.stdio,
            command: 'deno',
          ),
        )).isFailure,
        isTrue,
      );
      expect(
        (await manager.removeServer(serverName: 'inline_srv')).isFailure,
        isTrue,
      );

      // Edit hive keeping arg and KEEP_KEY, dropping DROP_KEY, adding NEW_KEY.
      final editHive = await manager.updateServer(
        serverName: 'hive',
        request: const SaveMcpServerRequest(
          transport: McpServerTransport.stdio,
          command: 'dart',
          args: <McpServerArgInput>[
            McpServerArgInput.literal(value: 'run'),
            McpServerArgInput.keepExisting(originalIndex: 1),
          ],
          env: <McpSecretEntryPatch>[
            McpSecretEntryPatch(key: 'KEEP_KEY', keepExisting: true),
            McpSecretEntryPatch(key: 'NEW_KEY', value: 'new-val-321'),
          ],
        ),
      );
      expect(editHive.isSuccess, isTrue);
      final afterEditHive = await configFile.readAsString();
      expect(afterEditHive, contains('# Keep hive\r\n'));
      expect(afterEditHive, contains('env_vars = ["HIVE_SOCKET_PATH"]\r\n'));
      expect(afterEditHive, contains('tool_timeout_sec = 86400\r\n'));
      expect(
        afterEditHive,
        contains('args = ["run", "--token=hive-arg-secret"]\r\n'),
      );
      expect(afterEditHive, contains('KEEP_KEY = "keep-val-123"\r\n'));
      expect(afterEditHive, contains('NEW_KEY = "new-val-321"\r\n'));
      expect(afterEditHive, isNot(contains('DROP_KEY')));
      expect(afterEditHive, contains('approval_policy = "never"\r\n'));

      // Edit remote keeping URL & Authorization, preserving env_http_headers.
      final editRemote = await manager.updateServer(
        serverName: 'remote-api',
        request: const SaveMcpServerRequest(
          transport: McpServerTransport.http,
          headers: <McpSecretEntryPatch>[
            McpSecretEntryPatch(key: 'Authorization', keepExisting: true),
            McpSecretEntryPatch(key: 'X-Key', value: 'x-val'),
          ],
        ),
      );
      expect(editRemote.isSuccess, isTrue);
      final afterEditRemote = await configFile.readAsString();
      expect(
        afterEditRemote,
        contains('url = "https://api.example.com/private?key=q-secret-789"'),
      );
      expect(afterEditRemote, contains('bearer_token_env_var = "MY_TOKEN"'));
      expect(
        afterEditRemote,
        contains('[mcp_servers."remote-api".env_http_headers]'),
      );
      expect(
        afterEditRemote,
        contains('Authorization = "Bearer hdr-secret-000"'),
      );
      expect(afterEditRemote, contains('X-Key = "x-val"'));

      // Remove remote removes its main section AND all its sub-tables.
      expect(
        (await manager.removeServer(serverName: 'remote-api')).isSuccess,
        isTrue,
      );
      final afterRemove = await configFile.readAsString();
      expect(afterRemove, isNot(contains('remote-api')));
      expect(afterRemove, contains('[mcp_servers.hive]'));
      expect(afterRemove, contains('[profiles.work]'));
    });
  });

  group('AntigravityMcpManager CRUD', () {
    late Directory tempDir;
    late File configFile;
    late AntigravityMcpManager manager;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('agy_mcp_crud_');
      configFile = File(p.join(tempDir.path, 'mcp_config.json'));
      manager = AntigravityMcpManager(
        processRunner: _UnusedProcessRunner(),
        configPathOverride: configFile.path,
      );
    });

    tearDown(() async {
      if (tempDir.existsSync()) await tempDir.delete(recursive: true);
    });

    test('writes serverUrl without type, preserves timeoutSeconds & disabled, '
        'and rejects sse', () async {
      expect(
        (await manager.addServer(
          request: const SaveMcpServerRequest(
            name: 'bad-sse',
            transport: McpServerTransport.sse,
            url: 'https://example.com/sse',
          ),
        )).isFailure,
        isTrue,
      );

      final added = await manager.addServer(
        request: const SaveMcpServerRequest(
          name: 'docs',
          transport: McpServerTransport.http,
          url: 'https://docs.example.com/mcp?token=agy-url-secret',
          headers: <McpSecretEntryPatch>[
            McpSecretEntryPatch(key: 'Authorization', value: 'Bearer agy-hdr'),
          ],
        ),
      );
      expect(added.isSuccess, isTrue);

      final raw =
          jsonDecode(await configFile.readAsString()) as Map<String, Object?>;
      final docs =
          (raw['mcpServers']! as Map<String, Object?>)['docs']!
              as Map<String, Object?>;
      expect(docs.containsKey('type'), isFalse);
      expect(docs.containsKey('url'), isFalse);
      expect(
        docs['serverUrl'],
        'https://docs.example.com/mcp?token=agy-url-secret',
      );

      // Inject Antigravity-specific extras and ensure edit keeps them.
      docs['timeoutSeconds'] = -1;
      docs['disabled'] = true;
      await configFile.writeAsString(jsonEncode(raw));

      final listed = (await manager.listServerConfigs()).valueOrNull!;
      final entry = listed.servers.single;
      expect(entry.enabled, isFalse);
      expect(entry.host, 'https://docs.example.com');
      expect(entry.urlMasked, isTrue);
      expect(entry.hasPreservedExtras, isTrue);
      expect(jsonEncode(listed.toJson()), isNot(contains('agy-url-secret')));
      expect(jsonEncode(listed.toJson()), isNot(contains('agy-hdr')));

      final updated = await manager.updateServer(
        serverName: 'docs',
        request: const SaveMcpServerRequest(
          transport: McpServerTransport.http,
          headers: <McpSecretEntryPatch>[
            McpSecretEntryPatch(key: 'Authorization', keepExisting: true),
          ],
        ),
      );
      expect(updated.isSuccess, isTrue);
      final rawAfter =
          jsonDecode(await configFile.readAsString()) as Map<String, Object?>;
      final docsAfter =
          (rawAfter['mcpServers']! as Map<String, Object?>)['docs']!
              as Map<String, Object?>;
      expect(docsAfter['timeoutSeconds'], -1);
      expect(docsAfter['disabled'], isTrue);
      expect(
        docsAfter['serverUrl'],
        'https://docs.example.com/mcp?token=agy-url-secret',
      );
      expect(docsAfter['headers'], <String, String>{
        'Authorization': 'Bearer agy-hdr',
      });

      expect(
        (await manager.removeServer(serverName: 'docs')).isSuccess,
        isTrue,
      );
      final afterRemove = (await manager.listServerConfigs()).valueOrNull!;
      expect(afterRemove.servers, isEmpty);
    });
  });
}
