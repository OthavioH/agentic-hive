import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_manager.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;

int _tempFileSeq = 0;

/// Backs up [path] to `<path>.bak` when it exists and replaces [path]
/// atomically via a flushed sibling temporary file.
///
/// On failure, deletes the temporary file and leaves [path] unchanged.
Future<void> writeFileAtomicallyWithBackup(String path, String contents) async {
  final file = File(path);
  final existed = file.existsSync();
  final tmpFile = File('$path.tmp.$pid.${++_tempFileSeq}');
  try {
    await file.parent.create(recursive: true);
    await tmpFile.writeAsString(contents, flush: true);
    if (existed) {
      await file.copy('$path.bak');
    }
    await tmpFile.rename(path);
  } on Object {
    if (tmpFile.existsSync()) {
      try {
        await tmpFile.delete();
      } on FileSystemException {
        // Best effort cleanup only.
      }
    }
    rethrow;
  }
}

/// Normalizes [folderPath] for matching project-keyed harness config maps.
String normalizeFolderMatchKey(String folderPath, p.Context pathContext) {
  var normalized = pathContext.normalize(folderPath.trim());
  while (normalized.length > 1 &&
      (normalized.endsWith('/') || normalized.endsWith(r'\'))) {
    // Keep Windows drive roots such as `C:\`.
    if (normalized.length == 3 && normalized[1] == ':') break;
    normalized = normalized.substring(0, normalized.length - 1);
  }
  if (pathContext.style == p.Style.windows) {
    normalized = normalized.replaceAll(r'\', '/').toLowerCase();
  }
  return normalized;
}

/// Collects secret-bearing string values from a raw MCP server config entry
/// solely for scrubbing CLI error output before returning or logging it.
void collectSecretsFromMcpEntry(Object? entry, Set<String> out) {
  if (entry is! Map<Object?, Object?>) return;
  for (final mapKey in const <String>[
    'env',
    'headers',
    'http_headers',
    'env_http_headers',
  ]) {
    final nested = entry[mapKey];
    if (nested is Map<Object?, Object?>) {
      for (final value in nested.values) {
        if (value is String) _addSecretValue(out, value);
      }
    }
  }
  final url = entry['url'] ?? entry['serverUrl'];
  if (url is String) {
    collectSecretsFromUrl(url, out);
  }
  final args = entry['args'];
  if (args is List<Object?>) {
    for (var i = 0; i < args.length; i++) {
      final arg = args[i];
      if (arg is! String) continue;
      if (_isHeaderOrEnvFlag(arg) && i + 1 < args.length) {
        final next = args[i + 1];
        if (next is String) {
          final sep = _isEnvFlag(arg) ? next.indexOf('=') : next.indexOf(':');
          final value = sep >= 0 ? next.substring(sep + 1) : next;
          _addSecretValue(out, value);
        }
        continue;
      }
      final eq = arg.indexOf('=');
      if (eq > 0 && _looksSecretFlag(arg.substring(0, eq))) {
        final value = arg.substring(eq + 1).trim();
        if (value.length >= 3) out.add(value);
      } else if (_looksSecretFlag(arg) && i + 1 < args.length) {
        final next = args[i + 1];
        if (next is String && next.trim().length >= 3) out.add(next.trim());
      } else if (_urlHasSecrets(arg)) {
        collectSecretsFromUrl(arg, out);
      }
    }
  }
}

void _addSecretValue(Set<String> out, String raw) {
  final trimmed = raw.trim();
  if (trimmed.length < 3) return;
  out.add(trimmed);
  final space = trimmed.indexOf(RegExp(r'\s+'));
  if (space > 0) {
    final token = trimmed.substring(space).trim();
    if (token.length >= 3) out.add(token);
  }
}

/// Adds query parameter values and userinfo credentials from [rawUrl] to [out]
/// for scrubbing error output.
void collectSecretsFromUrl(String rawUrl, Set<String> out) {
  final uri = Uri.tryParse(rawUrl.trim());
  if (uri == null) return;
  if (uri.userInfo.isNotEmpty) {
    out.add(uri.userInfo);
    for (final part in uri.userInfo.split(':')) {
      if (part.length >= 3) out.add(part);
    }
  }
  for (final value in uri.queryParameters.values) {
    if (value.trim().length >= 3) out.add(value.trim());
  }
}

bool _looksSecretFlag(String name) => _secretFlagPattern.hasMatch(name);

bool _isHeaderOrEnvFlag(String arg) =>
    arg == '-H' || arg == '--header' || _isEnvFlag(arg);

bool _isEnvFlag(String arg) => arg == '-e' || arg == '--env';

bool _urlHasSecrets(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null) return false;
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' &&
      scheme != 'https' &&
      scheme != 'ws' &&
      scheme != 'wss') {
    return false;
  }
  return uri.userInfo.isNotEmpty || uri.hasQuery;
}

/// Returns `true` when [name] looks like a secret-bearing CLI flag.
bool looksSecretMcpFlag(String name) => _looksSecretFlag(name);

/// Returns `true` when [raw] is an HTTP(S)/WS(S) URL with userinfo or query
/// parameters.
bool mcpUrlHasSecrets(String raw) => _urlHasSecrets(raw);

/// Strips comment from one TOML line.
String stripTomlComment(String line) => _stripTomlComment(line);

/// Finds the assignment `=` index on one uncommented TOML line.
int findTomlAssignmentEquals(String line) => _findTomlAssignmentEquals(line);

/// Parses a dotted/quoted TOML key path.
List<String>? parseTomlPath(String raw) => _parseTomlPath(raw);

/// Parses a TOML single- or double-quoted string value.
String? parseTomlStringValue(String value) => _parseTomlStringValue(value);

/// Collects secret values from an inline TOML table into [secrets].
void collectTomlInlineTableSecrets(String table, Set<String> secrets) =>
    _collectInlineTableSecrets(table, secrets);

/// Collects secret values from a TOML string array into [secrets].
void collectTomlArraySecrets(String value, Set<String> secrets) =>
    _collectTomlArraySecrets(value, secrets);

/// Adds one secret string to [out] when long enough to be meaningful.
void addMcpSecretValue(Set<String> out, String raw) =>
    _addSecretValue(out, raw);

final RegExp _secretFlagPattern = RegExp(
  'token|secret|password|passwd|key|auth|cookie|credential',
  caseSensitive: false,
);

/// Derives transport kind and safe `scheme://host[:port]` from a JSON MCP
/// server entry without exposing command, args, env, headers, or URL secrets.
({McpServerTransport transport, String? host}) describeJsonMcpEntry(
  Map<String, Object?> entry,
) {
  final rawType = entry['type'];
  final type = rawType is String ? rawType.trim().toLowerCase() : null;
  final rawUrl = entry['url'] ?? entry['serverUrl'];
  final url = rawUrl is String ? rawUrl : null;
  final hasCommand = entry['command'] is String;
  final transport = switch (type) {
    'stdio' => McpServerTransport.stdio,
    'http' || 'streamable_http' || 'streamable-http' => McpServerTransport.http,
    'sse' => McpServerTransport.sse,
    _ when url != null => McpServerTransport.http,
    _ when hasCommand => McpServerTransport.stdio,
    _ => McpServerTransport.unknown,
  };
  final host = transport == McpServerTransport.stdio
      ? null
      : sanitizeMcpHost(url);
  return (transport: transport, host: host);
}

/// Summary of one `[mcp_servers.<name>]` section parsed from TOML.
typedef TomlMcpServerEntry = ({
  String name,
  bool enabled,
  McpServerTransport transport,
  String? host,
});

/// Result of parsing `[mcp_servers.*]` sections in a Codex `config.toml`.
typedef ParsedTomlMcpConfig = ({
  List<TomlMcpServerEntry> servers,
  Set<String> inlineServerNames,
  Set<String> secrets,
});

/// Parses `[mcp_servers.<name>]` sections from a TOML [source] without
/// exposing commands, args, env values, header values, or raw URLs.
ParsedTomlMcpConfig parseTomlMcpServers(String source) {
  final lines = const LineSplitter().convert(source);
  final builders = <String, _TomlServerBuilder>{};
  final inlineServerNames = <String>{};
  final secrets = <String>{};

  String? currentTable;
  String? currentServer;
  String? currentSubTable;

  for (final rawLine in lines) {
    final trimmed = _stripTomlComment(rawLine).trim();
    if (trimmed.isEmpty) continue;

    if (trimmed.startsWith('[') &&
        !trimmed.startsWith('[[') &&
        trimmed.endsWith(']')) {
      final header = trimmed.substring(1, trimmed.length - 1).trim();
      final parts = _parseTomlPath(header);
      currentTable = header;
      currentServer = null;
      currentSubTable = null;
      if (parts != null && parts.isNotEmpty && parts.first == 'mcp_servers') {
        if (parts.length == 2) {
          currentServer = parts[1];
          builders.putIfAbsent(currentServer, _TomlServerBuilder.new);
        } else if (parts.length == 3) {
          currentServer = parts[1];
          currentSubTable = parts[2];
          builders.putIfAbsent(currentServer, _TomlServerBuilder.new);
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

    final eqIndex = _findTomlAssignmentEquals(trimmed);
    if (eqIndex == -1) continue;
    final keyPart = trimmed.substring(0, eqIndex).trim();
    final valuePart = trimmed.substring(eqIndex + 1).trim();
    final keyParts = _parseTomlPath(keyPart);
    if (keyParts == null || keyParts.isEmpty) continue;

    if (currentTable == 'mcp_servers') {
      if (keyParts.length == 1 && valuePart.startsWith('{')) {
        inlineServerNames.add(keyParts.first);
        final parsedEnabled = _parseInlineBool(valuePart, 'enabled');
        final parsedUrl = _parseInlineString(valuePart, 'url');
        final hasCommand = _inlineHasKey(valuePart, 'command');
        if (parsedUrl != null) collectSecretsFromUrl(parsedUrl, secrets);
        final builder = builders.putIfAbsent(
          keyParts.first,
          _TomlServerBuilder.new,
        );
        if (parsedEnabled != null) builder.enabled = parsedEnabled;
        if (parsedUrl != null) {
          builder
            ..hasUrl = true
            ..host = sanitizeMcpHost(parsedUrl);
        } else if (hasCommand) {
          builder.hasCommand = true;
        }
      }
      continue;
    }

    if (currentServer == null) continue;
    final builder = builders[currentServer]!;

    if (currentSubTable == 'env' ||
        currentSubTable == 'http_headers' ||
        currentSubTable == 'env_http_headers') {
      final strVal = _parseTomlStringValue(valuePart);
      if (strVal != null) _addSecretValue(secrets, strVal);
      continue;
    }
    if (currentSubTable != null) continue;

    if (keyParts.length == 1) {
      switch (keyParts.first) {
        case 'enabled':
          if (valuePart == 'true') builder.enabled = true;
          if (valuePart == 'false') builder.enabled = false;
        case 'command':
          builder.hasCommand = true;
        case 'url':
          builder.hasUrl = true;
          final url = _parseTomlStringValue(valuePart);
          if (url != null) {
            collectSecretsFromUrl(url, secrets);
            builder.host = sanitizeMcpHost(url);
          }
        case 'env' || 'http_headers' || 'env_http_headers':
          if (valuePart.startsWith('{')) {
            _collectInlineTableSecrets(valuePart, secrets);
          }
        case 'args':
          _collectTomlArraySecrets(valuePart, secrets);
      }
    } else if (keyParts.length == 2 &&
        (keyParts.first == 'env' ||
            keyParts.first == 'http_headers' ||
            keyParts.first == 'env_http_headers')) {
      final strVal = _parseTomlStringValue(valuePart);
      if (strVal != null) _addSecretValue(secrets, strVal);
    }
  }

  return (
    servers: <TomlMcpServerEntry>[
      for (final entry in builders.entries)
        (
          name: entry.key,
          enabled: entry.value.enabled,
          transport: entry.value.hasUrl
              ? McpServerTransport.http
              : entry.value.hasCommand
              ? McpServerTransport.stdio
              : McpServerTransport.unknown,
          host: entry.value.hasUrl ? entry.value.host : null,
        ),
    ],
    inlineServerNames: inlineServerNames,
    secrets: secrets,
  );
}

/// Updates `enabled = true|false` inside `[mcp_servers.<serverName>]` while
/// preserving comments, blank lines, ordering, unknown keys, and line endings.
({String? updated, bool found, bool unsupportedInline}) setTomlMcpServerEnabled(
  String source,
  String serverName,
  bool enabled,
) {
  final lines = const LineSplitter().convert(source);
  final eol = source.contains('\r\n') ? '\r\n' : '\n';
  final trailingNewline = source.endsWith('\n') ? eol : '';
  final targetLine = 'enabled = $enabled';

  var sectionStart = -1;
  var currentTable = '';
  for (var i = 0; i < lines.length; i++) {
    final trimmed = _stripTomlComment(lines[i]).trim();
    if (trimmed.isEmpty) continue;
    if (trimmed.startsWith('[') &&
        !trimmed.startsWith('[[') &&
        trimmed.endsWith(']')) {
      final header = trimmed.substring(1, trimmed.length - 1).trim();
      final parts = _parseTomlPath(header);
      currentTable = header;
      if (parts != null &&
          parts.length == 2 &&
          parts[0] == 'mcp_servers' &&
          parts[1] == serverName) {
        sectionStart = i;
        break;
      }
      continue;
    }
    if (currentTable == 'mcp_servers') {
      final eqIndex = _findTomlAssignmentEquals(trimmed);
      if (eqIndex != -1) {
        final keyParts = _parseTomlPath(trimmed.substring(0, eqIndex).trim());
        final valuePart = trimmed.substring(eqIndex + 1).trim();
        if (keyParts != null &&
            keyParts.length == 1 &&
            keyParts.first == serverName &&
            valuePart.startsWith('{')) {
          return (updated: null, found: true, unsupportedInline: true);
        }
      }
    }
  }

  if (sectionStart == -1) {
    return (updated: null, found: false, unsupportedInline: false);
  }

  var sectionEnd = lines.length;
  for (var i = sectionStart + 1; i < lines.length; i++) {
    final trimmed = _stripTomlComment(lines[i]).trim();
    if (trimmed.startsWith('[')) {
      sectionEnd = i;
      break;
    }
  }

  var enabledLineIndex = -1;
  for (var i = sectionStart + 1; i < sectionEnd; i++) {
    final uncommented = _stripTomlComment(lines[i]).trim();
    final eqIndex = _findTomlAssignmentEquals(uncommented);
    if (eqIndex == -1) continue;
    final keyParts = _parseTomlPath(uncommented.substring(0, eqIndex).trim());
    if (keyParts != null &&
        keyParts.length == 1 &&
        keyParts.first == 'enabled') {
      enabledLineIndex = i;
      break;
    }
  }

  if (enabledLineIndex != -1) {
    final original = lines[enabledLineIndex];
    final leadingLength = original.length - original.trimLeft().length;
    final leading = original.substring(0, leadingLength);
    final commentIndex = _findTomlCommentStart(original);
    final trailingComment = commentIndex == -1
        ? ''
        : ' ${original.substring(commentIndex).trimLeft()}';
    lines[enabledLineIndex] = '$leading$targetLine$trailingComment';
  } else {
    var insertAt = sectionEnd;
    while (insertAt > sectionStart + 1 && lines[insertAt - 1].trim().isEmpty) {
      insertAt--;
    }
    lines.insert(insertAt, targetLine);
  }

  return (
    updated: '${lines.join(eol)}$trailingNewline',
    found: true,
    unsupportedInline: false,
  );
}

final class _TomlServerBuilder {
  bool enabled = true;
  bool hasCommand = false;
  bool hasUrl = false;
  String? host;
}

String _stripTomlComment(String line) {
  final idx = _findTomlCommentStart(line);
  return idx == -1 ? line : line.substring(0, idx);
}

int _findTomlCommentStart(String line) {
  String? quote;
  var escaped = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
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
    } else if (ch == '#') {
      return i;
    }
  }
  return -1;
}

int _findTomlAssignmentEquals(String line) {
  String? quote;
  var escaped = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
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
    } else if (ch == '=') {
      return i;
    }
  }
  return -1;
}

