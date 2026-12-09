import 'package:agentic_hive_shared/src/harnesses/model_catalog.dart';
import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'model_catalog_changed_payload.freezed.dart';
part 'model_catalog_changed_payload.g.dart';

/// Payload of a `modelCatalog.changed` WebSocket event.
@freezed
sealed class ModelCatalogChangedPayload with _$ModelCatalogChangedPayload {
  /// Creates a model-catalog-changed payload.
  const factory({
    required String nodeType,
    required ModelCatalogResponse response,
  }) = _ModelCatalogChangedPayload;

  /// Decodes a model-catalog-changed payload; throws a [FormatException] on a
  /// bad shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$ModelCatalogChangedPayloadFromJson);
}
