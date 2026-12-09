import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Parsed page from Codex `app-server` `model/list`.
typedef CodexModelListPage = ({
  List<CatalogModel> models,
  String? defaultModelId,
  String? nextCursor,
});

/// Parses one `model/list` JSON-RPC `result` object into a
/// [CodexModelListPage].
Result<CodexModelListPage> parseCodexModelListPage(
  Map<String, Object?> result,
) {
  final rawData = result['data'];
  if (rawData is! List<Object?>) {
    return const FailureResult(
      NodeExecutionFailure('malformed model/list result'),
    );
  }

  final models = <CatalogModel>[];
  String? defaultModelId;

  for (final entry in rawData) {
    if (entry is! Map<String, Object?>) continue;

    final id = _nonEmptyString(entry['id']) ?? _nonEmptyString(entry['model']);
    if (id == null) continue;

    final label = _nonEmptyString(entry['displayName']) ?? id;
    final levels = _parseEffortLevels(entry['supportedReasoningEfforts']);

    models.add(CatalogModel(id: id, label: label, levels: levels));
    if (defaultModelId == null && entry['isDefault'] == true) {
      defaultModelId = id;
    }
  }

  final nextCursor = _nonEmptyString(result['nextCursor']);
  return Success((
    models: models,
    defaultModelId: defaultModelId,
    nextCursor: nextCursor,
  ));
}

List<EffortLevel> _parseEffortLevels(Object? raw) {
  if (raw is! List<Object?>) return const [];
  final levels = <EffortLevel>[];
  for (final entry in raw) {
    if (entry is! Map<String, Object?>) continue;
    final id = _nonEmptyString(entry['reasoningEffort']);
    if (id == null) continue;
    levels.add(EffortLevel(id: id, label: _effortLabel(id)));
  }
  return levels;
}

String? _nonEmptyString(Object? value) =>
    value is String && value.isNotEmpty ? value : null;

String _effortLabel(String id) => switch (id) {
  'none' => 'None',
  'minimal' => 'Minimal',
  'low' => 'Low',
  'medium' => 'Medium',
  'high' => 'High',
  'xhigh' => 'Extra high',
  'max' => 'Max',
  _ => id,
};
