import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/data/harnesses/mcp_config_helpers.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_installer.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_manager.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Validated, secret-resolved MCP server payload ready to write to a harness's
/// configuration file.
final class ResolvedMcpServerData {
  /// Creates resolved server data.
  const new({
    required this.transport,
    this.command,
    this.args = const <String>[],
    this.url,
    this.env = const <String, String>{},
    this.headers = const <String, String>{},
  });

  /// Transport kind (`stdio`, `http`, or `sse`).
  final McpServerTransport transport;

  /// Executable name or path for `stdio` servers.
  final String? command;

  /// Resolved command-line arguments for `stdio` servers.
  final List<String> args;

  /// Resolved remote URL for `http`/`sse` servers.
  final String? url;

  /// Resolved environment map for `stdio` servers.
  final Map<String, String> env;

  /// Resolved HTTP headers map for `http`/`sse` servers.
  final Map<String, String> headers;
}

/// Existing secret values for one stored MCP server, kept strictly inside the
/// backend to resolve `keepExisting` edits and scrub errors.
final class ExistingMcpServerData {
  /// Creates existing server data.
  const new({
    required this.transport,
    this.args = const <String>[],
    this.url,
    this.env = const <String, String>{},
    this.headers = const <String, String>{},
  });

  /// Existing transport kind.
  final McpServerTransport transport;

  /// Existing raw argument list.
  final List<String> args;

  /// Existing raw URL (never exposed to clients).
  final String? url;

  /// Existing environment key/value map (values never exposed to clients).
  final Map<String, String> env;

  /// Existing header key/value map (values never exposed to clients).
  final Map<String, String> headers;
}

final RegExp _controlChars = RegExp(r'[\x00-\x1F\x7F]');
final RegExp _whitespace = RegExp(r'\s');
final RegExp _bareTomlKey = RegExp(r'^[A-Za-z0-9_-]+$');

/// Masks secret-bearing command-line arguments so their values never leave the
/// backend.
List<McpServerArg> maskMcpArgs(List<String> rawArgs) {
  final masked = <McpServerArg>[];
  for (var i = 0; i < rawArgs.length; i++) {
    final arg = rawArgs[i];
    if ((arg == '-H' || arg == '--header') && i + 1 < rawArgs.length) {
      masked.add(McpServerArg.literal(value: arg));
      final next = rawArgs[i + 1];
      final colon = next.indexOf(':');
      final hasSafeName =
          colon > 0 && !_whitespace.hasMatch(next.substring(0, colon));
      masked.add(
        McpServerArg.secret(
          originalIndex: i + 1,
          prefix: hasSafeName ? '${next.substring(0, colon + 1)} ' : null,
        ),
      );
      i++;
      continue;
    }
    if ((arg == '-e' || arg == '--env') && i + 1 < rawArgs.length) {
      masked.add(McpServerArg.literal(value: arg));
      final next = rawArgs[i + 1];
      final eq = next.indexOf('=');
      final hasSafeName =
          eq > 0 && !_whitespace.hasMatch(next.substring(0, eq));
      masked.add(
        McpServerArg.secret(
          originalIndex: i + 1,
          prefix: hasSafeName ? next.substring(0, eq + 1) : null,
        ),
      );
      i++;
      continue;
    }
    if (mcpUrlHasSecrets(arg)) {
      masked.add(McpServerArg.secret(originalIndex: i));
      continue;
    }
    final eq = arg.indexOf('=');
    if (eq > 0 && looksSecretMcpFlag(arg.substring(0, eq))) {
      masked.add(
        McpServerArg.secret(originalIndex: i, prefix: arg.substring(0, eq + 1)),
      );
      continue;
    }
    if (looksSecretMcpFlag(arg) && i + 1 < rawArgs.length) {
      masked
        ..add(McpServerArg.literal(value: arg))
        ..add(McpServerArg.secret(originalIndex: i + 1));
      i++;
      continue;
    }
    masked.add(McpServerArg.literal(value: arg));
  }
  return masked;
}

