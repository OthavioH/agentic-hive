import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

/// Default upper bound for reading a `SKILL.md` file during discovery.
const int defaultMaxSkillFileBytes = 1024 * 1024;

final RegExp _openFrontmatterPattern = RegExp(r'^---[ \t]*(?:\r?\n|$)');
final RegExp _closeFrontmatterPattern = RegExp(
  r'^---[ \t]*(?:\r?\n|$)',
  multiLine: true,
);
final RegExp _validSkillNamePattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$');

/// A skill found on disk, before a harness's switches are applied.
final class ScannedSkill {
  /// Creates a [ScannedSkill].
  const new({
    required this.name,
    required this.folderName,
    required this.description,
    required this.directoryPath,
    required this.skillFilePath,
    required this.origin,
    this.pluginName,
    this.pluginEnabled = true,
  });

  /// Name from the `SKILL.md` frontmatter.
  final String name;

  /// Name of the entry inside the skills root. It can differ from the last
  /// part of [directoryPath] when the entry is a symlink.
  final String folderName;

  /// Trimmed description from the frontmatter (`''` when absent).
  final String description;

  /// Canonical path of the skill directory.
  final String directoryPath;

  /// Canonical path of `SKILL.md`.
  final String skillFilePath;

  /// Where the skill came from.
  final SkillOrigin origin;

  /// Plugin that ships the skill, if any.
  final String? pluginName;

  /// Whether that plugin is enabled (`true` for other skills).
  final bool pluginEnabled;
}

/// Opaque and stable identifier for the canonical [skillFilePath].
String skillIdForPath(String skillFilePath, p.Context context) =>
    sha256.convert(utf8.encode(context.canonicalize(skillFilePath))).toString();

/// Reads the skills directly inside [skillsRoot].
///
/// A symlinked skill is accepted only when its target stays inside
/// [skillsRoot] or one of [linkTargets]. Hidden, malformed, oversized and
/// unreadable entries are skipped. A skill without a valid frontmatter name is
/// skipped too, unless [allowMissingName] lets its folder name stand in.
List<ScannedSkill> scanSkillsRoot(
  String skillsRoot, {
  required SkillOrigin origin,
  required p.Context context,
  int maxSkillFileBytes = defaultMaxSkillFileBytes,
  Iterable<String> linkTargets = const <String>[],
  bool allowMissingName = false,
  String? pluginName,
  bool pluginEnabled = true,
}) {
  final List<FileSystemEntity> entries;
  try {
    final directory = Directory(skillsRoot);
    if (!directory.existsSync()) return const <ScannedSkill>[];
    entries = directory.listSync(followLinks: false);
  } on FileSystemException {
    return const <ScannedSkill>[];
  }
  entries.sort(
    (a, b) => context.basename(a.path).compareTo(context.basename(b.path)),
  );
  final allowedRoots = <String>[
    for (final root in <String>[skillsRoot, ...linkTargets])
      ?_resolveDirectory(root, context),
  ];
  return <ScannedSkill>[
    for (final entry in entries)
      if (!context.basename(entry.path).startsWith('.'))
        ?_readSkill(
          entry.path,
          allowedRoots: allowedRoots,
          origin: origin,
          context: context,
          maxSkillFileBytes: maxSkillFileBytes,
          allowMissingName: allowMissingName,
          pluginName: pluginName,
          pluginEnabled: pluginEnabled,
        ),
  ];
}

/// Reads the skills a plugin installed at [pluginDirectory] declares: the ones
/// in `skills/`, plus the `skills` paths of the first manifest found among
/// [manifestPaths]. Nothing outside the plugin folder is read.
List<ScannedSkill> scanPluginSkills({
  required String pluginDirectory,
  required List<String> manifestPaths,
  required String pluginName,
  required bool pluginEnabled,
  required p.Context context,
  required int maxSkillFileBytes,
}) {
  final pluginRoot = _resolveDirectory(pluginDirectory, context);
  if (pluginRoot == null) return const <ScannedSkill>[];

  final found = <String, ScannedSkill>{};
  for (final relative in <String>{
    'skills',
    ..._declaredSkillPaths(pluginRoot, manifestPaths, context),
  }) {
    final path = _resolveDirectory(context.join(pluginRoot, relative), context);
    if (path == null || !context.isWithin(pluginRoot, path)) continue;
    final direct = _readSkill(
      path,
      allowedRoots: <String>[pluginRoot],
      origin: SkillOrigin.plugin,
      context: context,
      maxSkillFileBytes: maxSkillFileBytes,
      allowMissingName: true,
      pluginName: pluginName,
      pluginEnabled: pluginEnabled,
    );
    final skills = direct != null
        ? <ScannedSkill>[direct]
        : scanSkillsRoot(
            path,
            origin: SkillOrigin.plugin,
            context: context,
            maxSkillFileBytes: maxSkillFileBytes,
            linkTargets: <String>[pluginRoot],
            allowMissingName: true,
            pluginName: pluginName,
            pluginEnabled: pluginEnabled,
          );
    for (final skill in skills) {
      found.putIfAbsent(skill.skillFilePath, () => skill);
    }
  }
  return found.values.toList();
}

