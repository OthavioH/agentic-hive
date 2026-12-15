import 'dart:convert';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Request identifier sent in the `list_models` control request.
const String claudeListModelsRequestId = 'hive-list-models';

/// Encodes the single JSON line sent on stdin to request Claude Code's models.
String claudeListModelsRequestLine() =>
    '${jsonEncode(<String, Object?>{
      'type': 'control_request',
      'request_id': claudeListModelsRequestId,
      'request': <String, Object?>{'subtype': 'list_models'},
    })}\n';

/// Parses the `control_response` line from `claude -p` stdout into a
/// [ModelCatalog] for [NodeTypeId.claudeCode].
Result<ModelCatalog> parseClaudeModelList(String stdout) {
  final response = _findControlResponse(stdout);
  if (response == null) {
    return const FailureResult(NodeExecutionFailure('no control_response'));
  }
  if (response['subtype'] == 'error') {
    final error = response['error'];
    final detail = error is String && error.isNotEmpty ? error : 'unknown';
    return FailureResult(
      NodeExecutionFailure('error control_response: $detail'),
    );
  }
  final payload = response['response'];
  if (payload is! Map<String, Object?> || payload['models'] is! List<Object?>) {
    return const FailureResult(NodeExecutionFailure('no models'));
  }
  final models = _parseModels(payload['models']! as List<Object?>);
  if (models.isEmpty) {
    return const FailureResult(NodeExecutionFailure('no models'));
  }
  final hasDefault = models.any((m) => m.id == 'default');
  return Success(
    ModelCatalog(
      nodeType: NodeTypeId.claudeCode,
      defaultModelId: hasDefault ? 'default' : null,
      models: models,
    ),
  );
}

Map<String, Object?>? _findControlResponse(String stdout) {
  for (final line in LineSplitter.split(stdout)) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      continue;
    }
    if (decoded is! Map<String, Object?>) continue;
    if (decoded['type'] != 'control_response') continue;
    final response = decoded['response'];
    if (response is! Map<String, Object?>) continue;
    if (response['request_id'] == claudeListModelsRequestId) {
      return response;
    }
  }
  return null;
}

List<CatalogModel> _parseModels(List<Object?> rawModels) {
  final models = <CatalogModel>[];
  for (final entry in rawModels) {
    if (entry is! Map<String, Object?>) continue;
    final value = entry['value'];
    if (value is! String || value.isEmpty) continue;
    final displayName = entry['displayName'];
    final label = displayName is String && displayName.isNotEmpty
        ? displayName
        : value;
    final levels = _parseEffortLevels(entry);
    models.add(CatalogModel(id: value, label: label, levels: levels));
  }
  return models;
}

List<EffortLevel> _parseEffortLevels(Map<String, Object?> entry) {
  if (entry['supportsEffort'] != true) return const <EffortLevel>[];
  final rawLevels = entry['supportedEffortLevels'];
  if (rawLevels is! List<Object?>) return const <EffortLevel>[];
  return <EffortLevel>[
    for (final level in rawLevels)
      if (level is String && level.isNotEmpty)
        EffortLevel(id: level, label: _effortLabel(level)),
  ];
}

String _effortLabel(String id) => switch (id) {
  'low' => 'Low',
  'medium' => 'Medium',
  'high' => 'High',
  'xhigh' => 'Extra high',
  'max' => 'Max',
  _ => id,
};