/// Validates and resolves [request] for adding or updating an MCP server.
///
/// When [existing] is `null`, the request is treated as a create and
/// `keepExisting` entries or omitted URLs are rejected.
Result<({String name, ResolvedMcpServerData data})>
validateAndResolveMcpServerRequest({
  required SaveMcpServerRequest request,
  required List<McpServerTransport> supportedTransports,
  required String? pathServerName,
  ExistingMcpServerData? existing,
}) {
  final isCreate = existing == null;
  final rawName = pathServerName ?? request.name ?? '';
  final validName = validateMcpServerName(rawName);
  if (validName case FailureResult<String>(:final failure)) {
    return FailureResult(failure);
  }
  final name = validName.valueOrNull!;

  if (pathServerName != null &&
      request.name != null &&
      request.name!.trim().isNotEmpty &&
      request.name!.trim() != name) {
    return const FailureResult(
      ValidationFailure('Renaming an MCP server in place is not supported.'),
    );
  }

  final transport = request.transport;
  if (transport == McpServerTransport.unknown ||
      !supportedTransports.contains(transport)) {
    return FailureResult(
      ValidationFailure(
        'Transport "${transport.name}" is not supported by this harness.',
      ),
    );
  }

  if (transport == McpServerTransport.stdio) {
    final command = request.command?.trim() ?? '';
    if (command.isEmpty) {
      return const FailureResult(
        ValidationFailure('Command is required for a local stdio server.'),
      );
    }
    if (_controlChars.hasMatch(command)) {
      return const FailureResult(
        ValidationFailure('Command contains invalid control characters.'),
      );
    }

    final args = <String>[];
    for (final item in request.args) {
      switch (item) {
        case McpServerArgInputLiteral(:final value):
          if (_controlChars.hasMatch(value)) {
            return const FailureResult(
              ValidationFailure(
                'Command arguments contain invalid control characters.',
              ),
            );
          }
          args.add(value);
        case McpServerArgInputKeepExisting(:final originalIndex):
          if (isCreate ||
              existing.transport != McpServerTransport.stdio ||
              originalIndex < 0 ||
              originalIndex >= existing.args.length) {
            return const FailureResult(
              ValidationFailure(
                'Cannot keep an unknown existing command argument.',
              ),
            );
          }
          args.add(existing.args[originalIndex]);
      }
    }

    final envResult = _resolveSecretMap(
      patches: request.env,
      existing: existing?.transport == McpServerTransport.stdio
          ? existing!.env
          : const <String, String>{},
      allowKeepExisting:
          !isCreate && existing.transport == McpServerTransport.stdio,
      kindLabel: 'environment variable',
      forbiddenChar: '=',
      caseInsensitive: false,
    );
    if (envResult case FailureResult<Map<String, String>>(:final failure)) {
      return FailureResult(failure);
    }

    return Success((
      name: name,
      data: ResolvedMcpServerData(
        transport: transport,
        command: command,
        args: args,
        env: envResult.valueOrNull!,
      ),
    ));
  }

  final rawUrl = request.url?.trim() ?? '';
  final String resolvedUrl;
  if (rawUrl.isEmpty) {
    final existingIsRemote =
        existing != null &&
        (existing.transport == McpServerTransport.http ||
            existing.transport == McpServerTransport.sse);
    final existingUrl = existing?.url?.trim() ?? '';
    if (!existingIsRemote || existingUrl.isEmpty) {
      return const FailureResult(
        ValidationFailure('Server URL is required for a remote MCP server.'),
      );
    }
    resolvedUrl = existingUrl;
  } else {
    final validUrl = _validateRemoteUrl(rawUrl);
    if (validUrl case FailureResult<String>(:final failure)) {
      return FailureResult(failure);
    }
    resolvedUrl = validUrl.valueOrNull!;
  }

  final existingIsRemote =
      existing != null &&
      (existing.transport == McpServerTransport.http ||
          existing.transport == McpServerTransport.sse);
  final headersResult = _resolveSecretMap(
    patches: request.headers,
    existing: existingIsRemote ? existing.headers : const <String, String>{},
    allowKeepExisting: existingIsRemote,
    kindLabel: 'header',
    forbiddenChar: ':',
    caseInsensitive: true,
  );
  if (headersResult case FailureResult<Map<String, String>>(:final failure)) {
    return FailureResult(failure);
  }

  return Success((
    name: name,
    data: ResolvedMcpServerData(
      transport: transport,
      url: resolvedUrl,
      headers: headersResult.valueOrNull!,
    ),
  ));
}

Result<String> _validateRemoteUrl(String url) {
  if (_controlChars.hasMatch(url) || _whitespace.hasMatch(url)) {
    return const FailureResult(
      ValidationFailure('Server URL must not contain spaces or control chars.'),
    );
  }
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty) {
    return const FailureResult(
      ValidationFailure('Enter a valid http:// or https:// server URL.'),
    );
  }
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') {
    return const FailureResult(
      ValidationFailure('Server URL must start with http:// or https://.'),
    );
  }
  return Success(url);
}

Result<Map<String, String>> _resolveSecretMap({
  required List<McpSecretEntryPatch> patches,
  required Map<String, String> existing,
  required bool allowKeepExisting,
  required String kindLabel,
  required String forbiddenChar,
  required bool caseInsensitive,
}) {
  final out = <String, String>{};
  final seen = <String>{};
  for (final patch in patches) {
    final key = patch.key.trim();
    if (key.isEmpty) {
      return FailureResult(
        ValidationFailure('Each $kindLabel name must not be empty.'),
      );
    }
    if (_controlChars.hasMatch(key) ||
        _whitespace.hasMatch(key) ||
        key.contains(forbiddenChar)) {
      return FailureResult(
        ValidationFailure('Invalid $kindLabel name "$key".'),
      );
    }
    final normalizedKey = caseInsensitive ? key.toLowerCase() : key;
    if (!seen.add(normalizedKey)) {
      return FailureResult(
        ValidationFailure('Duplicate $kindLabel name "$key".'),
      );
    }
    if (patch.keepExisting) {
      if (!allowKeepExisting || !existing.containsKey(key)) {
        return FailureResult(
          ValidationFailure(
            'Cannot keep an existing value for $kindLabel "$key".',
          ),
        );
      }
      out[key] = existing[key]!;
    } else {
      final value = patch.value;
      if (value == null) {
        return FailureResult(
          ValidationFailure('Provide a value for $kindLabel "$key".'),
        );
      }
      if (value.contains('\x00') ||
          value.contains('\r') ||
          value.contains('\n')) {
        return FailureResult(
          ValidationFailure(
            'Value for $kindLabel "$key" contains invalid line breaks.',
          ),
        );
      }
      out[key] = value;
    }
  }
  return Success(out);
}

List<McpServerConfig> _sortConfigs(Iterable<McpServerConfig> configs) {
  final list = configs.toList(growable: false)
    ..sort((a, b) {
      if (a.isHive != b.isHive) return a.isHive ? -1 : 1;
      final lower = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return lower != 0 ? lower : a.name.compareTo(b.name);
    });
  return list;
}

