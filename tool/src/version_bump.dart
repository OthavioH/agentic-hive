import 'dart:io';

import 'package:path/path.dart' as p;

/// The four files that carry the product version.
const versionTargetFiles = <String>[
  'shared/pubspec.yaml',
  'backend/pubspec.yaml',
  'frontend/pubspec.yaml',
  'backend/lib/src/version.dart',
];

final RegExp _stablePattern = RegExp(r'^v?(\d+\.\d+\.\d+)$');
final RegExp _preTagPattern = RegExp(r'^pre-v(\d+\.\d+\.\d+)(?:-(\d+))?$');
final RegExp _preSemverPattern = RegExp(r'^(\d+\.\d+\.\d+)-pre(?:\.(\d+))?$');
final RegExp _pubspecVersionPattern = RegExp(
  r'^version:\s*\S+',
  multiLine: true,
);
final RegExp _backendVersionPattern = RegExp("const backendVersion = '[^']+';");

/// Normalizes and validates [raw] into a Dart/SemVer product version string.
///
/// Accepts:
/// - `X.Y.Z` or `vX.Y.Z` → `X.Y.Z`
/// - `pre-vX.Y.Z` or `X.Y.Z-pre` → `X.Y.Z-pre`
/// - `pre-vX.Y.Z-N` or `X.Y.Z-pre.N` → `X.Y.Z-pre.N`
///
/// Throws a [FormatException] if [raw] does not match any of these formats.
String parseSemver(String raw) {
  final trimmed = raw.trim();

  if (_stablePattern.firstMatch(trimmed) case final match?) {
    return match.group(1)!;
  }

  if (_preTagPattern.firstMatch(trimmed) case final match?) {
    final base = match.group(1)!;
    final num = match.group(2);
    return num == null ? '$base-pre' : '$base-pre.$num';
  }

  if (_preSemverPattern.firstMatch(trimmed) case final match?) {
    final base = match.group(1)!;
    final num = match.group(2);
    return num == null ? '$base-pre' : '$base-pre.$num';
  }

  throw FormatException(
    'Invalid version "$raw". Expected X.Y.Z, vX.Y.Z, '
    'pre-vX.Y.Z, or pre-vX.Y.Z-N (for example 0.4.0 or pre-v0.1.0-1).',
  );
}

/// Returns the git release tag matching [raw].
///
/// - `0.4.0` → `v0.4.0`
/// - `0.4.0-pre` / `pre-v0.4.0` → `pre-v0.4.0`
/// - `0.4.0-pre.1` / `pre-v0.4.0-1` → `pre-v0.4.0-1`
String releaseTagForVersion(String raw) {
  final semver = parseSemver(raw);
  if (_preSemverPattern.firstMatch(semver) case final match?) {
    final base = match.group(1)!;
    final num = match.group(2);
    return num == null ? 'pre-v$base' : 'pre-v$base-$num';
  }
  return 'v$semver';
}

/// Replaces the `version:` field in a `pubspec.yaml` [content] with
/// [newVersion].
String updatePubspecVersion(String content, String newVersion) {
  if (!_pubspecVersionPattern.hasMatch(content)) {
    throw const FormatException('Missing "version:" field in pubspec.yaml.');
  }
  return content.replaceFirst(_pubspecVersionPattern, 'version: $newVersion');
}

/// Replaces `const backendVersion = '...';` in `backend/lib/src/version.dart`
/// [content] with [newVersion].
String updateBackendVersionDart(String content, String newVersion) {
  if (!_backendVersionPattern.hasMatch(content)) {
    throw const FormatException(
      'Missing "const backendVersion = ...;" in version.dart.',
    );
  }
  return content.replaceFirst(
    _backendVersionPattern,
    "const backendVersion = '$newVersion';",
  );
}

/// Updates the product version in all four tracked files under [rootDir].
void bumpVersionInDirectory(String rootDir, String newVersion) {
  final version = parseSemver(newVersion);
  for (final relative in const <String>[
    'shared/pubspec.yaml',
    'backend/pubspec.yaml',
    'frontend/pubspec.yaml',
  ]) {
    final file = File(p.joinAll(<String>[rootDir, ...relative.split('/')]));
    if (!file.existsSync()) {
      throw FileSystemException('Missing expected file', file.path);
    }
    file.writeAsStringSync(
      updatePubspecVersion(file.readAsStringSync(), version),
    );
  }

  final dartVersionFile = File(
    p.join(rootDir, 'backend', 'lib', 'src', 'version.dart'),
  );
  if (!dartVersionFile.existsSync()) {
    throw FileSystemException('Missing expected file', dartVersionFile.path);
  }
  dartVersionFile.writeAsStringSync(
    updateBackendVersionDart(dartVersionFile.readAsStringSync(), version),
  );
}
