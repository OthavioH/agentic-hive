import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/config/platform_paths.dart';
import 'package:agentic_hive_backend/src/domain/skills/skill_discovery_service.dart';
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

/// Reads skills from `<workspace>/.agents/skills` and `<home>/.agents/skills`
/// using [PlatformPaths] for cross-platform home resolution and path rules.
final class LocalAgentsSkillDiscoveryService implements SkillDiscoveryService {
  /// Creates a local `.agents/skills` discovery service.
  const new({
    required this._platformPaths,
    this._maxSkillFileBytes = defaultMaxSkillFileBytes,
  });

  final PlatformPaths _platformPaths;
  final int _maxSkillFileBytes;

  @override
  List<DiscoveredSkill> discover({String? workspaceDirectory}) {
    final context = _platformPaths.context;
    final seen = <String>{};
    final skills = <DiscoveredSkill>[];

    void scanRoot(String rootDir, DiscoveredSkillOrigin origin) {
      final skillsRoot = context.join(rootDir, '.agents', 'skills');
      for (final skill in _discoverInSkillsRoot(skillsRoot, origin, context)) {
        if (seen.add(skill.name.toLowerCase())) {
          skills.add(skill);
        }
      }
    }

    final workspace = workspaceDirectory?.trim();
    if (workspace != null && workspace.isNotEmpty) {
      scanRoot(workspace, DiscoveredSkillOrigin.workspace);
    }

    final home = _resolveHomeDir();
    if (home != null && home.isNotEmpty) {
      scanRoot(home, DiscoveredSkillOrigin.global);
    }

    skills.sort((a, b) {
      final byLower = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return byLower != 0 ? byLower : a.name.compareTo(b.name);
    });
    return List<DiscoveredSkill>.unmodifiable(skills);
  }

  String? _resolveHomeDir() {
    try {
      return _platformPaths.homeDir();
    } on Object {
      return null;
    }
  }

  List<DiscoveredSkill> _discoverInSkillsRoot(
    String skillsRoot,
    DiscoveredSkillOrigin origin,
    p.Context context,
  ) {
    final String resolvedRoot;
    final List<FileSystemEntity> entries;
    try {
      final rootDir = Directory(skillsRoot);
      if (!rootDir.existsSync()) return const <DiscoveredSkill>[];
      resolvedRoot = context.normalize(rootDir.resolveSymbolicLinksSync());
      entries = rootDir.listSync(followLinks: false);
    } on FileSystemException {
      return const <DiscoveredSkill>[];
    }

    entries.sort(
      (a, b) => context.basename(a.path).compareTo(context.basename(b.path)),
    );

    final found = <DiscoveredSkill>[];
    for (final entry in entries) {
      final skill = _readSkillEntry(
        entry: entry,
        resolvedRoot: resolvedRoot,
        origin: origin,
        context: context,
      );
      if (skill != null) found.add(skill);
    }
    return found;
  }

  DiscoveredSkill? _readSkillEntry({
    required FileSystemEntity entry,
    required String resolvedRoot,
    required DiscoveredSkillOrigin origin,
    required p.Context context,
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

      final skillFileCandidate = context.join(resolvedDir, 'SKILL.md');
      final skillFileType = FileSystemEntity.typeSync(
        skillFileCandidate,
        followLinks: false,
      );
      if (skillFileType != FileSystemEntityType.file &&
          skillFileType != FileSystemEntityType.link) {
        return null;
      }

      final skillFile = File(skillFileCandidate);
      final resolvedSkillFile = context.normalize(
        skillFile.resolveSymbolicLinksSync(),
      );
      if (!context.isWithin(resolvedDir, resolvedSkillFile)) {
        return null;
      }
      final canonicalFile = File(resolvedSkillFile);
      if (FileSystemEntity.typeSync(resolvedSkillFile, followLinks: false) !=
          FileSystemEntityType.file) {
        return null;
      }
      if (canonicalFile.statSync().size > _maxSkillFileBytes) {
        return null;
      }

      final parsed = _parseSkillMarkdown(canonicalFile.readAsBytesSync());
      if (parsed == null) return null;

      return DiscoveredSkill(
        name: parsed.name,
        description: parsed.description,
        directoryPath: resolvedDir,
        skillFilePath: resolvedSkillFile,
        origin: origin,
      );
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }
}

({String name, String description})? _parseSkillMarkdown(List<int> bytes) {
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
