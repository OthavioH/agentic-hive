import 'dart:convert';

import 'package:agentic_hive_backend/src/data/harnesses/mcp_config_helpers.dart';
import 'package:path/path.dart' as p;

/// One `[[skills.config]]` override rule parsed from Codex `config.toml`.
typedef TomlSkillConfigRule = ({String? path, String? name, bool enabled});

/// Parsed skill and plugin configuration from Codex `config.toml`.
typedef ParsedTomlSkillConfig = ({
  List<TomlSkillConfigRule> rules,
  Map<String, bool> pluginsEnabled,
});

/// Parses `[[skills.config]]` entries and `[plugins."<id>"]` `enabled` flags
/// from Codex `config.toml`.
ParsedTomlSkillConfig parseTomlSkillConfig(String source) {
  final lines = const LineSplitter().convert(source);
  final rules = <TomlSkillConfigRule>[];
  final pluginsEnabled = <String, bool>{};

  var inSkillRule = false;
  String? rulePath;
  String? ruleName;
  bool? ruleEnabled;
  String? currentPluginId;

  void flushRule() {
    if (inSkillRule &&
        ruleEnabled != null &&
        (rulePath != null || ruleName != null)) {
      rules.add((path: rulePath, name: ruleName, enabled: ruleEnabled!));
    }
    inSkillRule = false;
    rulePath = null;
    ruleName = null;
    ruleEnabled = null;
  }

  for (final rawLine in lines) {
    final trimmed = stripTomlComment(rawLine).trim();
    if (trimmed.isEmpty) continue;

    if (trimmed.startsWith('[[') && trimmed.endsWith(']]')) {
      flushRule();
      currentPluginId = null;
      final header = trimmed.substring(2, trimmed.length - 2).trim();
      final parts = parseTomlPath(header);
      if (parts != null &&
          parts.length == 2 &&
          parts[0] == 'skills' &&
          parts[1] == 'config') {
        inSkillRule = true;
      }
      continue;
    }

    if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
      flushRule();
      currentPluginId = null;
      final header = trimmed.substring(1, trimmed.length - 1).trim();
      final parts = parseTomlPath(header);
      if (parts != null && parts.length == 2 && parts[0] == 'plugins') {
        currentPluginId = parts[1];
      }
      continue;
    }

    final eqIndex = findTomlAssignmentEquals(trimmed);
    if (eqIndex == -1) continue;
    final keyParts = parseTomlPath(trimmed.substring(0, eqIndex).trim());
    final valuePart = trimmed.substring(eqIndex + 1).trim();
    if (keyParts == null || keyParts.length != 1) continue;
    final key = keyParts.first;

    if (inSkillRule) {
      switch (key) {
        case 'path':
          rulePath = parseTomlStringValue(valuePart);
        case 'name':
          ruleName = parseTomlStringValue(valuePart);
        case 'enabled':
          if (valuePart == 'true') ruleEnabled = true;
          if (valuePart == 'false') ruleEnabled = false;
      }
    } else if (currentPluginId != null && key == 'enabled') {
      if (valuePart == 'true') pluginsEnabled[currentPluginId] = true;
      if (valuePart == 'false') pluginsEnabled[currentPluginId] = false;
    }
  }

  flushRule();
  return (rules: rules, pluginsEnabled: pluginsEnabled);
}

/// Evaluates whether a skill at [skillFilePath] with [skillName] is enabled
/// under [rules] (last matching rule wins, matching Codex CLI semantics).
bool evaluateCodexSkillEnabled({
  required List<TomlSkillConfigRule> rules,
  required String skillFilePath,
  required String skillName,
  required p.Context pathContext,
}) {
  final targetPath = _normalizeMatchPath(skillFilePath, pathContext);
  var enabled = true;
  for (final rule in rules) {
    if (rule.path != null &&
        _normalizeMatchPath(rule.path!, pathContext) == targetPath) {
      enabled = rule.enabled;
    } else if (rule.path == null && rule.name == skillName) {
      enabled = rule.enabled;
    }
  }
  return enabled;
}

