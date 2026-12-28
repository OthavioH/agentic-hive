import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/logging/redactor.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Default timeout for listing MCP servers and checking their state.
const defaultMcpListTimeout = Duration(seconds: 10);

/// Default timeout for toggling an MCP server through a harness CLI.
const defaultMcpToggleTimeout = Duration(seconds: 15);

/// Maximum length of a sanitized MCP status reason returned to the app.
const maxMcpReasonLength = 240;

final RegExp _controlCharPattern = RegExp(r'[\x00-\x1F\x7F]');
final RegExp _ansiEscapePattern = RegExp(r'\x1B\[[0-9;?]*[ -/]*[@-~]');
final RegExp _urlPattern = RegExp(
  r'\b(?:https?|wss?)://[^\s"'
  "'"
  r'<>)\]]+',
  caseSensitive: false,
);
final RegExp _secretAssignmentPattern = RegExp(
  r'\b([\w-]*(?:token|secret|password|passwd|api[_-]?key|authorization|'
  r'cookie|credential))("?\s*[=:]\s*"?)((?:(?:basic|bearer)\s+)?[^\s,;&"'
  "'"
  ']+)',
  caseSensitive: false,
);

/// Validates an MCP server [name] before reading or writing harness config or
/// passing it as a CLI argument.
Result<String> validateMcpServerName(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) {
    return const FailureResult(
      ValidationFailure('MCP server name must not be blank.'),
    );
  }
  if (trimmed != name ||
      _controlCharPattern.hasMatch(trimmed) ||
      trimmed.contains('/') ||
      trimmed.contains(r'\') ||
      trimmed.contains(' ') ||
      trimmed.contains('\t')) {
    return const FailureResult(
      ValidationFailure('MCP server name contains invalid characters.'),
    );
  }
  if (trimmed.startsWith('-')) {
    return const FailureResult(
      ValidationFailure('MCP server name must not start with "-".'),
    );
  }
  return Success(trimmed);
}

/// Returns only `scheme://host[:port]` for an HTTP/SSE/WebSocket [rawUrl].
///
/// Strips userinfo, path, query parameters, and fragments so secrets in URLs
/// never leave the backend.
String? sanitizeMcpHost(String? rawUrl) {
  if (rawUrl == null) return null;
  final trimmed = rawUrl.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null || uri.host.isEmpty) return null;
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' &&
      scheme != 'https' &&
      scheme != 'ws' &&
      scheme != 'wss') {
    return null;
  }
  final host = uri.host.toLowerCase();
  final formattedHost = host.contains(':') ? '[$host]' : host;
  final hasExplicitPort = uri.hasPort && !_isDefaultPort(scheme, uri.port);
  return hasExplicitPort
      ? '$scheme://$formattedHost:${uri.port}'
      : '$scheme://$formattedHost';
}

bool _isDefaultPort(String scheme, int port) =>
    ((scheme == 'http' || scheme == 'ws') && port == 80) ||
    ((scheme == 'https' || scheme == 'wss') && port == 443);

/// Makes an MCP status reason safe to show, see [sanitizeHarnessText].
String? sanitizeMcpReason(
  String? raw, {
  Iterable<String> secrets = const <String>[],
}) => sanitizeHarnessText(raw, secrets: secrets, maxLength: maxMcpReasonLength);

