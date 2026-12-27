import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/mcp_config_crud_helpers.dart';
import 'package:agentic_hive_backend/src/data/harnesses/mcp_config_helpers.dart';
import 'package:agentic_hive_backend/src/data/harnesses/mcp_installer_helpers.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_installer.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;

/// [HarnessMcpManager] for Claude Code (`~/.claude.json` + `claude mcp list`).
///
/// Switches are saved under `projects[folder].disabledMcpServers` (or
/// `disabledMcpjsonServers` for servers defined only in `.mcp.json`), matching
/// Claude Code's own per-folder reach (ADR 0047).
final class ClaudeCodeMcpManager implements HarnessMcpManager {
  /// Creates a Claude Code MCP manager.
  new({
    required this._processRunner,
    this._listTimeout = defaultMcpListTimeout,
    this._configPathOverride,
    p.Context? pathContext,
  }) : _path = pathContext ?? p.context;

  static const _disabledKey = 'disabledMcpServers';
  static const _disabledMcpJsonKey = 'disabledMcpjsonServers';

  final ProcessRunner _processRunner;
  final Duration _listTimeout;
  final String? _configPathOverride;
  final p.Context _path;

  static const List<McpServerTransport> _supportedTransports =
      <McpServerTransport>[
        McpServerTransport.stdio,
        McpServerTransport.http,
        McpServerTransport.sse,
      ];

  @override
  HarnessId get id => HarnessId.claudeCode;

  @override
  McpServerReach get defaultReach => McpServerReach.thisFolder;

  @override
  List<McpServerTransport> get supportedTransports => _supportedTransports;

  @override
  bool get supportsSignIn => true;

  @override
  String? get signInInstructions => null;

  @override
  List<String>? signInArguments(String serverName) => <String>[
    'mcp',
    'login',
    serverName,
  ];

  @override
  String? get configPath => _resolveConfigPath();