/// Reads secret-masked MCP server entries from a JSON harness config file
/// (`~/.claude.json` or `~/.gemini/antigravity-cli/mcp_config.json`).
Future<Result<HarnessMcpConfigListResponse>> readJsonMcpServerConfigs({
  required HarnessId harnessId,
  required String displayName,
  required String? configPath,
  required List<McpServerTransport> supportedTransports,
  required bool readEnabledFlag,
}) async {
  if (configPath == null) {
    return Success(
      HarnessMcpConfigListResponse(
        harnessId: harnessId,
        supported: true,
        reach: McpServerReach.allFolders,
        supportedTransports: supportedTransports,
        message: 'Could not locate user home directory for $displayName.',
      ),
    );
  }

  final file = File(configPath);
  if (!file.existsSync()) {
    return Success(
      HarnessMcpConfigListResponse(
        harnessId: harnessId,
        supported: true,
        reach: McpServerReach.allFolders,
        supportedTransports: supportedTransports,
      ),
    );
  }

  final Map<String, Object?> root;
  try {
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map<String, Object?>) {
      return Success(
        HarnessMcpConfigListResponse(
          harnessId: harnessId,
          supported: true,
          reach: McpServerReach.allFolders,
          supportedTransports: supportedTransports,
          message: 'Unexpected $displayName configuration shape.',
        ),
      );
    }
    root = decoded;
  } on FormatException {
    return Success(
      HarnessMcpConfigListResponse(
        harnessId: harnessId,
        supported: true,
        reach: McpServerReach.allFolders,
        supportedTransports: supportedTransports,
        message: 'Could not parse $displayName configuration.',
      ),
    );
  } on FileSystemException {
    return Success(
      HarnessMcpConfigListResponse(
        harnessId: harnessId,
        supported: true,
        reach: McpServerReach.allFolders,
        supportedTransports: supportedTransports,
        message: 'Could not read $displayName configuration.',
      ),
    );
  }

  final rawServers = root['mcpServers'];
  if (rawServers == null) {
    return Success(
      HarnessMcpConfigListResponse(
        harnessId: harnessId,
        supported: true,
        reach: McpServerReach.allFolders,
        supportedTransports: supportedTransports,
      ),
    );
  }
  if (rawServers is! Map<String, Object?>) {
    return Success(
      HarnessMcpConfigListResponse(
        harnessId: harnessId,
        supported: true,
        reach: McpServerReach.allFolders,
        supportedTransports: supportedTransports,
        message: 'Unexpected $displayName mcpServers configuration shape.',
      ),
    );
  }

  final configs = <McpServerConfig>[];
  for (final entry in rawServers.entries) {
    final name = entry.key;
    final raw = entry.value;
    if (raw is! Map<String, Object?>) {
      configs.add(
        McpServerConfig(
          name: name,
          transport: McpServerTransport.unknown,
          enabled: true,
          isHive: name == hiveMcpServerName,
          canEdit: false,
          readOnlyReason: 'Unsupported entry format in configuration file.',
        ),
      );
      continue;
    }

    final described = describeJsonMcpEntry(raw);
    final enabled = !readEnabledFlag || raw['disabled'] != true;
    final command =
        described.transport == McpServerTransport.stdio &&
            raw['command'] is String
        ? raw['command']! as String
        : null;
    final rawArgs = raw['args'];
    final argsList =
        described.transport == McpServerTransport.stdio &&
            rawArgs is List<Object?> &&
            rawArgs.every((e) => e is String)
        ? rawArgs.cast<String>()
        : const <String>[];
    final hasInvalidArgs =
        described.transport == McpServerTransport.stdio &&
        rawArgs != null &&
        (rawArgs is! List<Object?> || !rawArgs.every((e) => e is String));
    final rawEnv = raw['env'];
    final rawHeaders = raw['headers'];
    final envKeys = _sortedMapKeys(rawEnv);
    final headerKeys = _sortedMapKeys(rawHeaders);
    final isRemote =
        described.transport == McpServerTransport.http ||
        described.transport == McpServerTransport.sse;
    final rawUrl = raw['url'] ?? raw['serverUrl'];
    final hasUrl = isRemote && rawUrl is String && rawUrl.trim().isNotEmpty;
    final supported = supportedTransports.contains(described.transport);
    final canEdit = supported && !hasInvalidArgs;
    final readOnlyReason = !supported
        ? 'Transport "${described.transport.name}" cannot be edited here.'
        : hasInvalidArgs
        ? 'Command arguments contain non-string values.'
        : null;
    final hasPreservedExtras = raw.keys.any(
      (k) =>
          k != 'type' &&
          k != 'command' &&
          k != 'args' &&
          k != 'env' &&
          k != 'url' &&
          k != 'serverUrl' &&
          k != 'headers' &&
          k != 'disabled',
    );

    configs.add(
      McpServerConfig(
        name: name,
        transport: described.transport,
        enabled: enabled,
        isHive: name == hiveMcpServerName,
        canEdit: canEdit,
        readOnlyReason: readOnlyReason,
        command: command,
        args: maskMcpArgs(argsList),
        host: described.host,
        urlMasked: hasUrl,
        envKeys: envKeys,
        headerKeys: headerKeys,
        hasPreservedExtras: hasPreservedExtras,
      ),
    );
  }

  return Success(
    HarnessMcpConfigListResponse(
      harnessId: harnessId,
      supported: true,
      reach: McpServerReach.allFolders,
      supportedTransports: supportedTransports,
      servers: _sortConfigs(configs),
    ),
  );
}

List<String> _sortedMapKeys(Object? raw) {
  if (raw is! Map<Object?, Object?>) return const <String>[];
  final keys = <String>[
    for (final key in raw.keys)
      if (key is String) key,
  ]..sort();
  return keys;
}

