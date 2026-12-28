import 'package:path/path.dart' as p;

/// Result of resolving a link tapped inside a chat conversation.
sealed class ChatLinkResolution {
  const new();
}

/// A non-file link (for example `https://`, `mailto:`, or `#anchor`).
final class ExternalOrIgnoredLink extends ChatLinkResolution {
  /// Creates an [ExternalOrIgnoredLink].
  const new(this.href);

  /// Original link target.
  final String href;
}

/// A local file link resolved inside the chat's folder.
final class ChatFileLink extends ChatLinkResolution {
  /// Creates a [ChatFileLink].
  const new({required this.relativePath, this.line});

  /// Normalized POSIX path relative to the chat folder.
  final String relativePath;

  /// Optional 1-based line number extracted from `#L12`, `#L12-L20`, or `:12`.
  final int? line;
}

/// A local file link that points outside the chat's folder.
final class OutsideChatFolderLink extends ChatLinkResolution {
  /// Creates an [OutsideChatFolderLink].
  const new(this.href);

  /// Original link target.
  final String href;
}

final RegExp _schemePattern = RegExp('^([a-zA-Z][a-zA-Z0-9+.-]*):');
final RegExp _windowsDrivePattern = RegExp(r'^[a-zA-Z]:[/\\]');
final RegExp _fragmentLinePattern = RegExp(r'^L?(\d+)(?:-L?\d+)?$');
final RegExp _colonLineSuffixPattern = RegExp(r':(\d+)(?::\d+)?$');

/// Resolves a Markdown link [href] tapped in a conversation against
/// [chatFolderPath].
///
/// Supports relative paths (`lib/main.dart`, `./lib/main.dart#L12`),
/// `file://` URIs (`file:///repo/lib/main.dart#L10-L20`), and absolute local
/// paths inside [chatFolderPath]. Rejects paths that leave [chatFolderPath]
/// with [OutsideChatFolderLink]. Non-file schemes (`http:`, `https:`,
/// `mailto:`, etc.) and fragment-only links return [ExternalOrIgnoredLink].
ChatLinkResolution resolveChatFileLink(
  String href, {
  required String chatFolderPath,
  p.Context? pathContext,
}) {
  final trimmed = href.trim();
  if (trimmed.isEmpty || trimmed.startsWith('#')) {
    return ExternalOrIgnoredLink(href);
  }

  final isWindowsRoot =
      _windowsDrivePattern.hasMatch(chatFolderPath) ||
      chatFolderPath.startsWith(r'\\');
  final ctx =
      pathContext ??
      (isWindowsRoot ? p.Context(style: p.Style.windows) : p.posix);
  final normalizedRoot = ctx.normalize(chatFolderPath);

  final schemeMatch = _schemePattern.firstMatch(trimmed);
  final scheme = schemeMatch?.group(1)?.toLowerCase();

  // Distinguish single-letter Windows drive prefixes (`C:\...`) from URI
  // schemes (`https:...`, `file:...`).
  final isWindowsDrive = _windowsDrivePattern.hasMatch(trimmed);
  if (scheme != null && !isWindowsDrive && scheme != 'file') {
    return ExternalOrIgnoredLink(href);
  }

  String rawPath;
  int? line;

  if (scheme == 'file') {
    final Uri uri;
    try {
      uri = Uri.parse(trimmed);
    } on FormatException {
      return ExternalOrIgnoredLink(href);
    }
    line = _parseLineFragment(uri.fragment);
    rawPath = _fileUriToPath(uri, windows: isWindowsRoot);
  } else {
    var working = trimmed;
    final hashIndex = working.indexOf('#');
    if (hashIndex >= 0) {
      line = _parseLineFragment(working.substring(hashIndex + 1));
      working = working.substring(0, hashIndex);
    }
    final queryIndex = working.indexOf('?');
    if (queryIndex >= 0) {
      working = working.substring(0, queryIndex);
    }
    try {
      working = Uri.decodeFull(working);
    } on Object {
      // Keep raw path when percent-encoding is malformed.
    }
    rawPath = working;
  }

  if (line == null) {
    final suffixMatch = _colonLineSuffixPattern.firstMatch(rawPath);
    if (suffixMatch != null) {
      final candidate = rawPath.substring(0, suffixMatch.start);
      // Avoid stripping a Windows drive letter (`C:10` isn't a real path,
      // `C:\foo.dart:10` has candidate `C:\foo.dart`).
      if (candidate.isNotEmpty && !RegExp(r'^[a-zA-Z]$').hasMatch(candidate)) {
        line = int.tryParse(suffixMatch.group(1)!);
        rawPath = candidate;
      }
    }
  }

  if (rawPath.isEmpty) {
    return ExternalOrIgnoredLink(href);
  }

  final isAbsolute =
      rawPath.startsWith('/') ||
      rawPath.startsWith(r'\') ||
      _windowsDrivePattern.hasMatch(rawPath);

  final String resolved;
  if (isAbsolute) {
    resolved = ctx.normalize(rawPath);
  } else {
    final parts = rawPath
        .replaceAll(r'\', '/')
        .split('/')
        .where((s) => s.isNotEmpty)
        .toList();
    if (parts.isEmpty) {
      return ExternalOrIgnoredLink(href);
    }
    resolved = ctx.normalize(ctx.joinAll(<String>[normalizedRoot, ...parts]));
  }

  if (!ctx.isWithin(normalizedRoot, resolved)) {
    return OutsideChatFolderLink(href);
  }

  final relative = ctx.relative(resolved, from: normalizedRoot);
  final relativePosix = ctx
      .split(relative)
      .where((s) => s.isNotEmpty && s != '.')
      .join('/');
  if (relativePosix.isEmpty) {
    return OutsideChatFolderLink(href);
  }

  return ChatFileLink(relativePath: relativePosix, line: line);
}

int? _parseLineFragment(String fragment) {
  if (fragment.isEmpty) return null;
  final match = _fragmentLinePattern.firstMatch(fragment);
  if (match == null) return null;
  final value = int.tryParse(match.group(1)!);
  return (value != null && value >= 1) ? value : null;
}

String _fileUriToPath(Uri uri, {required bool windows}) {
  try {
    return uri.toFilePath(windows: windows);
  } on Object {
    var path = Uri.decodeFull(uri.path);
    if (windows && RegExp('^/[a-zA-Z]:').hasMatch(path)) {
      path = path.substring(1);
    }
    return path;
  }
}
