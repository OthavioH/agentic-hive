import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/mcp_config_crud_helpers.dart';
import 'package:agentic_hive_backend/src/data/harnesses/mcp_config_helpers.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_installer.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;

/// [HarnessMcpManager] for OpenAI Codex (`~/.codex/config.toml` +
/// `codex mcp list --json`).
///
/// Switches edit `enabled = true|false` inside `[mcp_servers.<name>]` in
/// Codex's user configuration, applying to every folder (ADR 0047).
final class CodexMcpManager implements HarnessMcpManager {
  /// Creates a Codex MCP manager.
  new({
    required this._processRunner,
    this._listTimeout = defaultMcpListTimeout,
    this._configPathOverride,
    p.Context? pathContext,
  }) : _path = pathContext ?? p.context;

  final ProcessRunner _processRunner;
  final Duration _listTimeout;
  final String? _configPathOverride;
  final p.Context _path;

  static const List<McpServerTransport> _supportedTransports =
      <McpServerTransport>[McpServerTransport.stdio, McpServerTransport.http];

  @override
  HarnessId get id => HarnessId.codex;

  @override
  McpServerReach get defaultReach => McpServerReach.allFolders;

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
    final path = _resolveConfigPath();
    if (path == null) {
      return Success(
        HarnessMcpConfigListResponse(
          harnessId: id,
          supported: true,
          reach: McpServerReach.allFolders,
          supportedTransports: _supportedTransports,
          supportsSignIn: supportsSignIn,
          signInInstructions: signInInstructions,
          message: 'Could not locate user home directory for Codex.',
        ),
      );
    }
    final file = File(path);
    if (!file.existsSync()) {
      return Success(
        HarnessMcpConfigListResponse(
          harnessId: id,
          supported: true,
          reach: McpServerReach.allFolders,
          supportedTransports: _supportedTransports,
          supportsSignIn: supportsSignIn,
          signInInstructions: signInInstructions,
        ),
      );
    }
    try {
      final parsed = parseTomlMcpCrud(await file.readAsString());
      return Success(
        HarnessMcpConfigListResponse(
          harnessId: id,
          supported: true,
          reach: McpServerReach.allFolders,
          supportedTransports: _supportedTransports,
          servers: parsed.configs,
          supportsSignIn: supportsSignIn,
          signInInstructions: signInInstructions,
        ),
      );
    } on FileSystemException {
      return Success(
        HarnessMcpConfigListResponse(
          harnessId: id,
          supported: true,
          reach: McpServerReach.allFolders,
          supportedTransports: _supportedTransports,
          supportsSignIn: supportsSignIn,
          signInInstructions: signInInstructions,
          message: 'Could not read Codex config.toml.',
        ),
      );
    }
  }

  @override
  Future<Result<void>> addServer({required SaveMcpServerRequest request}) =>
      _writeServer(request: request);

  @override
  Future<Result<void>> updateServer({
    required String serverName,
    required SaveMcpServerRequest request,
  }) => _writeServer(existingServerName: serverName, request: request);

  @override
  Future<Result<void>> removeServer({required String serverName}) async {
    final validName = validateMcpServerName(serverName);
    if (validName case FailureResult<String>(:final failure)) {
      return FailureResult(failure);
    }
    final path = _resolveConfigPath();
    if (path == null) {
      return const FailureResult(
        HarnessMcpInstallFailure(
          'Could not locate user home directory for Codex config.toml.',
        ),
      );
    }
    final file = File(path);
    if (!file.existsSync()) {
      return FailureResult(
        NotFoundFailure(
          'MCP server "$serverName" was not found in Codex config.toml.',
        ),
      );
    }

    final String original;
    try {
      original = await file.readAsString();
    } on FileSystemException catch (e) {
      return FailureResult(
        HarnessMcpInstallFailure(
          sanitizeMcpReason('Failed to read Codex config.toml: ${e.message}') ??
              'Failed to read Codex config.toml.',
        ),
      );
    }

    final parsed = parseTomlMcpCrud(original);
    if (parsed.inlineNames.contains(serverName)) {
      return FailureResult(
        ValidationFailure(
          'MCP server "$serverName" uses inline TOML syntax and cannot be '
          'removed safely from Agentic Hive.',
        ),
      );
    }
    final updated = removeTomlMcpServer(original, name: serverName);
    if (updated == null) {
      return FailureResult(
        NotFoundFailure(
          'MCP server "$serverName" was not found in Codex config.toml.',
        ),
      );
    }
    try {
      await writeFileAtomicallyWithBackup(path, updated);
      return const Success<void>(null);
    } on FileSystemException catch (e) {
      return FailureResult(
        HarnessMcpInstallFailure(
          sanitizeMcpReason(
                'Failed to update Codex config.toml: ${e.message}',
                secrets: parsed.secrets,
              ) ??
              'Failed to update Codex config.toml.',
        ),
      );
    }
  }

  Future<Result<void>> _writeServer({
    required SaveMcpServerRequest request,
    String? existingServerName,
  }) async {
    final isCreate = existingServerName == null;
    final path = _resolveConfigPath();
    if (path == null) {
      return const FailureResult(
        HarnessMcpInstallFailure(
          'Could not locate user home directory for Codex config.toml.',
        ),
      );
    }
    final file = File(path);
    String original;
    if (!file.existsSync()) {
      if (!isCreate) {
        return const FailureResult(
          NotFoundFailure('Codex config.toml not found.'),
        );
      }
      original = '';
    } else {
      try {
        original = await file.readAsString();
      } on FileSystemException catch (e) {
        return FailureResult(
          HarnessMcpInstallFailure(
            sanitizeMcpReason(
                  'Failed to read Codex config.toml: ${e.message}',
                ) ??
                'Failed to read Codex config.toml.',
          ),
        );
      }
    }

    final parsed = parseTomlMcpCrud(original);
    final secrets = <String>{...parsed.secrets};
    ExistingMcpServerData? existingData;
    if (!isCreate) {
      final validName = validateMcpServerName(existingServerName);
      if (validName case FailureResult<String>(:final failure)) {
        return FailureResult(failure);
      }
      if (parsed.inlineNames.contains(existingServerName)) {
        return FailureResult(
          ValidationFailure(
            'MCP server "$existingServerName" uses inline TOML syntax and '
            'cannot be edited safely from Agentic Hive.',
          ),
        );
      }
      existingData = parsed.existingByName[existingServerName];
      if (existingData == null) {
        return FailureResult(
          NotFoundFailure(
            'MCP server "$existingServerName" was not found in Codex '
            'config.toml.',
          ),
        );
      }
    }

    final validated = validateAndResolveMcpServerRequest(
      request: request,
      supportedTransports: _supportedTransports,
      pathServerName: existingServerName,
      existing: existingData,
    );
    if (validated
        case FailureResult<({String name, ResolvedMcpServerData data})>(
          :final failure,
        )) {
      return FailureResult(failure);
    }
    final (:name, :data) = validated.valueOrNull!;
    if (isCreate &&
        (parsed.existingByName.containsKey(name) ||
            parsed.inlineNames.contains(name))) {
      return FailureResult(
        ConflictFailure('MCP server "$name" already exists in Codex.'),
      );
    }

    secrets
      ..addAll(data.env.values)
      ..addAll(data.headers.values);
    if (data.url != null) collectSecretsFromUrl(data.url!, secrets);

    final updated = isCreate
        ? addTomlMcpServer(original, name: name, data: data)
        : updateTomlMcpServer(original, name: name, data: data);
    if (updated == null) {
      return FailureResult(
        NotFoundFailure(
          'MCP server "$name" was not found in Codex config.toml.',
        ),
      );
    }

    try {
      await writeFileAtomicallyWithBackup(path, updated);
      return const Success<void>(null);
    } on FileSystemException catch (e) {
      return FailureResult(
        HarnessMcpInstallFailure(
          sanitizeMcpReason(
                'Failed to write Codex config.toml: ${e.message}',
                secrets: secrets,
              ) ??
              'Failed to write Codex config.toml.',
        ),
      );
    }
  }

  @override
  Future<Result<HarnessMcpServersResponse>> listServers({
    required String? executablePath,
    required String folderPath,
  }) async {
    final config = await _readConfig();
    final secrets = <String>{...config.secrets};
    final byName = <String, _CodexServerEntry>{
      for (final entry in config.servers)
        entry.name: _CodexServerEntry(
          name: entry.name,
          enabled: entry.enabled,
          transport: entry.transport,
          host: entry.host,
          canToggle: !config.inlineServerNames.contains(entry.name),
        ),
    };

    var message = config.error;
    if (executablePath != null) {
      final probe = await _probeCli(
        executablePath: executablePath,
        folderPath: folderPath,
        secrets: secrets,
      );
      if (probe.error != null) {
        message ??= probe.error;
      } else {
        for (final entry in probe.entries) {
          final existing = byName[entry.name];
          if (existing != null) {
            existing
              ..enabled = entry.enabled
              ..authStatus = entry.authStatus;
            if (existing.transport == McpServerTransport.unknown) {
              existing.transport = entry.transport;
            }
            existing.host ??= entry.host;
          } else {
            byName[entry.name] = _CodexServerEntry(
              name: entry.name,
              enabled: entry.enabled,
              transport: entry.transport,
              host: entry.host,
              authStatus: entry.authStatus,
              canToggle: false,
            );
          }
        }
      }
    }

    final servers = <McpServerInfo>[
      for (final entry in byName.values) _toInfo(entry),
    ];

    return Success(
      HarnessMcpServersResponse(
        harnessId: id,
        defaultReach: defaultReach,
        supported: true,
        servers: sortMcpServers(servers),
        supportsSignIn: supportsSignIn,
        signInInstructions: signInInstructions,
        message: message,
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
          'Could not locate user home directory for Codex config.toml.',
        ),
      );
    }

    final file = File(path);
    if (!file.existsSync()) {
      return FailureResult(
        NotFoundFailure('Codex config file not found at $path.'),
      );
    }

    try {
      final original = await file.readAsString();
      final patched = setTomlMcpServerEnabled(original, serverName, enabled);
      if (patched.unsupportedInline) {
        return FailureResult(
          ValidationFailure(
            'MCP server "$serverName" uses inline TOML syntax and cannot be '
            'switched safely from Agentic Hive.',
          ),
        );
      }
      if (!patched.found || patched.updated == null) {
        return FailureResult(
          NotFoundFailure(
            'MCP server "$serverName" was not found in Codex config.toml.',
          ),
        );
      }
      if (patched.updated == original) {
        return const Success<void>(null);
      }
      await writeFileAtomicallyWithBackup(path, patched.updated!);
      return const Success<void>(null);
    } on FileSystemException catch (e) {
      return FailureResult(
        HarnessMcpInstallFailure(
          'Failed to update Codex config.toml: ${e.message}',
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
    final config = await _readConfig();
    for (final entry in config.servers) {
      if (entry.name == serverName) return !entry.enabled;
    }
    return false;
  }

  McpServerInfo _toInfo(_CodexServerEntry entry) {
    final McpServerStatus status;
    final String reason;
    if (!entry.enabled) {
      status = McpServerStatus.off;
      reason = 'Disabled for all folders.';
    } else if (entry.authStatus == 'not_logged_in' ||
        entry.authStatus == 'notLoggedIn') {
      status = McpServerStatus.waitingForSignIn;
      reason = 'Sign in required in Codex.';
    } else if (entry.authStatus == 'unknown') {
      status = McpServerStatus.unknown;
      reason = 'Codex could not determine sign-in or connection state.';
    } else {
      status = McpServerStatus.unknown;
      reason = 'Codex does not report live connection state.';
    }

    return McpServerInfo(
      name: entry.name,
      status: status,
      enabled: entry.enabled,
      reach: defaultReach,
      transport: entry.transport,
      host: entry.host,
      reason: reason,
      isHive: entry.name == hiveMcpServerName,
      canToggle: entry.canToggle,
    );
  }

  Future<
    ({
      List<TomlMcpServerEntry> servers,
      Set<String> inlineServerNames,
      Set<String> secrets,
      String? error,
    })
  >
  _readConfig() async {
    final path = _resolveConfigPath();
    if (path == null) {
      return (
        servers: const <TomlMcpServerEntry>[],
        inlineServerNames: const <String>{},
        secrets: const <String>{},
        error: 'Could not locate user home directory for Codex.',
      );
    }
    final file = File(path);
    if (!file.existsSync()) {
      return (
        servers: const <TomlMcpServerEntry>[],
        inlineServerNames: const <String>{},
        secrets: const <String>{},
        error: null,
      );
    }
    try {
      final parsed = parseTomlMcpServers(await file.readAsString());
      return (
        servers: parsed.servers,
        inlineServerNames: parsed.inlineServerNames,
        secrets: parsed.secrets,
        error: null,
      );
    } on FileSystemException {
      return (
        servers: const <TomlMcpServerEntry>[],
        inlineServerNames: const <String>{},
        secrets: const <String>{},
        error: 'Could not read Codex config.toml.',
      );
    }
  }

  Future<({List<_CliCodexEntry> entries, String? error})> _probeCli({
    required String executablePath,
    required String folderPath,
    required Set<String> secrets,
  }) async {
    final workingDir = Directory(folderPath).existsSync() ? folderPath : null;
    final result = await _processRunner.run(
      executablePath,
      const <String>['mcp', 'list', '--json'],
      workingDirectory: workingDir,
      timeout: _listTimeout,
    );
    if (result.timedOut) {
      return (
        entries: const <_CliCodexEntry>[],
        error: 'Timed out checking Codex MCP server status.',
      );
    }
    if (result.launchError != null) {
      return (
        entries: const <_CliCodexEntry>[],
        error: sanitizeMcpReason(
          'Failed to run Codex CLI: ${result.launchError}',
          secrets: secrets,
        ),
      );
    }
    if (result.exitCode != 0) {
      return (
        entries: const <_CliCodexEntry>[],
        error: 'Codex MCP list failed (exit ${result.exitCode}).',
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(result.stdout);
    } on FormatException {
      return (
        entries: const <_CliCodexEntry>[],
        error: 'Could not parse Codex MCP list output.',
      );
    }

    final List<Object?>? items;
    if (decoded is List<Object?>) {
      items = decoded;
    } else if (decoded is Map<String, Object?> &&
        decoded['servers'] is List<Object?>) {
      items = decoded['servers']! as List<Object?>;
    } else {
      return (
        entries: const <_CliCodexEntry>[],
        error: 'Unexpected Codex MCP list output shape.',
      );
    }

    final entries = <_CliCodexEntry>[];
    for (final raw in items) {
      if (raw is! Map<String, Object?>) continue;
      collectSecretsFromMcpEntry(raw, secrets);
      final name = raw['name'];
      if (name is! String || name.trim().isEmpty) continue;
      final enabled = raw['enabled'] != false;
      final rawAuth = raw['auth_status'] ?? raw['authStatus'];
      final authStatus = rawAuth is String ? rawAuth : null;
      final rawTransport = raw['transport'];
      if (rawTransport is Map<String, Object?>) {
        collectSecretsFromMcpEntry(rawTransport, secrets);
        final info = describeJsonMcpEntry(rawTransport);
        entries.add((
          name: name,
          enabled: enabled,
          transport: info.transport,
          host: info.host,
          authStatus: authStatus,
        ));
      } else {
        final rawType = raw['transport_type'] ?? raw['transportType'];
        final transport = switch (rawType is String ? rawType : null) {
          'stdio' => McpServerTransport.stdio,
          'http' ||
          'streamable_http' ||
          'streamable-http' => McpServerTransport.http,
          'sse' => McpServerTransport.sse,
          _ => McpServerTransport.unknown,
        };
        entries.add((
          name: name,
          enabled: enabled,
          transport: transport,
          host: null,
          authStatus: authStatus,
        ));
      }
    }
    return (entries: entries, error: null);
  }

  String? _resolveConfigPath() {
    if (_configPathOverride != null) return _configPathOverride;
    final env = Platform.environment;
    final codexHome = env['CODEX_HOME']?.trim();
    if (codexHome != null && codexHome.isNotEmpty) {
      return _path.join(codexHome, 'config.toml');
    }
    final home = env['USERPROFILE'] ?? env['HOME'];
    if (home == null || home.trim().isEmpty) return null;
    return _path.join(home.trim(), '.codex', 'config.toml');
  }
}

typedef _CliCodexEntry = ({
  String name,
  bool enabled,
  McpServerTransport transport,
  String? host,
  String? authStatus,
});

final class _CodexServerEntry {
  new({
    required this.name,
    required this.enabled,
    required this.transport,
    required this.host,
    required this.canToggle,
    this.authStatus,
  });

  final String name;
  bool enabled;
  McpServerTransport transport;
  String? host;
  final bool canToggle;
  String? authStatus;
}
