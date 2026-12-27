import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

/// Default upper bound for reading a `SKILL.md` file during discovery.
const int defaultMaxSkillFileBytes = 1024 * 1024;

/// Maximum folder nesting depth scanned inside a plugin directory.
const int defaultMaxPluginScanDepth = 4;

final RegExp _openFrontmatterPattern = RegExp(r'^---[ \t]*(?:\r?\n|$)');
final RegExp _closeFrontmatterPattern = RegExp(
  r'^---[ \t]*(?:\r?\n|$)',
  multiLine: true,
);
final RegExp _validSkillNamePattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$');
final RegExp _validSkillIdPattern = RegExp(r'^[a-f0-9]{64}$');

/// A validated skill discovered on disk before harness-specific toggle state
/// is applied.
final class ScannedSkill {
  /// Creates a [ScannedSkill].
  const new({
    required this.name,
    required this.description,
    required this.directoryPath,
    required this.skillFilePath,
    required this.origin,
    this.pluginName,
    this.pluginEnabled = true,
  });

  /// Validated skill name from `SKILL.md` frontmatter.
  final String name;

  /// Trimmed description from `SKILL.md` frontmatter (`''` when absent).
  final String description;

  /// Canonical path of the skill directory on disk.
  final String directoryPath;

  /// Canonical path of the skill's `SKILL.md` file on disk.
  final String skillFilePath;

  /// Origin category (`workspace`, `global`, or `plugin`).
  final SkillOrigin origin;

  /// Plugin name when [origin] is [SkillOrigin.plugin].
  final String? pluginName;

  /// Whether the owning plugin is enabled (`true` for non-plugin skills).
  final bool pluginEnabled;
}

