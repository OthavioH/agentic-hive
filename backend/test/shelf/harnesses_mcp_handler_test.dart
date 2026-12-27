import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/api/harnesses/harnesses_handler.dart';
import 'package:agentic_hive_backend/src/data/harnesses/antigravity_mcp_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/claude_code_mcp_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/codex_mcp_manager.dart';
import 'package:agentic_hive_backend/src/db/database_health_check.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_detector.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_backend/src/http/api_handler.dart';
import 'package:agentic_hive_backend/src/http/handlers/shutdown_handler.dart';
import 'package:agentic_hive_backend/src/http/handlers/status_handler.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  late Directory tempDir;
  late File claudeConfig;
  late File codexConfig;
  late File agyConfig;
  late Handler app;
  late List<LogRecord> logs;
  late List<HarnessId> changedHarnesses;
  final now = DateTime.utc(2026, 12, 27, 12);

  const envSecret = 'sk-http-env-secret-111';
  const hdrSecret = 'Bearer http-hdr-secret-222';
  const urlSecret = 'http-url-token-333';
  const argSecret = 'http-arg-secret-444';

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('harnesses_mcp_http_');
    claudeConfig = File(p.join(tempDir.path, '.claude.json'));
    codexConfig = File(p.join(tempDir.path, 'config.toml'));
    agyConfig = File(p.join(tempDir.path, 'mcp_config.json'));

    await claudeConfig.writeAsString(
      jsonEncode(<String, Object?>{
        'mcpServers': <String, Object?>{
          'ns:docs': <String, Object?>{
            'type': 'http',
            'url': 'https://docs.example.com/secret-path?token=$urlSecret',
            'headers': <String, String>{'Authorization': hdrSecret},
          },
        },
      }),
    );

    final runner = _UnusedRunner();
    final managers = HarnessMcpManagerRegistry([
      ClaudeCodeMcpManager(
        processRunner: runner,
        configPathOverride: claudeConfig.path,
      ),
      CodexMcpManager(
        processRunner: runner,
        configPathOverride: codexConfig.path,
      ),
      AntigravityMcpManager(
        processRunner: runner,
        configPathOverride: agyConfig.path,
      ),
    ]);

    changedHarnesses = <HarnessId>[];
    final service = DefaultHarnessService(
      detectors: <HarnessDetector>[
        _StubDetector(HarnessId.claudeCode, now),
        _StubDetector(HarnessId.codex, now),
        _StubDetector(HarnessId.geminiCli, now),
        _StubDetector(HarnessId.antigravity, now),
      ],
      mcpManagers: managers,
      onMcpServersChanged: (id) async => changedHarnesses.add(id),
      now: () => now,
    );
    addTearDown(service.dispose);

    app = buildApiHandler(
      statusHandler: StatusHandler(
        databaseHealthCheck: _OkDb(),
        version: '0.1.0',
        dataDir: tempDir.path,
        startedAt: now,
      ),
      shutdownHandler: ShutdownHandler(onShutdown: () async {}),
      webSocketHandler: (_) => Response.notFound('ws'),
      harnessesHandler: HarnessesHandler(harnessService: service),
    );

    logs = <LogRecord>[];
    final sub = Logger.root.onRecord.listen(logs.add);
    addTearDown(sub.cancel);
  });

  tearDown(() async {
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  test('GET, POST, PUT, DELETE manage MCP servers without exposing or logging '
      'secrets', () async {
    // GET masks URL, headers, env, and secret args.
    final getRes = await app(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/harnesses/claude_code/mcp/servers'),
      ),
    );
    expect(getRes.statusCode, 200);
    final getBody = await getRes.readAsString();
    for (final secret in const <String>[urlSecret, hdrSecret, '/secret-path']) {
      expect(getBody, isNot(contains(secret)));
    }
    final listed = HarnessMcpConfigListResponse.fromJson(
      jsonDecode(getBody) as Map<String, Object?>,
    );
    expect(listed.servers.single.name, 'ns:docs');
    expect(listed.servers.single.host, 'https://docs.example.com');
    expect(listed.servers.single.headerKeys, const <String>['Authorization']);

    // POST adds a local stdio server with env & secret arg.
    final postRes = await app(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/harnesses/claude_code/mcp/servers'),
        body: jsonEncode(
          const SaveMcpServerRequest(
            name: 'local-tool',
            transport: McpServerTransport.stdio,
            command: 'node',
            args: <McpServerArgInput>[
              McpServerArgInput.literal(value: 'index.js'),
              McpServerArgInput.literal(value: '--api-key'),
              McpServerArgInput.literal(value: argSecret),
            ],
            env: <McpSecretEntryPatch>[
              McpSecretEntryPatch(key: 'API_KEY', value: envSecret),
            ],
          ).toJson(),
        ),
      ),
    );
    expect(postRes.statusCode, 201);
    final postBody = await postRes.readAsString();
    expect(postBody, isNot(contains(envSecret)));
    expect(postBody, isNot(contains(argSecret)));
    expect(changedHarnesses, <HarnessId>[HarnessId.claudeCode]);

    // PUT encoded name keeps existing secret URL & header unchanged.
    final putRes = await app(
      Request(
        'PUT',
        Uri.parse(
          'http://localhost/api/v1/harnesses/claude_code/mcp/servers/ns%3Adocs',
        ),
        body: jsonEncode(
          const SaveMcpServerRequest(
            transport: McpServerTransport.http,
            headers: <McpSecretEntryPatch>[
              McpSecretEntryPatch(key: 'Authorization', keepExisting: true),
            ],
          ).toJson(),
        ),
      ),
    );
    expect(putRes.statusCode, 200);
    final putBody = await putRes.readAsString();
    expect(putBody, isNot(contains(urlSecret)));
    expect(putBody, isNot(contains(hdrSecret)));

    // Confirm raw config still holds original URL and header verbatim.
    final raw =
        jsonDecode(await claudeConfig.readAsString()) as Map<String, Object?>;
    final docs =
        (raw['mcpServers']! as Map<String, Object?>)['ns:docs']!
            as Map<String, Object?>;
    expect(
      docs['url'],
      'https://docs.example.com/secret-path?token=$urlSecret',
    );
    expect(docs['headers'], <String, String>{'Authorization': hdrSecret});

    // DELETE removes encoded name cleanly.
    final deleteRes = await app(
      Request(
        'DELETE',
        Uri.parse(
          'http://localhost/api/v1/harnesses/claude_code/mcp/servers/ns%3Adocs',
        ),
      ),
    );
    expect(deleteRes.statusCode, 200);
    final afterDelete = HarnessMcpConfigListResponse.fromJson(
      jsonDecode(await deleteRes.readAsString()) as Map<String, Object?>,
    );
    expect(afterDelete.servers.map((s) => s.name), <String>['local-tool']);

    // Logs must never contain any secret value.
    for (final record in logs) {
      final line = '${record.message} ${record.object} ${record.error}';
      for (final secret in const <String>[
        envSecret,
        hdrSecret,
        urlSecret,
        argSecret,
        '/secret-path',
      ]) {
        expect(line, isNot(contains(secret)));
      }
    }
  });

  test(
    'returns honest unsupported status for gemini_cli and 409 on mutations',
    () async {
      final getRes = await app(
        Request(
          'GET',
          Uri.parse('http://localhost/api/v1/harnesses/gemini_cli/mcp/servers'),
        ),
      );
      expect(getRes.statusCode, 200);
      final listed = HarnessMcpConfigListResponse.fromJson(
        jsonDecode(await getRes.readAsString()) as Map<String, Object?>,
      );
      expect(listed.supported, isFalse);

      final postRes = await app(
        Request(
          'POST',
          Uri.parse('http://localhost/api/v1/harnesses/gemini_cli/mcp/servers'),
          body: jsonEncode(
            const SaveMcpServerRequest(
              name: 'srv',
              transport: McpServerTransport.stdio,
              command: 'node',
            ).toJson(),
          ),
        ),
      );
      expect(postRes.statusCode, 409);
    },
  );

  test('returns 400 on invalid JSON and 404 on unknown harness', () async {
    final badJson = await app(
      Request(
        'POST',
        Uri.parse('http://localhost/api/v1/harnesses/codex/mcp/servers'),
        body: '{not-json',
      ),
    );
    expect(badJson.statusCode, 400);

    final unknown = await app(
      Request(
        'GET',
        Uri.parse('http://localhost/api/v1/harnesses/unknown/mcp/servers'),
      ),
    );
    expect(unknown.statusCode, 404);
  });
}

final class _UnusedRunner implements ProcessRunner {
  @override
  Future<ProcessRunResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
    String? workingDirectory,
    Map<String, String>? environment,
  }) => throw StateError('Must not run CLI');
}

final class _StubDetector implements HarnessDetector {
  const new(this.id, this._now);

  @override
  final HarnessId id;
  final DateTime _now;

  @override
  Future<String?> locateExecutable() async => id.wireName;

  @override
  Future<HarnessInfo> detect() async => HarnessInfo(
    id: id,
    displayName: id.displayName,
    status: HarnessStatus.ready,
    executablePath: id.wireName,
    checkedAt: _now,
  );

  @override
  void setExecutableOverride(String? path) {}
}

final class _OkDb implements DatabaseHealthCheck {
  @override
  Future<DatabaseStatus> check() async =>
      const DatabaseStatus(ok: true, schemaVersion: 1);
}
