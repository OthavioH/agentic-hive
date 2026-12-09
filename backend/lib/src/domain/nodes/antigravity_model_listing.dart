import 'dart:convert';

import 'package:agentic_hive_shared/agentic_hive_shared.dart';

const List<String> _effortOrder = <String>[
  'minimal',
  'low',
  'medium',
  'high',
  'xhigh',
  'max',
];

final RegExp _whitespacePattern = RegExp(r'\s');
final RegExp _idVariantPattern = RegExp(
  r'^(.+)-(minimal|low|medium|high|xhigh|max)$',
  caseSensitive: false,
);
final RegExp _nameVariantPattern = RegExp(r'^(.*\S) \(([^()]+)\)$');

/// Parses `agy models` stdout; returns `null` when no line is `<id>\t<name>`.
ModelCatalog? parseAgyModels(String stdout, {required String nodeType}) {
  final entries = <String, _ModelEntry>{};

  for (final line in const LineSplitter().convert(stdout)) {
    final tab = line.indexOf('\t');
    if (tab <= 0) continue;

    final id = line.substring(0, tab).trim();
    final name = line.substring(tab + 1).trim();
    if (id.isEmpty || name.isEmpty || _whitespacePattern.hasMatch(id)) {
      continue;
    }

    final idMatch = _idVariantPattern.firstMatch(id);
    final nameMatch = _nameVariantPattern.firstMatch(name);
    if (idMatch != null &&
        nameMatch != null &&
        nameMatch.group(2)!.toLowerCase() == idMatch.group(2)!.toLowerCase()) {
      final baseId = idMatch.group(1)!;
      final baseLabel = nameMatch.group(1)!;
      final levelId = idMatch.group(2)!.toLowerCase();
      final levelLabel = nameMatch.group(2)!;
      final entry = entries.putIfAbsent(
        baseId,
        () => _ModelEntry(label: baseLabel),
      );
      entry.levels.putIfAbsent(
        levelId,
        () => EffortLevel(id: levelId, label: levelLabel),
      );
    } else {
      entries.putIfAbsent(id, () => _ModelEntry(label: name));
    }
  }

  if (entries.isEmpty) return null;

  final models = <CatalogModel>[
    for (final entry in entries.entries)
      CatalogModel(
        id: entry.key,
        label: entry.value.label,
        levels: _sortedLevels(entry.value.levels.values),
      ),
  ];

  return ModelCatalog(nodeType: nodeType, models: models);
}

List<EffortLevel> _sortedLevels(Iterable<EffortLevel> levels) {
  final sorted = levels.toList()
    ..sort(
      (a, b) =>
          _effortOrder.indexOf(a.id).compareTo(_effortOrder.indexOf(b.id)),
    );
  return sorted;
}

final class _ModelEntry {
  new({required this.label});

  final String label;
  final Map<String, EffortLevel> levels = <String, EffortLevel>{};
}