/// Adds or updates a server entry in a JSON harness config file atomically
/// with a `.bak` backup, leaving the file untouched on any error.
Future<Result<void>> writeJsonMcpServer({
  required String displayName,
  required String? configPath,
  required List<McpServerTransport> supportedTransports,
  required String defaultRemoteUrlKey,
  required bool includeTypeField,
  required SaveMcpServerRequest request,
  String? existingServerName,
}) async {
  final isCreate = existingServerName == null;
  if (configPath == null) {
    return FailureResult(
      HarnessMcpInstallFailure(
        'Could not locate user home directory for $displayName config.',
      ),
    );
  }

  final file = File(configPath);
  final Map<String, Object?> root;
  if (!file.existsSync()) {
    if (!isCreate) {
      return FailureResult(
        NotFoundFailure('$displayName config file not found.'),
      );
    }
    root = <String, Object?>{};
  } else {
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, Object?>) {
        return FailureResult(
          ValidationFailure('Unexpected $displayName configuration shape.'),
        );
      }
      root = Map<String, Object?>.of(decoded);
    } on FormatException {
      return FailureResult(
        ValidationFailure('Could not parse $displayName configuration.'),
      );
    } on FileSystemException catch (e) {
      return FailureResult(
        HarnessMcpInstallFailure(
          sanitizeMcpReason(
                'Failed to read $displayName configuration: ${e.message}',
              ) ??
              'Failed to read $displayName configuration.',
        ),
      );
    }
  }

  final rawServers = root['mcpServers'];
  if (rawServers != null && rawServers is! Map<String, Object?>) {
    return FailureResult(
      ValidationFailure(
        'Unexpected $displayName mcpServers configuration shape.',
      ),
    );
  }
  final servers = rawServers is Map<String, Object?>
      ? Map<String, Object?>.of(rawServers)
      : <String, Object?>{};

  final secrets = <String>{};
  Map<String, Object?>? existingEntry;
  ExistingMcpServerData? existingData;
  if (!isCreate) {
    final validPathName = validateMcpServerName(existingServerName);
    if (validPathName case FailureResult<String>(:final failure)) {
      return FailureResult(failure);
    }
    if (!servers.containsKey(existingServerName)) {
      return FailureResult(
        NotFoundFailure(
          'MCP server "$existingServerName" was not found in $displayName.',
        ),
      );
    }
    final rawEntry = servers[existingServerName];
    if (rawEntry is! Map<String, Object?>) {
      return const FailureResult(
        ValidationFailure('Unsupported entry format in configuration file.'),
      );
    }
    collectSecretsFromMcpEntry(rawEntry, secrets);
    existingEntry = Map<String, Object?>.of(rawEntry);
    existingData = _existingDataFromJsonEntry(rawEntry);
  }

  final validated = validateAndResolveMcpServerRequest(
    request: request,
    supportedTransports: supportedTransports,
    pathServerName: existingServerName,
    existing: existingData,
  );
  if (validated case FailureResult<({String name, ResolvedMcpServerData data})>(
    :final failure,
  )) {
    return FailureResult(failure);
  }
  final (:name, :data) = validated.valueOrNull!;
  if (isCreate && servers.containsKey(name)) {
    return FailureResult(
      ConflictFailure('MCP server "$name" already exists in $displayName.'),
    );
  }

  secrets
    ..addAll(data.env.values)
    ..addAll(data.headers.values);
  if (data.url != null) collectSecretsFromUrl(data.url!, secrets);

  final updated = existingEntry == null
      ? <String, Object?>{}
      : Map<String, Object?>.of(existingEntry);

  final hadType = updated.containsKey('type');
  if (data.transport == McpServerTransport.stdio) {
    updated
      ..remove('url')
      ..remove('serverUrl')
      ..remove('headers')
      ..['command'] = data.command;
    if (data.args.isEmpty) {
      updated.remove('args');
    } else {
      updated['args'] = data.args;
    }
    if (data.env.isEmpty) {
      updated.remove('env');
    } else {
      updated['env'] = data.env;
    }
    if (includeTypeField || hadType) {
      updated['type'] = 'stdio';
    }
  } else {
    final urlKey = updated.containsKey('serverUrl')
        ? 'serverUrl'
        : updated.containsKey('url')
        ? 'url'
        : defaultRemoteUrlKey;
    updated
      ..remove('command')
      ..remove('args')
      ..remove('env')
      ..remove(urlKey == 'serverUrl' ? 'url' : 'serverUrl')
      ..[urlKey] = data.url;
    if (data.headers.isEmpty) {
      updated.remove('headers');
    } else {
      updated['headers'] = data.headers;
    }
    if (includeTypeField || hadType) {
      updated['type'] = data.transport == McpServerTransport.sse
          ? 'sse'
          : 'http';
    }
  }

  servers[name] = updated;
  root['mcpServers'] = servers;

  try {
    const encoder = JsonEncoder.withIndent('  ');
    await writeFileAtomicallyWithBackup(
      configPath,
      '${encoder.convert(root)}\n',
    );
    return const Success<void>(null);
  } on FileSystemException catch (e) {
    return FailureResult(
      HarnessMcpInstallFailure(
        sanitizeMcpReason(
              'Failed to write $displayName configuration: ${e.message}',
              secrets: secrets,
            ) ??
            'Failed to write $displayName configuration.',
      ),
    );
  }
}

