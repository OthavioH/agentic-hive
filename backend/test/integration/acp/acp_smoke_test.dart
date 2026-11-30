@Tags(['acp_smoke'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/data/nodes/os_process_platform.dart';
import 'package:agentic_hive_backend/src/mcp/hive_mcp_locator.dart';
import 'package:test/test.dart';

import '../../unit/acp/acp_capture.dart';

/// Real ACP harnesses. Owner only: the agent never runs this file (see
/// `docs/research/acp-harness-findings.md`).
typedef _Harness = ({String name, String executable, List<String> args});

const _harnesses = <_Harness>[
  (name: 'antigravity', executable: 'agy', args: ['acp']),
  (name: 'claude_code', executable: 'claude-agent-acp', args: <String>[]),
  (name: 'codex', executable: 'codex-acp', args: <String>[]),
];

const _prompt =
    'Write a short plan, then create smoke.txt containing ok in the working '
    'directory, then call the hive MCP tool report_result with status success '
    'and summary smoke.';

void main() {
  for (final harness in _harnesses) {
    test(
      '${harness.name} ACP smoke run',
      () => _runSmoke(harness),
      timeout: const Timeout(Duration(minutes: 10)),
    );
  }
}

Future<void> _runSmoke(_Harness harness) async {
  // Second lock: `--run-skipped` alone must not spawn anything.
  if (Platform.environment['HIVE_ACP_SMOKE'] != '1') {
    markTestSkipped('Set HIVE_ACP_SMOKE=1 (owner only)');
    return;
  }

  final command = HiveMcpLocator().resolve().fold(
    onSuccess: (command) => command,
    onFailure: (failure) => fail('Cannot start hive-mcp: ${failure.message}'),
  );

  final tmp = await Directory.systemTemp.createTemp('acp-smoke-');
  final platform = currentProcessPlatform();
  final Process process;
  try {
    process = await platform.start(
      harness.executable,
      harness.args,
      workingDirectory: tmp.path,
    );
  } on ProcessException catch (error) {
    await tmp.delete(recursive: true);
    fail(
      '${harness.executable} is not installed or not on PATH '
      '(${error.message}). Ask the human; never install it or use npx.',
    );
  }
  // A tear-down also runs on a test Timeout; the body's `finally` does not.
  addTearDown(() async {
    await platform.terminateTree(process);
    await tmp.delete(recursive: true);
  });

  final raw = <AcpRawLine>[];
  final permissions = <AcpPermissionRequest>[];
  final updates = <AcpSessionUpdate>[];
  final stderrBuffer = StringBuffer();
  final stderrSub = process.stderr
      .transform(utf8.decoder)
      .listen(stderrBuffer.write);

  final client = AcpClient(
    input: process.stdout,
    output: process.stdin,
    onAgentRequest: (request) async {
      switch (request) {
        case AcpPermissionRequest():
          permissions.add(request);
          if (request.options.isEmpty) {
            return AcpPermissionRequest.cancelled();
          }
          final option = request.options.firstWhere(
            (option) => option.kind == 'allow_once',
            orElse: () => request.options.first,
          );
          return AcpPermissionRequest.selected(option.optionId);
        case AcpQuestionRequest():
          return AcpQuestionRequest.declined();
        default:
          throw AcpRpcError.methodNotFound(request.method);
      }
    },
  );
  final rawSub = client.rawLines.listen(raw.add);
  final updateSub = client.updates.listen(updates.add);

  try {
    final AcpInitializeResult init;
    try {
      init = await client.initialize(
        clientName: 'agentic-hive-smoke',
        clientVersion: '0',
      );
    } on Object catch (error) {
      stdout.writeln('initialize failed: $error');
      fail('${harness.name}: initialize failed (check the auth message).');
    }
    stdout
      ..writeln('agentInfo: ${init.raw['agentInfo']}')
      ..writeln('protocolVersion: ${init.protocolVersion}');

    final session = await client.newSession(
      cwd: tmp.path,
      mcpServers: [
        AcpStdioMcpServer(
          name: 'hive',
          command: command.executable,
          args: command.argumentsFor(
            socketPath: 'acp-smoke',
            runId: 'acp-smoke-session-new',
            nodeId: 'smoke',
            attempt: 1,
          ),
        ),
      ],
    );
    for (final option in session.configOptions) {
      stdout.writeln(
        'configOption ${option.id} category=${option.category} '
        'current=${option.currentValue}',
      );
    }

    final result = await client.prompt(
      sessionId: session.sessionId,
      text: _prompt,
    );
    for (final permission in permissions) {
      stdout.writeln('permission: ${jsonEncode(permission.params)}');
    }
    stdout
      ..writeln('stopReason: ${result.stopReason}')
      ..writeln('usage: ${jsonEncode(result.raw['usage'])}');

    // Overwrites the synthetic fixture so the owner reviews `git diff`.
    final home =
        Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    final replacements = {tmp.path: '<workspace>', ?home: '<home>'};
    final lines = <String>[];
    for (final line in raw) {
      final String encoded;
      try {
        encoded = encodeAcpCaptureLine(line);
      } on FormatException {
        continue;
      }
      final clean = sanitizeAcpCaptureLine(encoded, replacements: replacements);
      if (clean != null) lines.add(clean);
    }
    File(acpFixturePath(harness.name))
        .writeAsStringSync('${lines.join('\n')}\n');

    expect(result, isNotNull);
    expect(updates.whereType<AcpToolCallUpdate>(), isNotEmpty);
  } finally {
    await client.close();
    await rawSub.cancel();
    await updateSub.cancel();
    await process.stdin.close().catchError((Object _) {});
    final exitCode = await process.exitCode.timeout(
      const Duration(seconds: 10),
      onTimeout: () => -1,
    );
    stdout.writeln('exitCode: $exitCode');
    await stderrSub.cancel();
    stdout.writeln('stderr:\n$stderrBuffer');
  }
}