/// Computes a deterministic opaque identifier for a canonical [skillFilePath].
String skillIdForPath(String skillFilePath, p.Context context) {
  var normalized = context.normalize(skillFilePath);
  if (context.style == p.Style.windows) {
    normalized = normalized.replaceAll(r'\', '/').toLowerCase();
  }
  return sha256.convert(utf8.encode(normalized)).toString();
}

/// Validates that [rawId] is a server-issued 64-char lowercase hex skill id.
Result<String> validateSkillId(String rawId) {
  if (!_validSkillIdPattern.hasMatch(rawId)) {
    return const FailureResult(ValidationFailure('Invalid skill identifier.'));
  }
  return Success(rawId);
}

/// Parses YAML frontmatter (`name` and optional `description`) from `SKILL.md`
/// bytes. Returns `null` when missing or invalid.
({String name, String description})? parseSkillMarkdown(List<int> bytes) {
  final raw = utf8.decode(bytes);
  final text = raw.startsWith('\uFEFF') ? raw.substring(1) : raw;
  final openMatch = _openFrontmatterPattern.firstMatch(text);
  if (openMatch == null) return null;

  final afterOpen = text.substring(openMatch.end);
  final closeMatch = _closeFrontmatterPattern.firstMatch(afterOpen);
  if (closeMatch == null) return null;

  final yamlDoc = loadYaml(afterOpen.substring(0, closeMatch.start));
  if (yamlDoc is! YamlMap) return null;

  final rawName = yamlDoc['name'];
  if (rawName is! String) return null;
  final name = rawName.trim();
  if (!_isValidSkillName(name)) return null;

  final rawDescription = yamlDoc['description'];
  if (rawDescription != null && rawDescription is! String) return null;
  final description = (rawDescription as String?)?.trim() ?? '';

  return (name: name, description: description);
}

bool _isValidSkillName(String name) =>
    name.isNotEmpty &&
    name.length <= 128 &&
    !name.contains('..') &&
    _validSkillNamePattern.hasMatch(name);

/// Scans direct child folders of [skillsRoot] for valid `SKILL.md` skills,
/// rejecting hidden entries and symlinks that escape [skillsRoot] or the skill
/// directory.
List<ScannedSkill> scanSkillsRoot(
  String skillsRoot,
  SkillOrigin origin,
  p.Context context, {
  int maxSkillFileBytes = defaultMaxSkillFileBytes,
  bool includeDotSystem = false,
}) {
  final String resolvedRoot;
  final List<FileSystemEntity> entries;
  try {
    final rootDir = Directory(skillsRoot);
    if (!rootDir.existsSync()) return const <ScannedSkill>[];
    resolvedRoot = context.normalize(rootDir.resolveSymbolicLinksSync());
    entries = rootDir.listSync(followLinks: false);
  } on FileSystemException {
    return const <ScannedSkill>[];
  }

  entries.sort(
    (a, b) => context.basename(a.path).compareTo(context.basename(b.path)),
  );

  final found = <ScannedSkill>[];
  for (final entry in entries) {
    final baseName = context.basename(entry.path);
    if (includeDotSystem && baseName == '.system') {
      found.addAll(
        scanSkillsRoot(
          entry.path,
          origin,
          context,
          maxSkillFileBytes: maxSkillFileBytes,
        ),
      );
      continue;
    }
    final skill = _readSkillEntry(
      entry: entry,
      resolvedRoot: resolvedRoot,
      origin: origin,
      context: context,
      maxSkillFileBytes: maxSkillFileBytes,
    );
    if (skill != null) found.add(skill);
  }
  return found;
}

/// Scans a plugin installation directory at [pluginDirPath] (contained within
/// [allowedRootPath]) for `SKILL.md` files under `skills/` (or nested agent
/// `skills/` directories), bounded by [maxDepth].
List<ScannedSkill> scanPluginSkills({
  required String pluginDirPath,
  required String allowedRootPath,
  required String pluginName,
  required bool pluginEnabled,
  required p.Context context,
  int maxSkillFileBytes = defaultMaxSkillFileBytes,
  int maxDepth = defaultMaxPluginScanDepth,
}) {
  final String resolvedAllowed;
  final String resolvedPlugin;
  try {
    final allowedDir = Directory(allowedRootPath);
    final pluginDir = Directory(pluginDirPath);
    if (!allowedDir.existsSync() || !pluginDir.existsSync()) {
      return const <ScannedSkill>[];
    }
    resolvedAllowed = context.normalize(allowedDir.resolveSymbolicLinksSync());
    resolvedPlugin = context.normalize(pluginDir.resolveSymbolicLinksSync());
    if (!context.equals(resolvedAllowed, resolvedPlugin) &&
        !context.isWithin(resolvedAllowed, resolvedPlugin)) {
      return const <ScannedSkill>[];
    }
    if (FileSystemEntity.typeSync(resolvedPlugin, followLinks: false) !=
        FileSystemEntityType.directory) {
      return const <ScannedSkill>[];
    }
  } on FileSystemException {
    return const <ScannedSkill>[];
  }

  final found = <ScannedSkill>[];
  final visitedDirs = <String>{};

  void walk(String dirPath, int depth) {
    if (depth > maxDepth) return;
    if (!visitedDirs.add(dirPath)) return;

    final List<FileSystemEntity> entries;
    try {
      entries = Directory(dirPath).listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    entries.sort(
      (a, b) => context.basename(a.path).compareTo(context.basename(b.path)),
    );

    final directSkill = _readSkillFileInsideDir(
      resolvedDir: dirPath,
      origin: SkillOrigin.plugin,
      context: context,
      maxSkillFileBytes: maxSkillFileBytes,
      pluginName: pluginName,
      pluginEnabled: pluginEnabled,
    );
    if (directSkill != null) {
      found.add(directSkill);
      return;
    }

    for (final entry in entries) {
      final baseName = context.basename(entry.path);
      if (baseName.isEmpty ||
          baseName.contains('..') ||
          baseName.contains('\u0000')) {
        continue;
      }
      // Allow `.agents` inside plugins (e.g. dart-flutter) and skip other
      // hidden/cache folders like `.git` or `.trash`.
      if (baseName.startsWith('.') && baseName != '.agents') {
        continue;
      }
      if (baseName == 'node_modules') continue;
      try {
        final entityType = FileSystemEntity.typeSync(
          entry.path,
          followLinks: false,
        );
        if (entityType != FileSystemEntityType.directory &&
            entityType != FileSystemEntityType.link) {
          continue;
        }
        final resolvedChild = context.normalize(
          entry.resolveSymbolicLinksSync(),
        );
        if (!context.isWithin(resolvedPlugin, resolvedChild)) continue;
        if (FileSystemEntity.typeSync(resolvedChild, followLinks: false) !=
            FileSystemEntityType.directory) {
          continue;
        }
        walk(resolvedChild, depth + 1);
      } on FileSystemException {
        continue;
      }
    }
  }

  walk(resolvedPlugin, 0);
  return found;
}

/// Validates that a discovered [skill]'s target still exists as a canonical
/// directory or contained regular `SKILL.md` file before passing it to the OS
/// opener.
Result<String> resolveSafeOpenPath(
  SkillInfo skill,
  SkillOpenTarget target,
  p.Context context,
) {
  try {
    final resolvedDir = context.normalize(
      Directory(skill.directoryPath).resolveSymbolicLinksSync(),
    );
    if (!context.equals(context.normalize(skill.directoryPath), resolvedDir)) {
      return const FailureResult(
        ValidationFailure('Skill directory changed on disk; refresh skills.'),
      );
    }
    if (FileSystemEntity.typeSync(resolvedDir, followLinks: false) !=
        FileSystemEntityType.directory) {
      return const FailureResult(
        NotFoundFailure('Skill directory no longer exists.'),
      );
    }

    if (target == SkillOpenTarget.folder) {
      return Success(resolvedDir);
    }

    final resolvedFile = context.normalize(
      File(skill.skillFilePath).resolveSymbolicLinksSync(),
    );
    if (!context.equals(context.normalize(skill.skillFilePath), resolvedFile)) {
      return const FailureResult(
        ValidationFailure('SKILL.md changed on disk; refresh skills.'),
      );
    }
    if (!context.isWithin(resolvedDir, resolvedFile)) {
      return const FailureResult(
        ValidationFailure('SKILL.md must stay inside its skill directory.'),
      );
    }
    if (context.basename(resolvedFile) != 'SKILL.md') {
      return const FailureResult(
        ValidationFailure('Only SKILL.md files may be opened.'),
      );
    }
    if (FileSystemEntity.typeSync(resolvedFile, followLinks: false) !=
        FileSystemEntityType.file) {
      return const FailureResult(NotFoundFailure('SKILL.md no longer exists.'));
    }
    return Success(resolvedFile);
  } on FileSystemException {
    return const FailureResult(
      NotFoundFailure('Skill path is missing or inaccessible.'),
    );
  }
}

/// Orders skills case-insensitively by name, then origin (`workspace`,
/// `global`, `plugin`), then plugin name.
List<SkillInfo> sortSkills(Iterable<SkillInfo> skills) {
  final list = skills.toList(growable: false)
    ..sort((a, b) {
      final byLower = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      if (byLower != 0) return byLower;
      final byOrigin = a.origin.index.compareTo(b.origin.index);
      if (byOrigin != 0) return byOrigin;
      final byPlugin = (a.pluginName ?? '').compareTo(b.pluginName ?? '');
      if (byPlugin != 0) return byPlugin;
      return a.name.compareTo(b.name);
    });
  return List<SkillInfo>.unmodifiable(list);
}

/// Deduplicates [skills] preserving `workspace > global` precedence by
/// lowercase name, and deduplicating plugin skills by `(pluginName, name)` or
/// canonical `skillFilePath`.
List<ScannedSkill> deduplicateScannedSkills(
  Iterable<ScannedSkill> skills,
  p.Context context,
) {
  final ordered = skills.toList(growable: false)
    ..sort((a, b) => a.origin.index.compareTo(b.origin.index));
  final seenNames = <String>{};
  final seenPluginKeys = <String>{};
  final seenPaths = <String>{};
  final out = <ScannedSkill>[];

  for (final skill in ordered) {
    final pathKey = skillIdForPath(skill.skillFilePath, context);
    if (!seenPaths.add(pathKey)) continue;
    if (skill.origin == SkillOrigin.plugin) {
      final pluginKey =
          '${(skill.pluginName ?? '').toLowerCase()}::'
          '${skill.name.toLowerCase()}';
      if (!seenPluginKeys.add(pluginKey)) continue;
    } else if (!seenNames.add(skill.name.toLowerCase())) {
      continue;
    }
    out.add(skill);
  }
  return out;
}

ScannedSkill? _readSkillEntry({
  required FileSystemEntity entry,
  required String resolvedRoot,
  required SkillOrigin origin,
  required p.Context context,
  required int maxSkillFileBytes,
}) {
  final baseName = context.basename(entry.path);
  if (baseName.isEmpty ||
      baseName.startsWith('.') ||
      baseName.contains('..') ||
      baseName.contains('\u0000')) {
    return null;
  }

  try {
    final entityType = FileSystemEntity.typeSync(
      entry.path,
      followLinks: false,
    );
    if (entityType != FileSystemEntityType.directory &&
        entityType != FileSystemEntityType.link) {
      return null;
    }

    final resolvedDir = context.normalize(entry.resolveSymbolicLinksSync());
    if (!context.isWithin(resolvedRoot, resolvedDir)) {
      return null;
    }
    if (FileSystemEntity.typeSync(resolvedDir, followLinks: false) !=
        FileSystemEntityType.directory) {
      return null;
    }

    return _readSkillFileInsideDir(
      resolvedDir: resolvedDir,
      origin: origin,
      context: context,
      maxSkillFileBytes: maxSkillFileBytes,
    );
  } on FileSystemException {
    return null;
  }
}

ScannedSkill? _readSkillFileInsideDir({
  required String resolvedDir,
  required SkillOrigin origin,
  required p.Context context,
  required int maxSkillFileBytes,
  String? pluginName,
  bool pluginEnabled = true,
}) {
  try {
    final skillFileCandidate = context.join(resolvedDir, 'SKILL.md');
    final skillFileType = FileSystemEntity.typeSync(
      skillFileCandidate,
      followLinks: false,
    );
    if (skillFileType != FileSystemEntityType.file &&
        skillFileType != FileSystemEntityType.link) {
      return null;
    }

    final resolvedSkillFile = context.normalize(
      File(skillFileCandidate).resolveSymbolicLinksSync(),
    );
    if (!context.isWithin(resolvedDir, resolvedSkillFile)) {
      return null;
    }
    if (context.basename(resolvedSkillFile) != 'SKILL.md') {
      return null;
    }
    final canonicalFile = File(resolvedSkillFile);
    if (FileSystemEntity.typeSync(resolvedSkillFile, followLinks: false) !=
        FileSystemEntityType.file) {
      return null;
    }
    if (canonicalFile.statSync().size > maxSkillFileBytes) {
      return null;
    }

    final parsed = parseSkillMarkdown(canonicalFile.readAsBytesSync());
    if (parsed == null) return null;

    return ScannedSkill(
      name: parsed.name,
      description: parsed.description,
      directoryPath: resolvedDir,
      skillFilePath: resolvedSkillFile,
      origin: origin,
      pluginName: pluginName,
      pluginEnabled: pluginEnabled,
    );
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  }
}