  @override
  Future<Result<HarnessMcpConfigListResponse>> listServerConfigs() async {
    final result = await readJsonMcpServerConfigs(
      harnessId: id,
      displayName: id.displayName,
      configPath: _resolveConfigPath(),
      supportedTransports: _supportedTransports,
      readEnabledFlag: false,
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
        defaultRemoteUrlKey: 'url',
        includeTypeField: true,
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
    defaultRemoteUrlKey: 'url',
    includeTypeField: true,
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

  @override
  Future<Result<HarnessMcpServersResponse>> listServers({
    required String? executablePath,
    required String folderPath,
  }) async {
    final config = await _readConfig(folderPath);
    if (config.error != null && executablePath == null) {
      return Success(
        HarnessMcpServersResponse(
          harnessId: id,
          defaultReach: defaultReach,
          supported: true,
          servers: const <McpServerInfo>[],
          supportsSignIn: supportsSignIn,
          signInInstructions: signInInstructions,
          message: config.error,
        ),
      );
    }

    final serversByName = <String, _ClaudeServerEntry>{...config.servers};
    final secrets = <String>{...config.secrets};

    final probeNote = config.error;
    var resolvedProbeNote = probeNote;
    if (executablePath != null && Directory(folderPath).existsSync()) {
      final probe = await _probeCli(
        executablePath: executablePath,
        folderPath: folderPath,
        secrets: secrets,
      );
      if (probe.error != null) {
        resolvedProbeNote ??= probe.error;
      } else {
        for (final entry in probe.statuses.entries) {
          final existing = serversByName[entry.key];
          if (existing != null) {
            existing
              ..probeStatus = entry.value.status
              ..probeReason = entry.value.reason;
          } else {
            serversByName[entry.key] = _ClaudeServerEntry(
              name: entry.key,
              transport: McpServerTransport.unknown,
              host: null,
              enabled:
                  !config.disabled.contains(entry.key) &&
                  entry.value.status != McpServerStatus.off,
              probeStatus: entry.value.status,
              probeReason: entry.value.reason,
            );
          }
        }
      }
    } else if (executablePath == null) {
      resolvedProbeNote ??= 'Claude Code CLI is not installed.';
    }

    final items = <McpServerInfo>[
      for (final entry in serversByName.values)
        McpServerInfo(
          name: entry.name,
          status: entry.enabled
              ? (entry.probeStatus ?? McpServerStatus.unknown)
              : McpServerStatus.off,
          enabled: entry.enabled,
          reach: defaultReach,
          transport: entry.transport,
          host: entry.host,
          reason: entry.enabled
              ? (entry.probeStatus != null
                    ? entry.probeReason
                    : (executablePath == null
                          ? 'Claude Code CLI is not installed.'
                          : 'Status not reported by Claude Code.'))
              : 'Disabled for this folder.',
          isHive: entry.name == hiveMcpServerName,
        ),
    ];

    return Success(
      HarnessMcpServersResponse(
        harnessId: id,
        defaultReach: defaultReach,
        supported: true,
        servers: sortMcpServers(items),
        supportsSignIn: supportsSignIn,
        signInInstructions: signInInstructions,
        message: resolvedProbeNote,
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

    final path = _resolveConfigPath();
    if (path == null) {
      return const FailureResult(
        HarnessMcpInstallFailure(
          'Could not locate user home directory for Claude Code config.',
        ),
      );
    }

    final file = File(path);
    if (!file.existsSync()) {
      return FailureResult(
        NotFoundFailure('Claude Code config file not found at $path.'),
      );
    }

    final Map<String, Object?> root;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, Object?>) {
        return const FailureResult(
          ValidationFailure('Unexpected Claude Code configuration shape.'),
        );
      }
      root = Map<String, Object?>.of(decoded);
    } on FormatException {
      return const FailureResult(
        ValidationFailure('Could not parse Claude Code configuration.'),
      );
    } on FileSystemException catch (e) {
      return FailureResult(
        HarnessMcpInstallFailure(
          'Failed to read Claude Code configuration: ${e.message}',
        ),
      );
    }

    final rawProjects = root['projects'];
    if (rawProjects != null && rawProjects is! Map<String, Object?>) {
      return const FailureResult(
        ValidationFailure('Unexpected Claude Code projects configuration.'),
      );
    }
    final projects = rawProjects is Map<String, Object?>
        ? Map<String, Object?>.of(rawProjects)
        : <String, Object?>{};

    final matchedKey = _findMatchingProjectKey(projects.keys, folderPath);
    final projectKey = matchedKey ?? _path.normalize(folderPath);
    final rawProject = projects[projectKey];
    if (rawProject != null && rawProject is! Map<String, Object?>) {
      return const FailureResult(
        ValidationFailure('Unexpected Claude Code project configuration.'),
      );
    }
    final project = rawProject is Map<String, Object?>
        ? Map<String, Object?>.of(rawProject)
        : <String, Object?>{};

    final inUserOrLocal =
        _hasServerInMap(root['mcpServers'], serverName) ||
        _hasServerInMap(project['mcpServers'], serverName);
    final inMcpJson =
        !inUserOrLocal && await _hasServerInMcpJson(folderPath, serverName);
    final targetKey =
        inMcpJson &&
            !_readStringList(project[_disabledKey]).contains(serverName)
        ? _disabledMcpJsonKey
        : _disabledKey;

    final updatedList = _readStringList(project[targetKey]).toList();
    if (enabled) {
      updatedList.removeWhere((item) => item == serverName);
      if (project.containsKey(_disabledMcpJsonKey) &&
          targetKey != _disabledMcpJsonKey) {
        final jsonList = _readStringList(project[_disabledMcpJsonKey]).toList()
          ..removeWhere((item) => item == serverName);
        project[_disabledMcpJsonKey] = jsonList;
      }
    } else if (!updatedList.contains(serverName)) {
      updatedList.add(serverName);
    }
    project[targetKey] = updatedList;
    projects[projectKey] = project;
    root['projects'] = projects;

    try {
      const encoder = JsonEncoder.withIndent('  ');
      await writeFileAtomicallyWithBackup(path, '${encoder.convert(root)}\n');
      return const Success<void>(null);
    } on FileSystemException catch (e) {
      return FailureResult(
        HarnessMcpInstallFailure(
          'Failed to write Claude Code configuration: ${e.message}',
        ),
      );
    }
  }

  @override
  Future<bool> isServerExplicitlyDisabled({
    required String? executablePath,
    required String folderPath,
    required String serverName,
  }) async {
    final config = await _readConfig(folderPath);
    return config.disabled.contains(serverName);
  }

  Future<_ClaudeConfigRead> _readConfig(String folderPath) async {
    final servers = <String, _ClaudeServerEntry>{};
    final disabled = <String>{};
    final disabledMcpJson = <String>{};
    final secrets = <String>{};
    String? error;

    final path = _resolveConfigPath();
    if (path != null) {
      final file = File(path);
      if (file.existsSync()) {
        try {
          final decoded = jsonDecode(await file.readAsString());
          if (decoded is Map<String, Object?>) {
            final rawProjects = decoded['projects'];
            Map<String, Object?>? project;
            if (rawProjects is Map<String, Object?>) {
              final key = _findMatchingProjectKey(rawProjects.keys, folderPath);
              final candidate = key == null ? null : rawProjects[key];
              if (candidate is Map<String, Object?>) {
                project = candidate;
                disabled.addAll(_readStringList(project[_disabledKey]));
                disabledMcpJson.addAll(
                  _readStringList(project[_disabledMcpJsonKey]),
                );
              }
            }
            _collectEntries(
              decoded['mcpServers'],
              servers,
              secrets,
              disabled: disabled,
            );
            _collectEntries(
              project?['mcpServers'],
              servers,
              secrets,
              disabled: disabled,
            );
          } else {
            error = 'Unexpected Claude Code configuration shape.';
          }
        } on FormatException {
          error = 'Could not parse Claude Code configuration.';
        } on FileSystemException {
          error = 'Could not read Claude Code configuration.';
        }
      }
    } else {
      error = 'Could not locate user home directory for Claude Code.';
    }

    final mcpJsonFile = File(_path.join(folderPath, '.mcp.json'));
    if (mcpJsonFile.existsSync()) {
      try {
        final decoded = jsonDecode(await mcpJsonFile.readAsString());
        if (decoded is Map<String, Object?>) {
          _collectEntries(
            decoded['mcpServers'],
            servers,
            secrets,
            disabled: <String>{...disabled, ...disabledMcpJson},
            onlyIfAbsent: true,
          );
          disabled.addAll(disabledMcpJson.where(servers.containsKey));
        }
      } on FormatException {
        // Ignore malformed workspace .mcp.json while keeping user servers.
      } on FileSystemException {
        // Ignore unreadable workspace .mcp.json while keeping user servers.
      }
    }

    return (
      servers: servers,
      disabled: disabled,
      secrets: secrets,
      error: error,
    );
  }

  Future<bool> _hasServerInMcpJson(String folderPath, String serverName) async {
    final file = File(_path.join(folderPath, '.mcp.json'));
    if (!file.existsSync()) return false;
    try {
      final decoded = jsonDecode(await file.readAsString());
      return decoded is Map<String, Object?> &&
          _hasServerInMap(decoded['mcpServers'], serverName);
    } on FormatException {
      return false;
    } on FileSystemException {
      return false;
    }
  }

  void _collectEntries(
    Object? rawServers,
    Map<String, _ClaudeServerEntry> out,
    Set<String> secrets, {
    required Set<String> disabled,
    bool onlyIfAbsent = false,
  }) {
    if (rawServers is! Map<String, Object?>) return;
    for (final entry in rawServers.entries) {
      final name = entry.key;
      final value = entry.value;
      collectSecretsFromMcpEntry(value, secrets);
      if (onlyIfAbsent && out.containsKey(name)) continue;
      if (value is! Map<String, Object?>) {
        out[name] = _ClaudeServerEntry(
          name: name,
          transport: McpServerTransport.unknown,
          host: null,
          enabled: !disabled.contains(name),
        );
        continue;
      }
      final info = describeJsonMcpEntry(value);
      out[name] = _ClaudeServerEntry(
        name: name,
        transport: info.transport,
        host: info.host,
        enabled: !disabled.contains(name),
      );
    }
  }

  Future<({Map<String, _ParsedStatus> statuses, String? error})> _probeCli({
    required String executablePath,
    required String folderPath,
    required Set<String> secrets,
  }) async {
    final result = await _processRunner.run(
      executablePath,
      const <String>['mcp', 'list'],
      workingDirectory: folderPath,
      timeout: _listTimeout,
    );
    if (result.timedOut) {
      return (
        statuses: const <String, _ParsedStatus>{},
        error: 'Timed out checking Claude Code MCP server status.',
      );
    }
    if (result.launchError != null) {
      return (
        statuses: const <String, _ParsedStatus>{},
        error: sanitizeMcpReason(
          'Failed to run Claude Code CLI: ${result.launchError}',
          secrets: secrets,
        ),
      );
    }
    if (result.exitCode != 0) {
      return (
        statuses: const <String, _ParsedStatus>{},
        error:
            sanitizeMcpReason(
              'Claude Code MCP status check failed (exit ${result.exitCode}).',
              secrets: secrets,
            ) ??
            'Claude Code MCP status check failed.',
      );
    }

    final statuses = <String, _ParsedStatus>{};
    for (final rawLine in const LineSplitter().convert(result.stdout)) {
      final parsed = _parseListLine(rawLine, secrets);
      if (parsed != null) {
        statuses[parsed.name] = (status: parsed.status, reason: parsed.reason);
      }
    }
    return (statuses: statuses, error: null);
  }

  /// Parses one `claude mcp list` line without ever keeping the middle
  /// command/URL column between `<name>:` and the final ` - <status>`.
  static ({String name, McpServerStatus status, String? reason})?
  _parseListLine(String rawLine, Set<String> secrets) {
    final line = rawLine.trim();
    if (line.isEmpty) return null;
    final sepIndex = line.lastIndexOf(' - ');
    if (sepIndex == -1) return null;
    final left = line.substring(0, sepIndex).trim();
    final colonIndex = left.indexOf(': ');
    if (colonIndex <= 0) return null;
    final name = left.substring(0, colonIndex).trim();
    if (name.isEmpty || name.contains(' ')) return null;
    final statusPart = line.substring(sepIndex + 3).trim();
    if (statusPart.isEmpty) return null;

    final lower = statusPart.toLowerCase();
    if (lower.contains('connected') && !lower.contains('failed')) {
      return (name: name, status: McpServerStatus.connected, reason: null);
    }
    if (lower.contains('needs authentication') ||
        lower.contains('needs auth') ||
        lower.contains('sign in') ||
        lower.contains('unauthorized')) {
      return (
        name: name,
        status: McpServerStatus.waitingForSignIn,
        reason: _extractSuffixReason(
          statusPart,
          fallback: 'Sign in required.',
          secrets: secrets,
        ),
      );
    }
    if (lower.contains('failed') || lower.contains('error')) {
      return (
        name: name,
        status: McpServerStatus.failed,
        reason: _extractSuffixReason(
          statusPart,
          fallback: 'Failed to connect.',
          secrets: secrets,
        ),
      );
    }
    if (lower.contains('disabled')) {
      return (
        name: name,
        status: McpServerStatus.off,
        reason: 'Disabled for this folder.',
      );
    }
    if (lower.contains('pending approval')) {
      return (
        name: name,
        status: McpServerStatus.unknown,
        reason: 'Pending approval in Claude Code.',
      );
    }
    if (lower.contains('not checked')) {
      return (
        name: name,
        status: McpServerStatus.unknown,
        reason: 'Not checked by Claude Code in this folder.',
      );
    }
    return (
      name: name,
      status: McpServerStatus.unknown,
      reason: sanitizeMcpReason(statusPart, secrets: secrets),
    );
  }

  static String _extractSuffixReason(
    String statusPart, {
    required String fallback,
    required Set<String> secrets,
  }) {
    final colon = statusPart.indexOf(':');
    if (colon != -1 && colon + 1 < statusPart.length) {
      final sanitized = sanitizeMcpReason(
        statusPart.substring(colon + 1),
        secrets: secrets,
      );
      if (sanitized != null) return sanitized;
    }
    return fallback;
  }

  String? _findMatchingProjectKey(Iterable<String> keys, String folderPath) {
    final target = normalizeFolderMatchKey(folderPath, _path);
    for (final key in keys) {
      if (normalizeFolderMatchKey(key, _path) == target) return key;
    }
    return null;
  }

  String? _resolveConfigPath() {
    if (_configPathOverride != null) return _configPathOverride;
    final home = resolveUserHomePath();
    if (home == null) return null;
    return _path.join(home, '.claude.json');
  }

  static bool _hasServerInMap(Object? raw, String serverName) =>
      raw is Map<String, Object?> && raw.containsKey(serverName);

  static List<String> _readStringList(Object? raw) => raw is List<Object?>
      ? raw.whereType<String>().toList(growable: false)
      : const <String>[];
}

typedef _ParsedStatus = ({McpServerStatus status, String? reason});

typedef _ClaudeConfigRead = ({
  Map<String, _ClaudeServerEntry> servers,
  Set<String> disabled,
  Set<String> secrets,
  String? error,
});

final class _ClaudeServerEntry {
  new({
    required this.name,
    required this.transport,
    required this.host,
    required this.enabled,
    this.probeStatus,
    this.probeReason,
  });

  final String name;
  final McpServerTransport transport;
  final String? host;
  final bool enabled;
  McpServerStatus? probeStatus;
  String? probeReason;
}
