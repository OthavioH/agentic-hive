import 'dart:convert';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/mcp_config_crud_helpers.dart';
import 'package:agentic_hive_backend/src/data/harnesses/mcp_installer_helpers.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_installer.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;

/// [HarnessMcpManager] for Antigravity (`agy mcp list|enable|disable` and
/// `~/.gemini/antigravity-cli/mcp_config.json` for atomic CRUD without putting
/// secrets on the CLI command line).
///
/// Switches and edits apply to Antigravity's user-level configuration across
/// every folder (ADR 0047).
final class AntigravityMcpManager implements HarnessMcpManager {
  /// Creates an Antigravity MCP manager.
  new({
    required this._processRunner,
    this._listTimeout = defaultMcpListTimeout,
    this._toggleTimeout = defaultMcpToggleTimeout,
    this._configPathOverride,
    p.Context? pathContext,
  }) : _path = pathContext ?? p.context;

  static const List<McpServerTransport> _supportedTransports =
      <McpServerTransport>[McpServerTransport.stdio, McpServerTransport.http];
  static const String _signInGuidance =
      'Antigravity CLI has no MCP sign-in command. Sign in to this server '
      'directly in Antigravity (its IDE or CLI settings).';

  final ProcessRunner _processRunner;
  final Duration _listTimeout;
  final Duration _toggleTimeout;
  final String? _configPathOverride;
  final p.Context _path;

  @override
  HarnessId get id => HarnessId.antigravity;

  @override
  McpServerReach get defaultReach => McpServerReach.allFolders;

  @override
  List<McpServerTransport> get supportedTransports => _supportedTransports;

  @override
  bool get supportsSignIn => false;

  @override
  String? get signInInstructions => _signInGuidance;

  @override
  List<String>? signInArguments(String serverName) => null;

  @override
  String? get configPath => _resolveConfigPath();

  @override
  Future<Result<HarnessMcpConfigListResponse>> listServerConfigs() async {
    final result = await readJsonMcpServerConfigs(
      harnessId: id,
      displayName: id.displayName,
      configPath: _resolveConfigPath(),
      supportedTransports: _supportedTransports,
      readEnabledFlag: true,
    );
    return result.map(
      (response) => response.copyWith(
        supportsSignIn: supportsSignIn,
        signInInstructions: signInInstructions,
      ),
    );
  }

  @override
  Future<Result<void>> addServer({required SaveMcpServerRequest request}) =>
      writeJsonMcpServer(
        displayName: id.displayName,
        configPath: _resolveConfigPath(),
        supportedTransports: _supportedTransports,
        defaultRemoteUrlKey: 'serverUrl',
        includeTypeField: false,
        request: request,
      );

  @override
  Future<Result<void>> updateServer({
    required String serverName,
    required SaveMcpServerRequest request,
  }) => writeJsonMcpServer(
    displayName: id.displayName,
    configPath: _resolveConfigPath(),
    supportedTransports: _supportedTransports,
    defaultRemoteUrlKey: 'serverUrl',
    includeTypeField: false,
    request: request,
    existingServerName: serverName,
  );

  @override
  Future<Result<void>> removeServer({required String serverName}) =>
      removeJsonMcpServer(
        displayName: id.displayName,
        configPath: _resolveConfigPath(),
        serverName: serverName,
      );

  String? _resolveConfigPath() {
    if (_configPathOverride != null) return _configPathOverride;
    final home = resolveUserHomePath();
    if (home == null) return null;
    return _path.join(home, '.gemini', 'antigravity-cli', 'mcp_config.json');
  }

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
          supportsSignIn: supportsSignIn,
          signInInstructions: signInInstructions,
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
          supportsSignIn: supportsSignIn,
          signInInstructions: signInInstructions,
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
          supportsSignIn: supportsSignIn,
          signInInstructions: signInInstructions,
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
          supportsSignIn: supportsSignIn,
          signInInstructions: signInInstructions,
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
          supportsSignIn: supportsSignIn,
          signInInstructions: signInInstructions,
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
        supportsSignIn: supportsSignIn,
        signInInstructions: signInInstructions,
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
