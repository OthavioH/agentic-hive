import 'dart:convert';

import 'package:agentic_hive_backend/src/data/harnesses/mcp_config_helpers.dart';
import 'package:path/path.dart' as p;

final class _SkillRule {
  new(this.headerLine);

  final int headerLine;
  String? path;
  String? name;
  bool? enabled;
  int? enabledLine;
}

/// Skill rules and plugin switches of a Codex `config.toml`, edited line by
/// line so that comments, order and unknown settings survive.
final class CodexSkillConfig {
  /// Parses [source]. Throws a [FormatException] when the skill rules use the
  /// inline array form, which cannot be extended with tables.
  factory parse(String source, p.Context context) {
    final lines = const LineSplitter().convert(source);
    final rules = <_SkillRule>[];
    final plugins = <String, bool>{};
    var table = const <String>[];
    _SkillRule? rule;

    for (final (index, raw) in lines.indexed) {
      final line = stripTomlComment(raw).trim();
      if (line.isEmpty) continue;
      if (line.startsWith('[')) {
        final isArray = line.startsWith('[[');
        table =
            parseTomlPath(line.replaceAll(RegExp(r'^\[+|\]+$'), '').trim()) ??
            const <String>[];
        rule = isArray && _isPath(table, const <String>['skills', 'config'])
            ? _SkillRule(index)
            : null;
        if (rule != null) rules.add(rule);
        continue;
      }
      final equals = findTomlAssignmentEquals(line);
      if (equals == -1) continue;
      final key = parseTomlPath(line.substring(0, equals).trim());
      if (key == null) continue;
      final value = line.substring(equals + 1).trim();
      final fullKey = <String>[...table, ...key];
      if (rule == null &&
          (_isPath(fullKey, const <String>['skills', 'config']) ||
              _isPath(fullKey, const <String>['skills']))) {
        throw const FormatException(
          'Codex config.toml lists skills in an inline form that cannot be '
          'edited here. Switch skills in that file.',
        );
      }
      if (rule != null && key.length == 1) {
        switch (key.first) {
          case 'path':
            rule.path = parseTomlStringValue(value);
          case 'name':
            rule.name = parseTomlStringValue(value);
          case 'enabled':
            rule
              ..enabled = bool.tryParse(value)
              ..enabledLine = index;
        }
      } else if (fullKey case ['plugins', final plugin, 'enabled']) {
        plugins[plugin] = value == 'true';
      }
    }
    return CodexSkillConfig._(source, lines, rules, plugins, context);
  }

  new _(this._source, this._lines, this._rules, this.plugins, this._context);

  final String _source;
  final List<String> _lines;
  final List<_SkillRule> _rules;
  final p.Context _context;

  /// Whether each configured plugin (`name@marketplace`) is enabled.
  final Map<String, bool> plugins;

  static bool _isPath(List<String> actual, List<String> expected) =>
      actual.length == expected.length &&
      actual.indexed.every((part) => part.$2 == expected[part.$1]);

  /// The last matching rule wins in Codex.
  _SkillRule? _ruleFor(String skillFilePath, String skillName) =>
      _rules.where((rule) {
        final path = rule.path;
        return path == null
            ? rule.name == skillName
            : _context.equals(path, skillFilePath);
      }).lastOrNull;

  /// Whether the skill is on.
  bool isEnabled(String skillFilePath, String skillName) =>
      _ruleFor(skillFilePath, skillName)?.enabled ?? true;

  /// Returns the file with the skill switched, through its own path rule.
  String withSkill(
    String skillFilePath,
    String skillName, {
    required bool enabled,
  }) {
    final lines = List<String>.of(_lines);
    final rule = _ruleFor(skillFilePath, skillName);
    final enabledLine = rule?.enabledLine;
    if (rule == null || rule.path == null) {
      if (lines.isNotEmpty && lines.last.trim().isNotEmpty) lines.add('');
      lines.addAll(<String>[
        '[[skills.config]]',
        'path = ${jsonEncode(skillFilePath)}',
        'enabled = $enabled',
      ]);
    } else if (enabledLine == null) {
      lines.insert(rule.headerLine + 1, 'enabled = $enabled');
    } else {
      lines[enabledLine] = lines[enabledLine].replaceFirst(
        RegExp(r'=\s*\w+'),
        '= $enabled',
      );
    }
    final eol = _source.contains('\r\n') ? '\r\n' : '\n';
    return '${lines.join(eol)}$eol';
  }
}