List<String> _declaredSkillPaths(
  String pluginRoot,
  List<String> manifestPaths,
  p.Context context,
) {
  for (final manifestPath in manifestPaths) {
    try {
      final file = File(context.join(pluginRoot, manifestPath));
      if (!file.existsSync()) continue;
      final manifest = jsonDecode(file.readAsStringSync());
      if (manifest is! Map<String, Object?>) return const <String>[];
      return switch (manifest['skills']) {
        final String path => <String>[path],
        final List<Object?> paths => paths.whereType<String>().toList(),
        _ => const <String>[],
      };
    } on FileSystemException {
      return const <String>[];
    } on FormatException {
      return const <String>[];
    }
  }
  return const <String>[];
}

String? _resolveDirectory(String path, p.Context context) {
  try {
    final resolved = context.normalize(
      Directory(path).resolveSymbolicLinksSync(),
    );
    return FileSystemEntity.isDirectorySync(resolved) ? resolved : null;
  } on FileSystemException {
    return null;
  }
}

ScannedSkill? _readSkill(
  String entryPath, {
  required List<String> allowedRoots,
  required SkillOrigin origin,
  required p.Context context,
  required int maxSkillFileBytes,
  required bool allowMissingName,
  required String? pluginName,
  required bool pluginEnabled,
}) {
  try {
    final directory = _resolveDirectory(entryPath, context);
    if (directory == null ||
        !allowedRoots.any((root) => context.isWithin(root, directory))) {
      return null;
    }
    final candidate = File(context.join(directory, 'SKILL.md'));
    if (!candidate.existsSync()) return null;
    final skillFile = context.normalize(candidate.resolveSymbolicLinksSync());
    // The name check keeps a symlink from passing another file off as text.
    if (!context.isWithin(directory, skillFile) ||
        context.basename(skillFile).toLowerCase() != 'skill.md' ||
        File(skillFile).lengthSync() > maxSkillFileBytes) {
      return null;
    }
    final parsed = _parseSkillMarkdown(File(skillFile).readAsBytesSync());
    if (parsed == null) return null;
    final folderName = context.basename(entryPath);
    final name = parsed.name ?? (allowMissingName ? folderName : null);
    if (name == null) return null;
    return ScannedSkill(
      name: name,
      folderName: folderName,
      description: parsed.description,
      directoryPath: directory,
      skillFilePath: skillFile,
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

/// Reads the frontmatter. The name is `null` when absent or not valid.
({String? name, String description})? _parseSkillMarkdown(List<int> bytes) {
  final raw = utf8.decode(bytes);
  final text = raw.startsWith('﻿') ? raw.substring(1) : raw;
  final openMatch = _openFrontmatterPattern.firstMatch(text);
  if (openMatch == null) return null;

  final afterOpen = text.substring(openMatch.end);
  final closeMatch = _closeFrontmatterPattern.firstMatch(afterOpen);
  if (closeMatch == null) return null;

  final yamlDoc = loadYaml(afterOpen.substring(0, closeMatch.start));
  if (yamlDoc is! YamlMap) return null;

  final rawDescription = yamlDoc['description'];
  if (rawDescription != null && rawDescription is! String) return null;
  final rawName = yamlDoc['name'];
  final name = rawName is String ? rawName.trim() : '';
  return (
    name: _isValidSkillName(name) ? name : null,
    description: (rawDescription as String?)?.trim() ?? '',
  );
}

bool _isValidSkillName(String name) =>
    name.isNotEmpty &&
    name.length <= 128 &&
    !name.contains('..') &&
    _validSkillNamePattern.hasMatch(name);