/// Removes [serverName] from a JSON harness config file atomically with a
/// `.bak` backup.
Future<Result<void>> removeJsonMcpServer({
  required String displayName,
  required String? configPath,
  required String serverName,
}) async {
  final validName = validateMcpServerName(serverName);
  if (validName case FailureResult<String>(:final failure)) {
    return FailureResult(failure);
  }
  if (configPath == null) {
    return FailureResult(
      HarnessMcpInstallFailure(
        'Could not locate user home directory for $displayName config.',
      ),
    );
  }
  final file = File(configPath);
  if (!file.existsSync()) {
    return FailureResult(
      NotFoundFailure(
        'MCP server "$serverName" was not found in $displayName.',
      ),
    );
  }

  final Map<String, Object?> root;
  try {
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map<String, Object?>) {
      return FailureResult(
        ValidationFailure('Unexpected $displayName configuration shape.'),
      );
    }
    root = Map<String, Object?>.of(decoded);
  } on FormatException {
    return FailureResult(
      ValidationFailure('Could not parse $displayName configuration.'),
    );
  } on FileSystemException catch (e) {
    return FailureResult(
      HarnessMcpInstallFailure(
        sanitizeMcpReason(
              'Failed to read $displayName configuration: ${e.message}',
            ) ??
            'Failed to read $displayName configuration.',
      ),
    );
  }

  final rawServers = root['mcpServers'];
  if (rawServers is! Map<String, Object?> ||
      !rawServers.containsKey(serverName)) {
    return FailureResult(
      NotFoundFailure(
        'MCP server "$serverName" was not found in $displayName.',
      ),
    );
  }

  final secrets = <String>{};
  collectSecretsFromMcpEntry(rawServers[serverName], secrets);
  final servers = Map<String, Object?>.of(rawServers)..remove(serverName);
  root['mcpServers'] = servers;

  try {
    const encoder = JsonEncoder.withIndent('  ');
    await writeFileAtomicallyWithBackup(
      configPath,
      '${encoder.convert(root)}\n',
    );
    return const Success<void>(null);
  } on FileSystemException catch (e) {
    return FailureResult(
      HarnessMcpInstallFailure(
        sanitizeMcpReason(
              'Failed to write $displayName configuration: ${e.message}',
              secrets: secrets,
            ) ??
            'Failed to write $displayName configuration.',
      ),
    );
  }
}

ExistingMcpServerData _existingDataFromJsonEntry(Map<String, Object?> entry) {
  final described = describeJsonMcpEntry(entry);
  final rawArgs = entry['args'];
  final args = rawArgs is List<Object?> && rawArgs.every((e) => e is String)
      ? rawArgs.cast<String>()
      : const <String>[];
  final rawUrl = entry['url'] ?? entry['serverUrl'];
  return ExistingMcpServerData(
    transport: described.transport,
    args: args,
    url: rawUrl is String ? rawUrl : null,
    env: _readStringMap(entry['env']),
    headers: _readStringMap(entry['headers']),
  );
}

Map<String, String> _readStringMap(Object? raw) {
  if (raw is! Map<Object?, Object?>) return const <String, String>{};
  return <String, String>{
    for (final entry in raw.entries)
      if (entry.key is String && entry.value is String)
        entry.key! as String: entry.value! as String,
  };
}

/// Encodes a string as a TOML basic string.
String encodeTomlBasicString(String value) {
  final buf = StringBuffer('"');
  for (final unit in value.runes) {
    switch (unit) {
      case 0x08:
        buf.write(r'\b');
      case 0x09:
        buf.write(r'\t');
      case 0x0A:
        buf.write(r'\n');
      case 0x0C:
        buf.write(r'\f');
      case 0x0D:
        buf.write(r'\r');
      case 0x22:
        buf.write(r'\"');
      case 0x5C:
        buf.write(r'\\');
      default:
        if (unit < 0x20 || unit == 0x7F) {
          buf
            ..write(r'\u')
            ..write(unit.toRadixString(16).padLeft(4, '0'));
        } else {
          buf.writeCharCode(unit);
        }
    }
  }
  buf.write('"');
  return buf.toString();
}

/// Formats a TOML key segment as bare when safe, otherwise quoted.
String formatTomlKey(String key) =>
    _bareTomlKey.hasMatch(key) ? key : encodeTomlBasicString(key);

/// Parsed editable metadata and internal secret state for a Codex TOML file.
typedef ParsedTomlMcpCrud = ({
  List<McpServerConfig> configs,
  Map<String, ExistingMcpServerData> existingByName,
  Set<String> inlineNames,
  Set<String> secrets,
});

