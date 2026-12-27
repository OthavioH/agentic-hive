import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/antigravity_mcp_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/claude_code_mcp_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/codex_mcp_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('MCP manager helpers', () {
    test('validateMcpServerName accepts safe names and rejects bad ones', () {
      expect(validateMcpServerName('hive').isSuccess, isTrue);
      expect(validateMcpServerName('my-server_2.0:mcp').isSuccess, isTrue);
      expect(validateMcpServerName('').isFailure, isTrue);
      expect(validateMcpServerName('  ').isFailure, isTrue);
      expect(validateMcpServerName('--flag').isFailure, isTrue);
      expect(validateMcpServerName('bad/name').isFailure, isTrue);
      expect(validateMcpServerName(r'bad\name').isFailure, isTrue);
      expect(validateMcpServerName('has space').isFailure, isTrue);
      expect(validateMcpServerName('bad\nname').isFailure, isTrue);
    });

    test('sanitizeMcpHost keeps only scheme://host[:port]', () {
      expect(
        sanitizeMcpHost(
          'https://user:secretpass@API.Example.com:443/v1/secret?token=abc#frag',
        ),
        'https://api.example.com',
      );
      expect(
        sanitizeMcpHost('http://localhost:8080/mcp?key=xyz'),
        'http://localhost:8080',
      );
      expect(
        sanitizeMcpHost('wss://ws.example.com:443/stream'),
        'wss://ws.example.com',
      );
      expect(sanitizeMcpHost('stdio:///usr/bin/node'), isNull);
      expect(sanitizeMcpHost('not a url'), isNull);
    });

    test('sanitizeMcpReason strips ANSI, URLs, Bearer and secrets', () {
      final sanitized = sanitizeMcpReason(
        '\x1B[31mFailed\x1B[0m  connecting to '
        'https://user:pass@api.example.com/secret?apiKey=qsecret123 '
        'with Bearer tok-999 and token=inline-secret and sk-known-value',
        secrets: const <String>['sk-known-value'],
      );
      expect(sanitized, isNotNull);
      expect(sanitized, isNot(contains('\x1B')));
      expect(sanitized, isNot(contains('qsecret123')));
      expect(sanitized, isNot(contains('tok-999')));
      expect(sanitized, isNot(contains('inline-secret')));
      expect(sanitized, isNot(contains('sk-known-value')));
      expect(sanitized, isNot(contains('/secret')));
      expect(sanitized, contains('https://api.example.com'));
      expect(sanitized, contains('[REDACTED]'));

      final long = sanitizeMcpReason('x' * 500);
      expect(long!.length, maxMcpReasonLength);
      expect(long.endsWith('...'), isTrue);
    });

    test('HarnessMcpManagerRegistry looks up managers by HarnessId', () {
      final runner = _RecordingProcessRunner(
        (_, _) => const ProcessRunResult(exitCode: 0, stdout: '', stderr: ''),
      );
      final registry = HarnessMcpManagerRegistry([
        ClaudeCodeMcpManager(processRunner: runner),
        CodexMcpManager(processRunner: runner),
        AntigravityMcpManager(processRunner: runner),
      ]);

      expect(registry[HarnessId.claudeCode], isA<ClaudeCodeMcpManager>());
      expect(registry[HarnessId.codex], isA<CodexMcpManager>());
      expect(registry[HarnessId.antigravity], isA<AntigravityMcpManager>());
      expect(registry[HarnessId.geminiCli], isNull);
    });
  });

  group('ClaudeCodeMcpManager', () {
    late Directory tempDir;
    late Directory workspaceDir;
    late File configFile;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('claude_mcp_mgr_');
      workspaceDir = Directory(p.join(tempDir.path, 'repo'))..createSync();
      configFile = File(p.join(tempDir.path, '.claude.json'));
    });

    tearDown(() async {
      if (tempDir.existsSync()) await tempDir.delete(recursive: true);
    });

    test('lists all 5 statuses and scrubs secrets from config and '
        'CLI output', () async {
      const envSecret = 'sk-super-secret-env-value';
      const headerSecret = 'hdr-secret-bearer-value';
      const argSecret = 'arg-secret-token-value';
      const querySecret = 'query-secret-api-key';
      await configFile.writeAsString(
        jsonEncode(<String, Object?>{
          'numStartups': 7,
          'mcpServers': <String, Object?>{
            'hive': <String, Object?>{
              'type': 'stdio',
              'command': 'dart',
              'args': <String>['run', 'hive_mcp.dart'],
            },
            'docs': <String, Object?>{
              'type': 'http',
              'url':
                  'https://u:p@docs.example.com:8443/private?key=$querySecret',
              'headers': <String, String>{
                'Authorization': 'Bearer $headerSecret',
              },
            },
            'oauth-srv': <String, Object?>{
              'type': 'sse',
              'url': 'https://auth.example.com/sse',
            },
            'off-srv': <String, Object?>{
              'type': 'stdio',
              'command': 'node',
              'args': <String>['--token=$argSecret'],
              'env': <String, String>{'API_KEY': envSecret},
            },
          },
          'projects': <String, Object?>{
            workspaceDir.path: <String, Object?>{
              'allowedTools': <String>['Read'],
              'disabledMcpServers': <String>['off-srv'],
            },
          },
        }),
      );
      await File(p.join(workspaceDir.path, '.mcp.json')).writeAsString(
        jsonEncode(<String, Object?>{
          'mcpServers': <String, Object?>{
            'pending-proj': <String, Object?>{
              'type': 'stdio',
              'command': 'npx',
              'args': <String>['proj-mcp'],
            },
          },
        }),
      );

      final runner = _RecordingProcessRunner((exe, args) {
        expect(args, const <String>['mcp', 'list']);
        return const ProcessRunResult(
          exitCode: 0,
          stdout:
              '''
hive: dart run hive_mcp.dart - ✓ Connected
docs: https://docs.example.com/private?key=$querySecret - ✗ Failed to connect: bad key $envSecret $headerSecret $querySecret
oauth-srv: https://auth.example.com/sse - ! Needs authentication
off-srv: node --token=$argSecret - ○ Disabled
pending-proj: npx proj-mcp - ⏸ Pending approval
''',
          stderr: '',
        );
      });

      final manager = ClaudeCodeMcpManager(
        processRunner: runner,
        configPathOverride: configFile.path,
      );
      final res = await manager.listServers(
        executablePath: 'claude',
        folderPath: workspaceDir.path,
      );
      expect(res.isSuccess, isTrue);
      final response = res.valueOrNull!;
      expect(response.defaultReach, McpServerReach.thisFolder);
      expect(response.servers.first.name, 'hive');
      expect(response.servers.first.isHive, isTrue);

      final byName = {for (final s in response.servers) s.name: s};
      expect(byName['hive']!.status, McpServerStatus.connected);
      expect(byName['hive']!.reason, isNull);
      expect(byName['docs']!.status, McpServerStatus.failed);
      expect(byName['docs']!.host, 'https://docs.example.com:8443');
      expect(byName['oauth-srv']!.status, McpServerStatus.waitingForSignIn);
      expect(byName['off-srv']!.status, McpServerStatus.off);
      expect(byName['off-srv']!.enabled, isFalse);
      expect(byName['pending-proj']!.status, McpServerStatus.unknown);
      expect(
        byName['pending-proj']!.reason,
        'Pending approval in Claude Code.',
      );

      final serialized = jsonEncode(response.toJson());
      for (final secret in const <String>[
        envSecret,
        headerSecret,
        argSecret,
        querySecret,
        '/private',
        'u:p@',
      ]) {
        expect(serialized, isNot(contains(secret)));
      }
    });

    test(
      'setServerEnabled updates disabledMcpServers and preserves other keys',
      () async {
        final windowsStyleKey = p.style == p.Style.windows
            ? workspaceDir.path.replaceAll(r'\', '/').toUpperCase()
            : workspaceDir.path;
        await configFile.writeAsString(
          jsonEncode(<String, Object?>{
            'numStartups': 42,
            'unknownTopLevel': <String, Object?>{'keep': true},
            'mcpServers': <String, Object?>{
              'hive': <String, Object?>{'command': 'dart'},
              'docs': <String, Object?>{'url': 'https://docs.example.com'},
            },
            'projects': <String, Object?>{
              windowsStyleKey: <String, Object?>{
                'hasTrustDialogAccepted': true,
                'disabledMcpServers': <String>['other'],
                'customField': 123,
              },
              '/another/project': <String, Object?>{
                'disabledMcpServers': <String>['hive'],
              },
            },
          }),
        );

        final runner = _RecordingProcessRunner(
          (_, _) => const ProcessRunResult(exitCode: 0, stdout: '', stderr: ''),
        );
        final manager = ClaudeCodeMcpManager(
          processRunner: runner,
          configPathOverride: configFile.path,
        );

        final off = await manager.setServerEnabled(
          executablePath: 'claude',
          folderPath: workspaceDir.path,
          serverName: 'hive',
          enabled: false,
        );
        expect(off.isSuccess, isTrue);
        expect(File('${configFile.path}.bak').existsSync(), isTrue);

        var decoded =
            jsonDecode(await configFile.readAsString()) as Map<String, Object?>;
        expect(decoded['numStartups'], 42);
        expect(decoded['unknownTopLevel'], <String, Object?>{'keep': true});
        final projects = decoded['projects']! as Map<String, Object?>;
        final proj = projects[windowsStyleKey]! as Map<String, Object?>;
        expect(proj['hasTrustDialogAccepted'], isTrue);
        expect(proj['customField'], 123);
        expect(proj['disabledMcpServers'], <String>['other', 'hive']);
        expect(
          (projects['/another/project']!
              as Map<String, Object?>)['disabledMcpServers'],
          <String>['hive'],
        );
        expect(
          await manager.isServerExplicitlyDisabled(
            executablePath: null,
            folderPath: workspaceDir.path,
            serverName: 'hive',
          ),
          isTrue,
        );
        expect(runner.calls, isEmpty);

        final on = await manager.setServerEnabled(
          executablePath: 'claude',
          folderPath: workspaceDir.path,
          serverName: 'hive',
          enabled: true,
        );
        expect(on.isSuccess, isTrue);
        decoded =
            jsonDecode(await configFile.readAsString()) as Map<String, Object?>;
        final updatedProj =
            (decoded['projects']! as Map<String, Object?>)[windowsStyleKey]!
                as Map<String, Object?>;
        expect(updatedProj['disabledMcpServers'], <String>['other']);
      },
    );

    test('setServerEnabled leaves corrupt JSON untouched', () async {
      const broken = '{not valid json';
      await configFile.writeAsString(broken);
      final manager = ClaudeCodeMcpManager(
        processRunner: _RecordingProcessRunner(
          (_, _) => const ProcessRunResult(exitCode: 0, stdout: '', stderr: ''),
        ),
        configPathOverride: configFile.path,
      );

      final res = await manager.setServerEnabled(
        executablePath: 'claude',
        folderPath: workspaceDir.path,
        serverName: 'hive',
        enabled: false,
      );
      expect(res, isA<FailureResult<void>>());
      expect((res as FailureResult<void>).failure, isA<ValidationFailure>());
      expect(await configFile.readAsString(), broken);
    });
  });

  group('CodexMcpManager', () {
    late Directory tempDir;
    late Directory workspaceDir;
    late File configFile;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('codex_mcp_mgr_');
      workspaceDir = Directory(p.join(tempDir.path, 'repo'))..createSync();
      configFile = File(p.join(tempDir.path, 'config.toml'));
    });

    tearDown(() async {
      if (tempDir.existsSync()) await tempDir.delete(recursive: true);
    });

    test(
      'parses TOML and codex mcp list JSON without leaking secrets',
      () async {
        const envSecret = 'codex-env-secret-111';
        const headerSecret = 'codex-header-secret-222';
        const querySecret = 'codex-query-secret-333';
        await configFile.writeAsString('''
model = "gpt-6-luna"

# Keep this comment
[mcp_servers.hive]
command = "dart"
args = ["run", "hive_mcp.dart"]

[mcp_servers."docs-api"]
url = "https://u:p@docs.example.com/v1?token=$querySecret"
enabled = true

[mcp_servers."docs-api".env]
API_KEY = "$envSecret"

[mcp_servers."docs-api".http_headers]
Authorization = "Bearer $headerSecret"

[mcp_servers.'off-server']
command = "node"
enabled = false
''');

        final runner = _RecordingProcessRunner((exe, args) {
          expect(args, const <String>['mcp', 'list', '--json']);
          return ProcessRunResult(
            exitCode: 0,
            stdout: jsonEncode(<Map<String, Object?>>[
              <String, Object?>{
                'name': 'hive',
                'enabled': true,
                'auth_status': 'unsupported',
                'transport': <String, Object?>{
                  'type': 'stdio',
                  'command': 'dart',
                  'args': <String>['run', 'hive_mcp.dart'],
                  'env': <String, String>{'SECRET': envSecret},
                },
              },
              <String, Object?>{
                'name': 'docs-api',
                'enabled': true,
                'auth_status': 'not_logged_in',
                'transport': <String, Object?>{
                  'type': 'http',
                  'url': 'https://docs.example.com/v1?token=$querySecret',
                },
              },
              <String, Object?>{
                'name': 'off-server',
                'enabled': false,
                'auth_status': 'not_logged_in',
              },
            ]),
            stderr: '',
          );
        });

        final manager = CodexMcpManager(
          processRunner: runner,
          configPathOverride: configFile.path,
        );
        final res = await manager.listServers(
          executablePath: 'codex',
          folderPath: workspaceDir.path,
        );
        expect(res.isSuccess, isTrue);
        final response = res.valueOrNull!;
        expect(response.defaultReach, McpServerReach.allFolders);

        final byName = {for (final s in response.servers) s.name: s};
        expect(
          byName.keys,
          unorderedEquals(['hive', 'docs-api', 'off-server']),
        );
        expect(byName['hive']!.status, McpServerStatus.unknown);
        expect(byName['docs-api']!.status, McpServerStatus.waitingForSignIn);
        expect(byName['docs-api']!.host, 'https://docs.example.com');
        expect(byName['off-server']!.status, McpServerStatus.off);

        final serialized = jsonEncode(response.toJson());
        for (final secret in const <String>[
          envSecret,
          headerSecret,
          querySecret,
          'u:p@',
          '/v1',
        ]) {
          expect(serialized, isNot(contains(secret)));
        }
      },
    );

    test(
      'setServerEnabled preserves comments, unknown sections, and CRLF',
      () async {
        const original =
            'model = "gpt-6-luna"\r\n'
            '\r\n'
            '# Hive server\r\n'
            '[mcp_servers.hive]\r\n'
            'command = "dart"\r\n'
            'args = ["run", "hive_mcp.dart"]\r\n'
            '\r\n'
            '[mcp_servers.hive.env]\r\n'
            'FOO = "bar"\r\n'
            '\r\n'
            '[mcp_servers."docs"]\r\n'
            'url = "https://docs.example.com"\r\n'
            'enabled = true # keep inline comment\r\n'
            '\r\n'
            '[profiles.work]\r\n'
            'approval_policy = "never"\r\n';
        await configFile.writeAsString(original);

        final manager = CodexMcpManager(
          processRunner: _RecordingProcessRunner(
            (_, _) =>
                const ProcessRunResult(exitCode: 0, stdout: '', stderr: ''),
          ),
          configPathOverride: configFile.path,
        );

        final r1 = await manager.setServerEnabled(
          executablePath: 'codex',
          folderPath: workspaceDir.path,
          serverName: 'hive',
          enabled: false,
        );
        expect(r1.isSuccess, isTrue);
        expect(File('${configFile.path}.bak').existsSync(), isTrue);

        final afterHiveOff = await configFile.readAsString();
        expect(afterHiveOff, contains('# Hive server\r\n'));
        expect(
          afterHiveOff,
          contains(
            'args = ["run", "hive_mcp.dart"]\r\n'
            'enabled = false\r\n'
            '\r\n'
            '[mcp_servers.hive.env]',
          ),
        );
        expect(afterHiveOff, contains('approval_policy = "never"\r\n'));
        expect(
          await manager.isServerExplicitlyDisabled(
            executablePath: null,
            folderPath: workspaceDir.path,
            serverName: 'hive',
          ),
          isTrue,
        );

        final r2 = await manager.setServerEnabled(
          executablePath: 'codex',
          folderPath: workspaceDir.path,
          serverName: 'docs',
          enabled: false,
        );
        expect(r2.isSuccess, isTrue);
        final afterDocsOff = await configFile.readAsString();
        expect(
          afterDocsOff,
          contains('enabled = false # keep inline comment\r\n'),
        );
      },
    );

    test('refuses inline TOML table without modifying config', () async {
      const original = '[mcp_servers]\ninline = { command = "node" }\n';
      await configFile.writeAsString(original);
      final manager = CodexMcpManager(
        processRunner: _RecordingProcessRunner(
          (_, _) => const ProcessRunResult(exitCode: 0, stdout: '', stderr: ''),
        ),
        configPathOverride: configFile.path,
      );
      final res = await manager.setServerEnabled(
        executablePath: 'codex',
        folderPath: workspaceDir.path,
        serverName: 'inline',
        enabled: false,
      );
      expect(res, isA<FailureResult<void>>());
      expect((res as FailureResult<void>).failure, isA<ValidationFailure>());
      expect(await configFile.readAsString(), original);
    });
  });

  group('AntigravityMcpManager', () {
    test('parses table without exposing stdio args or URL secrets', () async {
      final runner = _RecordingProcessRunner((_, args) {
        expect(args, const <String>['mcp', 'list']);
        return const ProcessRunResult(
          exitCode: 0,
          stdout: '''
NAME      TYPE   STATUS    COMMAND/URL
------------------------------------------------
hive      stdio  enabled   dart run /secret/path/hive_mcp.dart --token=abc123
remote    http   disabled  https://user:pw@api.example.com/v1?secret=xyz987
''',
          stderr: '',
        );
      });

      final manager = AntigravityMcpManager(processRunner: runner);
      final res = await manager.listServers(
        executablePath: 'agy',
        folderPath: '/tmp/repo',
      );
      expect(res.isSuccess, isTrue);
      final response = res.valueOrNull!;
      expect(response.defaultReach, McpServerReach.allFolders);
      final byName = {for (final s in response.servers) s.name: s};
      expect(byName['hive']!.isHive, isTrue);
      expect(byName['hive']!.status, McpServerStatus.unknown);
      expect(byName['hive']!.host, isNull);
      expect(byName['remote']!.status, McpServerStatus.off);
      expect(byName['remote']!.host, 'https://api.example.com');

      final json = jsonEncode(response.toJson());
      expect(json, isNot(contains('abc123')));
      expect(json, isNot(contains('xyz987')));
      expect(json, isNot(contains('user:pw')));
      expect(json, isNot(contains('/secret/path')));
    });

    test('calls agy mcp enable/disable and rejects leading dashes', () async {
      final runner = _RecordingProcessRunner(
        (_, _) => const ProcessRunResult(exitCode: 0, stdout: '', stderr: ''),
      );
      final manager = AntigravityMcpManager(processRunner: runner);

      expect(
        (await manager.setServerEnabled(
          executablePath: 'agy',
          folderPath: '/tmp/repo',
          serverName: '--evil',
          enabled: false,
        )).isFailure,
        isTrue,
      );
      expect(runner.calls, isEmpty);

      expect(
        (await manager.setServerEnabled(
          executablePath: 'agy',
          folderPath: '/tmp/repo',
          serverName: 'hive',
          enabled: false,
        )).isSuccess,
        isTrue,
      );
      expect(runner.calls.last, const <String>['mcp', 'disable', 'hive']);

      expect(
        (await manager.setServerEnabled(
          executablePath: 'agy',
          folderPath: '/tmp/repo',
          serverName: 'hive',
          enabled: true,
        )).isSuccess,
        isTrue,
      );
      expect(runner.calls.last, const <String>['mcp', 'enable', 'hive']);
    });
  });
}

final class _RecordingProcessRunner implements ProcessRunner {
  new(this._handler);

  final ProcessRunResult Function(String executable, List<String> arguments)
  _handler;
  final List<List<String>> calls = <List<String>>[];

  @override
  Future<ProcessRunResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
    String? workingDirectory,
    Map<String, String>? environment,
  }) async {
    calls.add(List<String>.of(arguments));
    return _handler(executable, arguments);
  }
}