List<String>? _parseTomlPath(String raw) {
  final parts = <String>[];
  var i = 0;
  while (i < raw.length) {
    while (i < raw.length && (raw[i] == ' ' || raw[i] == '\t')) {
      i++;
    }
    if (i >= raw.length) break;
    if (raw[i] == '"' || raw[i] == "'") {
      final quote = raw[i++];
      final buffer = StringBuffer();
      var closed = false;
      while (i < raw.length) {
        final ch = raw[i++];
        if (quote == '"' && ch == r'\' && i < raw.length) {
          buffer.write(raw[i++]);
          continue;
        }
        if (ch == quote) {
          closed = true;
          break;
        }
        buffer.write(ch);
      }
      if (!closed) return null;
      parts.add(buffer.toString());
    } else {
      final start = i;
      while (i < raw.length &&
          raw[i] != '.' &&
          raw[i] != ' ' &&
          raw[i] != '\t') {
        i++;
      }
      final segment = raw.substring(start, i);
      if (segment.isEmpty) return null;
      parts.add(segment);
    }
    while (i < raw.length && (raw[i] == ' ' || raw[i] == '\t')) {
      i++;
    }
    if (i < raw.length) {
      if (raw[i] != '.') return null;
      i++;
    }
  }
  return parts.isEmpty ? null : parts;
}