/// Parses `[mcp_servers.*]` sections in Codex's `config.toml` for CRUD.
ParsedTomlMcpCrud parseTomlMcpCrud(String source) {
  final lines = const LineSplitter().convert(source);
  final builders = <String, _TomlCrudBuilder>{};
  final inlineNames = <String>{};
  final secrets = <String>{};

  String? currentTable;
  String? currentServer;
  String? currentSubTable;

  for (var i = 0; i < lines.length; i++) {
    final trimmed = stripTomlComment(lines[i]).trim();
    if (trimmed.isEmpty) continue;

    if (trimmed.startsWith('[') &&
        !trimmed.startsWith('[[') &&
        trimmed.endsWith(']')) {
      final header = trimmed.substring(1, trimmed.length - 1).trim();
      final parts = parseTomlPath(header);
      currentTable = header;
      currentServer = null;
      currentSubTable = null;
      if (parts != null && parts.isNotEmpty && parts.first == 'mcp_servers') {
        if (parts.length == 2) {
          currentServer = parts[1];
          builders.putIfAbsent(currentServer, _TomlCrudBuilder.new);
        } else if (parts.length == 3) {
          currentServer = parts[1];
          currentSubTable = parts[2];
          builders.putIfAbsent(currentServer, _TomlCrudBuilder.new);
        }
      }
      continue;
    }

    if (trimmed.startsWith('[[')) {
      currentTable = null;
      currentServer = null;
      currentSubTable = null;
      continue;
    }

    final eqIndex = findTomlAssignmentEquals(trimmed);
    if (eqIndex == -1) continue;
    final keyParts = parseTomlPath(trimmed.substring(0, eqIndex).trim());
    var valuePart = trimmed.substring(eqIndex + 1).trim();
    if (keyParts == null || keyParts.isEmpty) continue;

    if (currentTable == 'mcp_servers') {
      if (keyParts.length == 1 && valuePart.startsWith('{')) {
        inlineNames.add(keyParts.first);
        final builder = builders.putIfAbsent(
          keyParts.first,
          _TomlCrudBuilder.new,
        )..isInline = true;
        final inlineEnabled = RegExp(r'(?:[{,]\s*)enabled\s*=\s*(true|false)\b')
            .firstMatch(valuePart);
        if (inlineEnabled != null) {
          builder.enabled = inlineEnabled.group(1) == 'true';
        }
        final inlineUrl = RegExp(
          r'(?:[{,]\s*)url\s*=\s*("(?:\\.|[^"])*"|'
          "'"
          "[^']*'"
          ')',
        ).firstMatch(valuePart);
        if (inlineUrl != null) {
          final parsedUrl = parseTomlStringValue(inlineUrl.group(1)!);
          if (parsedUrl != null) {
            builder.url = parsedUrl;
            collectSecretsFromUrl(parsedUrl, secrets);
          }
        }
        final inlineCmd = RegExp(
          r'(?:[{,]\s*)command\s*=\s*("(?:\\.|[^"])*"|'
          "'"
          "[^']*'"
          ')',
        ).firstMatch(valuePart);
        if (inlineCmd != null) {
          builder.command = parseTomlStringValue(inlineCmd.group(1)!);
        }
      }
      continue;
    }

    if (currentServer == null) continue;
    final builder = builders[currentServer]!;

    if (currentSubTable == 'env') {
      final str = parseTomlStringValue(valuePart);
      if (str != null) {
        builder.env[keyParts.join('.')] = str;
        addMcpSecretValue(secrets, str);
      }
      continue;
    }
    if (currentSubTable == 'http_headers') {
      final str = parseTomlStringValue(valuePart);
      if (str != null) {
        builder.headers[keyParts.join('.')] = str;
        addMcpSecretValue(secrets, str);
      }
      continue;
    }
    if (currentSubTable != null) {
      builder.hasExtras = true;
      if (currentSubTable == 'env_http_headers') {
        final str = parseTomlStringValue(valuePart);
        if (str != null) addMcpSecretValue(secrets, str);
      }
      continue;
    }

    if (keyParts.length == 1) {
      switch (keyParts.first) {
        case 'enabled':
          if (valuePart == 'true') builder.enabled = true;
          if (valuePart == 'false') builder.enabled = false;
        case 'command':
          builder.command = parseTomlStringValue(valuePart);
        case 'url':
          final url = parseTomlStringValue(valuePart);
          if (url != null) {
            builder.url = url;
            collectSecretsFromUrl(url, secrets);
          }
        case 'args':
          final consumed = _readMultilineTomlArray(lines, i, valuePart);
          i = consumed.endLine;
          valuePart = consumed.combined;
          collectTomlArraySecrets(valuePart, secrets);
          builder.args = _parseTomlStringArray(valuePart);
        case 'env':
          if (valuePart.startsWith('{')) {
            collectTomlInlineTableSecrets(valuePart, secrets);
            builder.env.addAll(_parseTomlInlineStringMap(valuePart));
          }
        case 'http_headers':
          if (valuePart.startsWith('{')) {
            collectTomlInlineTableSecrets(valuePart, secrets);
            builder.headers.addAll(_parseTomlInlineStringMap(valuePart));
          }
        default:
          builder.hasExtras = true;
      }
    } else if (keyParts.length == 2 && keyParts.first == 'env') {
      final str = parseTomlStringValue(valuePart);
      if (str != null) {
        builder.env[keyParts[1]] = str;
        addMcpSecretValue(secrets, str);
      }
    } else if (keyParts.length == 2 && keyParts.first == 'http_headers') {
      final str = parseTomlStringValue(valuePart);
      if (str != null) {
        builder.headers[keyParts[1]] = str;
        addMcpSecretValue(secrets, str);
      }
    } else {
      builder.hasExtras = true;
    }
  }

  final configs = <McpServerConfig>[];
  final existingByName = <String, ExistingMcpServerData>{};
  for (final entry in builders.entries) {
    final name = entry.key;
    final b = entry.value;
    final transport = b.url != null
        ? McpServerTransport.http
        : b.command != null
        ? McpServerTransport.stdio
        : McpServerTransport.unknown;
    final isEditable =
        !b.isInline &&
        (transport == McpServerTransport.stdio ||
            transport == McpServerTransport.http);
    final reason = b.isInline
        ? 'Inline TOML entries cannot be edited safely from Agentic Hive.'
        : !isEditable
        ? 'Unsupported entry format in Codex config.toml.'
        : null;
    configs.add(
      McpServerConfig(
        name: name,
        transport: transport,
        enabled: b.enabled,
        isHive: name == hiveMcpServerName,
        canEdit: isEditable,
        canRemove: !b.isInline,
        readOnlyReason: reason,
        command: transport == McpServerTransport.stdio ? b.command : null,
        args: transport == McpServerTransport.stdio
            ? maskMcpArgs(b.args)
            : const <McpServerArg>[],
        host: transport == McpServerTransport.http
            ? sanitizeMcpHost(b.url)
            : null,
        urlMasked: transport == McpServerTransport.http && b.url != null,
        envKeys: b.env.keys.toList()..sort(),
        headerKeys: b.headers.keys.toList()..sort(),
        hasPreservedExtras: b.hasExtras,
      ),
    );
    existingByName[name] = ExistingMcpServerData(
      transport: transport,
      args: b.args,
      url: b.url,
      env: b.env,
      headers: b.headers,
    );
  }

  return (
    configs: _sortConfigs(configs),
    existingByName: existingByName,
    inlineNames: inlineNames,
    secrets: secrets,
  );
}