/// Makes text a harness wrote, such as an error, safe to store and show.
///
/// Removes ANSI escapes, collapses whitespace, redacts [secrets], `Bearer`
/// credentials, secret key/value pairs, and URL paths/queries/userinfo, and
/// cuts the result to [maxLength].
String? sanitizeHarnessText(
  String? raw, {
  Iterable<String> secrets = const <String>[],
  int maxLength = 4000,
}) {
  if (raw == null) return null;
  final stripped = raw
      .replaceAll(_ansiEscapePattern, '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (stripped.isEmpty) return null;

  final redactor = Redactor(
    secrets: secrets.where((value) => value.trim().length >= 3),
  );
  var scrubbed = redactor.redactText(stripped);
  scrubbed = scrubbed.replaceAllMapped(_urlPattern, (match) {
    final safe = sanitizeMcpHost(match.group(0));
    return safe ?? Redactor.placeholder;
  });
  scrubbed = scrubbed.replaceAllMapped(
    _secretAssignmentPattern,
    (match) => '${match.group(1)}${match.group(2)}${Redactor.placeholder}',
  );
  // Second pass catches any secrets revealed after URL decoding/trimming.
  scrubbed = redactor.redactText(scrubbed);
  if (scrubbed.isEmpty) return null;
  if (scrubbed.length <= maxLength) return scrubbed;
  return '${scrubbed.substring(0, maxLength - 3)}...';
}

/// Orders [servers] with `hive` first, then case-insensitively by name.
List<McpServerInfo> sortMcpServers(Iterable<McpServerInfo> servers) {
  final list = servers.toList(growable: false)
    ..sort((a, b) {
      if (a.isHive != b.isHive) return a.isHive ? -1 : 1;
      final lower = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return lower != 0 ? lower : a.name.compareTo(b.name);
    });
  return list;
}

/// Reads and switches MCP servers owned by a single CLI harness (ADR 0047).
///
/// One implementation exists per harness; callers look up managers through
/// [HarnessMcpManagerRegistry] rather than switching on [HarnessId].
abstract interface class HarnessMcpManager {
  /// The harness identifier this manager handles.
  HarnessId get id;

  /// Where enabling or disabling a server applies in this harness.
  McpServerReach get defaultReach;

  /// Transport kinds this harness supports for user-level MCP server CRUD.
  List<McpServerTransport> get supportedTransports;

  /// Whether this harness's CLI offers a browser sign-in command for MCP
  /// servers.
  bool get supportsSignIn;

  /// Non-secret user guidance shown when [supportsSignIn] is `false`.
  String? get signInInstructions;

  /// Builds the CLI arguments that launch browser sign-in for [serverName],
  /// or returns `null` when [supportsSignIn] is `false`.
  List<String>? signInArguments(String serverName);

  /// User-level configuration file path managed directly, or `null` when the
  /// harness CLI owns storage opaquely.
  String? get configPath;

  /// Lists MCP servers for [folderPath] with live state when the harness
  /// reports it.
  ///
  /// Implementations must never expose environment values, header values,
  /// raw URLs, query parameters, commands, or command arguments.
  Future<Result<HarnessMcpServersResponse>> listServers({
    required String? executablePath,
    required String folderPath,
  });

  /// Lists user-level MCP servers in secret-masked editable form (ADR 0047).
  ///
  /// Implementations must never expose environment values, header values,
  /// raw URLs, query parameters, URL paths/userinfo, or secret arguments.
  Future<Result<HarnessMcpConfigListResponse>> listServerConfigs();

  /// Adds a new server to this harness's user-level configuration.
  Future<Result<void>> addServer({required SaveMcpServerRequest request});

  /// Updates [serverName] in this harness's user-level configuration,
  /// preserving untouched masked secrets and unknown harness fields.
  Future<Result<void>> updateServer({
    required String serverName,
    required SaveMcpServerRequest request,
  });

  /// Removes [serverName] from this harness's user-level configuration.
  Future<Result<void>> removeServer({required String serverName});

  /// Enables or disables [serverName] in the harness's own configuration,
  /// preserving everything else in it.
  Future<Result<void>> setServerEnabled({
    required String? executablePath,
    required String folderPath,
    required String serverName,
    required bool enabled,
  });

  /// Fast check for whether [serverName] is explicitly disabled in the
  /// harness's configuration for [folderPath].
  ///
  /// Must never run slow stdio health checks. Returns `false` when the server
  /// is enabled, absent, or cannot be checked.
  Future<bool> isServerExplicitlyDisabled({
    required String? executablePath,
    required String folderPath,
    required String serverName,
  });
}

/// Registry of [HarnessMcpManager]s keyed by [HarnessId].
final class HarnessMcpManagerRegistry {
  /// Creates a registry from [managers].
  new(Iterable<HarnessMcpManager> managers)
    : _byId = {for (final manager in managers) manager.id: manager};

  final Map<HarnessId, HarnessMcpManager> _byId;

  /// Returns the manager for [id], or `null` if unsupported.
  HarnessMcpManager? operator [](HarnessId id) => _byId[id];
}