/// Sets `enabled = true|false` for [skillFilePath] in Codex `config.toml`.
///
/// If the last matching `[[skills.config]]` rule is already a path rule for
/// [skillFilePath], updates its `enabled` line in place. Otherwise appends a
/// new path-scoped `[[skills.config]]` entry so the last rule wins cleanly
/// without disturbing unrelated `name` rules, comments, or ordering.
String setTomlSkillEnabled(
  String source, {
  required String skillFilePath,
  required bool enabled,
  required p.Context pathContext,
}) {
  final eol = source.contains('\r\n') ? '\r\n' : '\n';
  final lines = source.isEmpty
      ? <String>[]
      : const LineSplitter().convert(source);
  final targetMatch = _normalizeMatchPath(skillFilePath, pathContext);

  var lastMatchingBlockPathLine = -1;
  var lastMatchingBlockEnabledLine = -1;
  var lastMatchingBlockEnd = -1;
  var lastMatchWasNameOnly = false;

  var inSkillRule = false;
  var blockPathMatches = false;
  var blockEnabledLine = -1;
  var blockStart = -1;
  var hasPath = false;
  var hasName = false;

  void finishBlock(int endIndex) {
    if (!inSkillRule) return;
    if (blockPathMatches && !hasName) {
      lastMatchingBlockPathLine = blockStart;
      lastMatchingBlockEnabledLine = blockEnabledLine;
      lastMatchingBlockEnd = endIndex;
      lastMatchWasNameOnly = false;
    } else if (!hasPath && hasName) {
      lastMatchWasNameOnly = true;
    }
    inSkillRule = false;
    blockPathMatches = false;
    blockEnabledLine = -1;
    hasPath = false;
    hasName = false;
  }

  for (var i = 0; i < lines.length; i++) {
    final trimmed = stripTomlComment(lines[i]).trim();
    if (trimmed.isEmpty) continue;

    if (trimmed.startsWith('[[')) {
      finishBlock(i);
      if (trimmed.endsWith(']]')) {
        final header = trimmed.substring(2, trimmed.length - 2).trim();
        final parts = parseTomlPath(header);
        if (parts != null &&
            parts.length == 2 &&
            parts[0] == 'skills' &&
            parts[1] == 'config') {
          inSkillRule = true;
          blockStart = i;
        }
      }
      continue;
    }
    if (trimmed.startsWith('[')) {
      finishBlock(i);
      continue;
    }
    if (!inSkillRule) continue;

    final eqIndex = findTomlAssignmentEquals(trimmed);
    if (eqIndex == -1) continue;
    final keyParts = parseTomlPath(trimmed.substring(0, eqIndex).trim());
    final valuePart = trimmed.substring(eqIndex + 1).trim();
    if (keyParts == null || keyParts.length != 1) continue;
    switch (keyParts.first) {
      case 'path':
        hasPath = true;
        final parsed = parseTomlStringValue(valuePart);
        if (parsed != null &&
            _normalizeMatchPath(parsed, pathContext) == targetMatch) {
          blockPathMatches = true;
        }
      case 'name':
        hasName = true;
      case 'enabled':
        blockEnabledLine = i;
    }
  }
  finishBlock(lines.length);

  final targetLine = 'enabled = $enabled';
  if (lastMatchingBlockPathLine != -1 && !lastMatchWasNameOnly) {
    if (lastMatchingBlockEnabledLine != -1) {
      lines[lastMatchingBlockEnabledLine] = targetLine;
    } else {
      lines.insert(lastMatchingBlockEnd, targetLine);
    }
    return '${lines.join(eol)}$eol';
  }

  final encodedPath = jsonEncode(
    pathContext.style == p.Style.windows
        ? pathContext.normalize(skillFilePath).replaceAll(r'\', '/')
        : pathContext.normalize(skillFilePath),
  );
  final block = <String>[
    '[[skills.config]]',
    'path = $encodedPath',
    targetLine,
  ];
  if (lines.isEmpty) {
    return '${block.join(eol)}$eol';
  }
  if (lines.last.trim().isNotEmpty) {
    lines.add('');
  }
  lines.addAll(block);
  return '${lines.join(eol)}$eol';
}

String _normalizeMatchPath(String rawPath, p.Context pathContext) {
  var normalized = pathContext.normalize(rawPath.trim());
  if (pathContext.style == p.Style.windows) {
    normalized = normalized.replaceAll(r'\', '/').toLowerCase();
  }
  return normalized;
}