final class _TomlCrudBuilder {
  bool enabled = true;
  bool isInline = false;
  bool hasExtras = false;
  String? command;
  String? url;
  List<String> args = const <String>[];
  final Map<String, String> env = <String, String>{};
  final Map<String, String> headers = <String, String>{};
}

({String combined, int endLine}) _readMultilineTomlArray(
  List<String> lines,
  int startLine,
  String initialValue,
) {
  if (!initialValue.startsWith('[') || _hasBalancedBrackets(initialValue)) {
    return (combined: initialValue, endLine: startLine);
  }
  final buf = StringBuffer(initialValue);
  var i = startLine;
  while (i + 1 < lines.length) {
    i++;
    buf
      ..write(' ')
      ..write(stripTomlComment(lines[i]).trim());
    if (_hasBalancedBrackets(buf.toString())) break;
  }
  return (combined: buf.toString(), endLine: i);
}

bool _hasBalancedBrackets(String text) {
  var depth = 0;
  String? quote;
  var escaped = false;
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (escaped) {
      escaped = false;
      continue;
    }
    if (quote == '"') {
      if (ch == r'\') {
        escaped = true;
      } else if (ch == '"') {
        quote = null;
      }
      continue;
    }
    if (quote == "'") {
      if (ch == "'") quote = null;
      continue;
    }
    if (ch == '"' || ch == "'") {
      quote = ch;
    } else if (ch == '[') {
      depth++;
    } else if (ch == ']') {
      depth--;
      if (depth <= 0) return true;
    }
  }
  return false;
}

List<String> _parseTomlStringArray(String value) {
  final pattern = RegExp(
    r'"(?:\\.|[^"])*"|'
    "'"
    "[^']*'",
  );
  return <String>[
    for (final m in pattern.allMatches(value))
      ?parseTomlStringValue(m.group(0)!),
  ];
}

Map<String, String> _parseTomlInlineStringMap(String table) {
  final inner = table.trim();
  if (!inner.startsWith('{') || !inner.endsWith('}')) {
    return const <String, String>{};
  }
  final body = inner.substring(1, inner.length - 1).trim();
  if (body.isEmpty) return const <String, String>{};
  final map = <String, String>{};
  for (final pair in _splitTopLevel(body, ',')) {
    final eq = findTomlAssignmentEquals(pair);
    if (eq == -1) continue;
    final keyParts = parseTomlPath(pair.substring(0, eq).trim());
    final value = parseTomlStringValue(pair.substring(eq + 1).trim());
    if (keyParts != null && keyParts.isNotEmpty && value != null) {
      map[keyParts.join('.')] = value;
    }
  }
  return map;
}

List<String> _splitTopLevel(String input, String delimiter) {
  final parts = <String>[];
  String? quote;
  var escaped = false;
  var start = 0;
  for (var i = 0; i < input.length; i++) {
    final ch = input[i];
    if (escaped) {
      escaped = false;
      continue;
    }
    if (quote == '"') {
      if (ch == r'\') {
        escaped = true;
      } else if (ch == '"') {
        quote = null;
      }
      continue;
    }
    if (quote == "'") {
      if (ch == "'") quote = null;
      continue;
    }
    if (ch == '"' || ch == "'") {
      quote = ch;
    } else if (ch == delimiter) {
      parts.add(input.substring(start, i));
      start = i + 1;
    }
  }
  parts.add(input.substring(start));
  return parts;
}

/// Appends a new `[mcp_servers.<name>]` section (and optional `.env` /
/// `.http_headers` sub-table) to Codex `config.toml`.
String addTomlMcpServer(
  String source, {
  required String name,
  required ResolvedMcpServerData data,
}) {
  final eol = source.contains('\r\n') ? '\r\n' : '\n';
  final block = _renderTomlServerSection(name, data, eol);
  if (source.trim().isEmpty) {
    return '$block$eol';
  }
  final normalized = source.endsWith('\n') ? source : '$source$eol';
  final needsBlank = !normalized.endsWith('$eol$eol');
  return '$normalized${needsBlank ? eol : ''}$block$eol';
}