String? _parseTomlStringValue(String value) {
  final trimmed = value.trim();
  if (trimmed.length < 2) return null;
  if (trimmed.startsWith('"') && trimmed.endsWith('"')) {
    try {
      final decoded = jsonDecode(trimmed);
      return decoded is String ? decoded : null;
    } on FormatException {
      return trimmed.substring(1, trimmed.length - 1);
    }
  }
  if (trimmed.startsWith("'") && trimmed.endsWith("'")) {
    return trimmed.substring(1, trimmed.length - 1);
  }
  return null;
}

bool? _parseInlineBool(String table, String key) {
  final match = RegExp('(?:[{,]\\s*)$key\\s*=\\s*(true|false)\\b')
      .firstMatch(table);
  return switch (match?.group(1)) {
    'true' => true,
    'false' => false,
    _ => null,
  };
}

String? _parseInlineString(String table, String key) {
  final match = RegExp(
    '(?:[{,]\\s*)$key\\s*=\\s*("(?:\\\\.|[^"])*"|\'[^\']*\')',
  ).firstMatch(table);
  final raw = match?.group(1);
  return raw == null ? null : _parseTomlStringValue(raw);
}

bool _inlineHasKey(String table, String key) =>
    RegExp('(?:[{,]\\s*)$key\\s*=').hasMatch(table);

void _collectInlineTableSecrets(String table, Set<String> secrets) {
  final match = RegExp(
    r'=\s*("(?:\\.|[^"])*"|'
    "'"
    "[^']*'"
    ')',
  );
  for (final m in match.allMatches(table)) {
    final val = _parseTomlStringValue(m.group(1)!);
    if (val != null) _addSecretValue(secrets, val);
  }
}

void _collectTomlArraySecrets(String value, Set<String> secrets) {
  final itemPattern = RegExp(
    r'"(?:\\.|[^"])*"|'
    "'"
    "[^']*'",
  );
  final items = <String>[
    for (final m in itemPattern.allMatches(value))
      ?_parseTomlStringValue(m.group(0)!),
  ];
  for (var i = 0; i < items.length; i++) {
    final item = items[i];
    final eq = item.indexOf('=');
    if (eq > 0 && _looksSecretFlag(item.substring(0, eq))) {
      final v = item.substring(eq + 1).trim();
      if (v.length >= 3) secrets.add(v);
    } else if (_looksSecretFlag(item) && i + 1 < items.length) {
      final next = items[i + 1].trim();
      if (next.length >= 3) secrets.add(next);
    }
  }
}
