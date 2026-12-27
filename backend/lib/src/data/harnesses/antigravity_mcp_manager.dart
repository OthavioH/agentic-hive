import 'dart:convert';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_installer.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// [HarnessMcpManager] for Antigravity (`agy mcp list|enable|disable`).
///
/// Switches edit Antigravity's user-level configuration through its CLI, so
/// they apply to every folder (ADR 0047).
final class AntigravityMcpManager implements HarnessMcpManager {
  /// Creates an Antigravity MCP manager.
  const new({
    required this._processRunner,
    this._listTimeout = defaultMcpListTimeout,
    this._toggleTimeout = defaultMcpToggleTimeout,
  });

  final ProcessRunner _processRunner;
  final Duration _listTimeout;
  final Duration _toggleTimeout;

  @override
  HarnessId get id => HarnessId.antigravity;

  @override
  McpServerReach get defaultReach => McpServerReach.allFolders;

  @override
  String? get configPath => null;

  @override
  Future<Result<HarnessMcpServersResponse>> listServers({
    required String? executablePath,
    required String folderPath,
  }) async {
    if (executablePath == null) {
      return Success(
        HarnessMcpServersResponse(
          harnessId: id,
          defaultReach: defaultReach,
          supported: true,
          servers: const <McpServerInfo>[],
          message: 'Antigravity CLI is not installed.',
        ),
      );
    }

    final result = await _processRunner.run(executablePath, const <String>[
      'mcp',
      'list',
    ], timeout: _listTimeout);
    if (result.timedOut) {
      return Success(
        HarnessMcpServersResponse(
          harnessId: id,
          defaultReach: defaultReach,
          supported: true,
          servers: const <McpServerInfo>[],
          message: 'Timed out checking Antigravity MCP servers.',
        ),
      );
    }
    if (result.launchError != null) {
      return Success(
        HarnessMcpServersResponse(
          harnessId: id,
          defaultReach: defaultReach,
          supported: true,
          servers: const <McpServerInfo>[],
          message: sanitizeMcpReason(
            'Failed to run Antigravity CLI: ${result.launchError}',
          ),
        ),
      );
    }
    if (result.exitCode != 0) {
      return Success(
        HarnessMcpServersResponse(
          harnessId: id,
          defaultReach: defaultReach,
          supported: true,
          servers: const <McpServerInfo>[],
          message: 'Antigravity MCP list failed (exit ${result.exitCode}).',
        ),
      );
    }

    final parsed = _parseTable(result.stdout);
    if (parsed == null) {
      return Success(
        HarnessMcpServersResponse(
          harnessId: id,
          defaultReach: defaultReach,
          supported: true,
          servers: const <McpServerInfo>[],
          message: 'Could not parse Antigravity MCP list output.',
        ),
      );
    }

    return Success(
      HarnessMcpServersResponse(
        harnessId: id,
        defaultReach: defaultReach,
        supported: true,
        servers: sortMcpServers(parsed),
      ),
    );
  }

  @override
  Future<Result<void>> setServerEnabled({
    required String? executablePath,
    required String folderPath,
    required String serverName,
    required bool enabled,
  }) async {
    final validName = validateMcpServerName(serverName);
    if (validName case FailureResult<String>(:final failure)) {
      return FailureResult(failure);
    }
    if (executablePath == null) {
      return const FailureResult(
        ConflictFailure('Antigravity CLI is not installed.'),
      );
    }

    final subcommand = enabled ? 'enable' : 'disable';
    final result = await _processRunner.run(executablePath, <String>[
      'mcp',
      subcommand,
      serverName,
    ], timeout: _toggleTimeout);
    if (result.timedOut) {
      return FailureResult(
        HarnessMcpInstallFailure(
          'Timed out while running Antigravity CLI to $subcommand '
          '"$serverName".',
        ),
      );
    }
    if (result.launchError != null) {
      return FailureResult(
        HarnessMcpInstallFailure(
          sanitizeMcpReason(
                'Failed to start Antigravity CLI: ${result.launchError}',
              ) ??
              'Failed to start Antigravity CLI.',
        ),
      );
    }
    if (result.exitCode != 0) {
      return FailureResult(
        HarnessMcpInstallFailure(
          'Antigravity CLI exited with code ${result.exitCode} while trying '
          'to $subcommand "$serverName".',
        ),
      );
    }
    return const Success<void>(null);
  }

  @override
  Future<bool> isServerExplicitlyDisabled({
    required String? executablePath,
    required String folderPath,
    required String serverName,
  }) async {
    if (executablePath == null) return false;
    final result = await listServers(
      executablePath: executablePath,
      folderPath: folderPath,
    );
    if (result case Success<HarnessMcpServersResponse>(:final value)) {
      for (final server in value.servers) {
        if (server.name == serverName) return !server.enabled;
      }
    }
    return false;
  }

  List<McpServerInfo>? _parseTable(String stdout) {
    if (_noServersPattern.hasMatch(stdout)) {
      return const <McpServerInfo>[];
    }
    final lines = const LineSplitter().convert(stdout);
    var sawHeader = false;
    final items = <McpServerInfo>[];
    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (_tableHeaderPattern.hasMatch(line)) {
        sawHeader = true;
        continue;
      }
      if (_separatorPattern.hasMatch(line)) continue;
      final match = _rowPattern.firstMatch(line);
      if (match == null) continue;
      final name = match.group(1)!;
      final rawType = match.group(2)!.toLowerCase();
      final rawStatus = match.group(3)!.toLowerCase();
      final target = match.group(4)!;

      final transport = switch (rawType) {
        'stdio' => McpServerTransport.stdio,
        'http' ||
        'streamable_http' ||
        'streamable-http' => McpServerTransport.http,
        'sse' => McpServerTransport.sse,
        _ => McpServerTransport.unknown,
      };
      // Only extract scheme://host[:port] for remote servers; stdio command
      // lines are discarded immediately so args/tokens never leave this method.
      final host = transport == McpServerTransport.stdio
          ? null
          : sanitizeMcpHost(target);
      final enabled = rawStatus != 'disabled';
      items.add(
        McpServerInfo(
          name: name,
          status: enabled ? McpServerStatus.unknown : McpServerStatus.off,
          enabled: enabled,
          reach: defaultReach,
          transport: transport,
          host: host,
          reason: enabled
              ? 'Antigravity does not report live connection state.'
              : 'Disabled for all folders.',
          isHive: name == hiveMcpServerName,
        ),
      );
    }
    if (!sawHeader && items.isEmpty) return null;
    return items;
  }

  static final RegExp _tableHeaderPattern = RegExp(
    r'^NAME\s+TYPE\s+STATUS\s+COMMAND/URL\b',
    caseSensitive: false,
  );
  static final RegExp _noServersPattern = RegExp(
    'no mcp servers',
    caseSensitive: false,
  );
  static final RegExp _separatorPattern = RegExp(r'^[-\s]+$');
  static final RegExp _rowPattern = RegExp(r'^(\S+)\s+(\S+)\s+(\S+)\s+(.+)$');
}