/// Replaces the managed fields of `[mcp_servers.<name>]` in Codex
/// `config.toml`, preserving comments, unrelated tables, unknown keys, and
/// other sub-tables such as `env_http_headers`.
String? updateTomlMcpServer(
  String source, {
  required String name,
  required ResolvedMcpServerData data,
}) {
  final lines = const LineSplitter().convert(source);
  final eol = source.contains('\r\n') ? '\r\n' : '\n';
  final trailingNewline = source.endsWith('\n') ? eol : '';

  final sections = _indexTomlSections(lines);
  final mainIdx = sections.indexWhere(
    (s) =>
        s.parts != null &&
        s.parts!.length == 2 &&
        s.parts![0] == 'mcp_servers' &&
        s.parts![1] == name,
  );
  if (mainIdx == -1) return null;

  final main = sections[mainIdx];
  final keptMainLines = <String>[lines[main.start]];
  for (var i = main.start + 1; i < main.end; i++) {
    final trimmed = stripTomlComment(lines[i]).trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) {
      keptMainLines.add(lines[i]);
      continue;
    }
    final eq = findTomlAssignmentEquals(trimmed);
    if (eq == -1) {
      keptMainLines.add(lines[i]);
      continue;
    }
    final keyParts = parseTomlPath(trimmed.substring(0, eq).trim());
    final valuePart = trimmed.substring(eq + 1).trim();
    if (keyParts != null &&
        keyParts.isNotEmpty &&
        _isManagedTomlKey(keyParts)) {
      if (keyParts.length == 1 && keyParts.first == 'args') {
        i = _readMultilineTomlArray(lines, i, valuePart).endLine;
      }
      continue;
    }
    keptMainLines.add(lines[i]);
  }

  // Trim trailing blanks before inserting the rewritten fields.
  final trailingBlanks = <String>[];
  while (keptMainLines.length > 1 && keptMainLines.last.trim().isEmpty) {
    trailingBlanks.insert(0, keptMainLines.removeLast());
  }
  keptMainLines.addAll(_renderTomlMainFields(data));
  final subTablesToEmit = _renderTomlManagedSubTables(name, data);
  if (subTablesToEmit.isNotEmpty) {
    keptMainLines
      ..add('')
      ..addAll(subTablesToEmit);
  }
  keptMainLines.addAll(trailingBlanks);

  // Drop only old `.env` and `.http_headers` sub-tables; keep all others.
  final dropRanges = <(int, int)>[
    (main.start, main.end),
    for (final s in sections)
      if (s.parts != null &&
          s.parts!.length == 3 &&
          s.parts![0] == 'mcp_servers' &&
          s.parts![1] == name &&
          (s.parts![2] == 'env' || s.parts![2] == 'http_headers'))
        (s.start, s.end),
  ]..sort((a, b) => a.$1.compareTo(b.$1));

  final out = <String>[];
  var cursor = 0;
  for (final (start, end) in dropRanges) {
    if (cursor < start) {
      out.addAll(lines.sublist(cursor, start));
    }
    if (start == main.start) {
      out.addAll(keptMainLines);
    }
    cursor = end;
  }
  if (cursor < lines.length) {
    out.addAll(lines.sublist(cursor));
  }
  return '${out.join(eol)}$trailingNewline';
}

/// Removes `[mcp_servers.<name>]` and all `[mcp_servers.<name>.*]` sub-tables
/// from Codex `config.toml`.
String? removeTomlMcpServer(String source, {required String name}) {
  final lines = const LineSplitter().convert(source);
  final eol = source.contains('\r\n') ? '\r\n' : '\n';
  final trailingNewline = source.endsWith('\n') ? eol : '';
  final sections = _indexTomlSections(lines);
  final dropRanges = <(int, int)>[
    for (final s in sections)
      if (s.parts != null &&
          s.parts!.length >= 2 &&
          s.parts![0] == 'mcp_servers' &&
          s.parts![1] == name)
        (s.start, s.end),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  if (dropRanges.isEmpty) return null;

  final out = <String>[];
  var cursor = 0;
  for (final (start, end) in dropRanges) {
    if (cursor < start) {
      out.addAll(lines.sublist(cursor, start));
    }
    cursor = end;
  }
  if (cursor < lines.length) {
    out.addAll(lines.sublist(cursor));
  }
  // Remove leading blank lines left behind if the first section was deleted.
  while (out.isNotEmpty && out.first.trim().isEmpty) {
    out.removeAt(0);
  }
  return out.isEmpty ? '' : '${out.join(eol)}$trailingNewline';
}

bool _isManagedTomlKey(List<String> keyParts) {
  final first = keyParts.first;
  if (keyParts.length == 1) {
    return first == 'command' ||
        first == 'args' ||
        first == 'url' ||
        first == 'env' ||
        first == 'http_headers';
  }
  return keyParts.length == 2 && (first == 'env' || first == 'http_headers');
}

String _renderTomlServerSection(
  String name,
  ResolvedMcpServerData data,
  String eol,
) {
  final lines = <String>[
    '[mcp_servers.${formatTomlKey(name)}]',
    ..._renderTomlMainFields(data),
  ];
  final subTables = _renderTomlManagedSubTables(name, data);
  if (subTables.isNotEmpty) {
    lines
      ..add('')
      ..addAll(subTables);
  }
  return lines.join(eol);
}

List<String> _renderTomlMainFields(ResolvedMcpServerData data) {
  if (data.transport == McpServerTransport.stdio) {
    return <String>[
      'command = ${encodeTomlBasicString(data.command!)}',
      if (data.args.isNotEmpty)
        'args = [${data.args.map(encodeTomlBasicString).join(', ')}]',
    ];
  }
  return <String>['url = ${encodeTomlBasicString(data.url!)}'];
}

List<String> _renderTomlManagedSubTables(
  String name,
  ResolvedMcpServerData data,
) {
  final map = data.transport == McpServerTransport.stdio
      ? data.env
      : data.headers;
  if (map.isEmpty) return const <String>[];
  final subName = data.transport == McpServerTransport.stdio
      ? 'env'
      : 'http_headers';
  final keys = map.keys.toList()..sort();
  return <String>[
    '[mcp_servers.${formatTomlKey(name)}.$subName]',
    for (final key in keys)
      '${formatTomlKey(key)} = ${encodeTomlBasicString(map[key]!)}',
  ];
}

List<({int start, int end, List<String>? parts})> _indexTomlSections(
  List<String> lines,
) {
  final starts = <({int start, List<String>? parts})>[];
  for (var i = 0; i < lines.length; i++) {
    final trimmed = stripTomlComment(lines[i]).trim();
    if (trimmed.startsWith('[[') && trimmed.endsWith(']]')) {
      starts.add((start: i, parts: null));
    } else if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
      final header = trimmed.substring(1, trimmed.length - 1).trim();
      starts.add((start: i, parts: parseTomlPath(header)));
    }
  }
  return <({int start, int end, List<String>? parts})>[
    for (var i = 0; i < starts.length; i++)
      (
        start: starts[i].start,
        end: i + 1 < starts.length ? starts[i + 1].start : lines.length,
        parts: starts[i].parts,
      ),
  ];
}
