import 'package:agentic_hive_shared/src/json_fields.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'model_catalog.freezed.dart';
part 'model_catalog.g.dart';

/// A reasoning/effort level offered by a model in a [ModelCatalog].
@freezed
sealed class EffortLevel with _$EffortLevel {
  /// Creates an effort level option.
  const factory({required String id, required String label}) = _EffortLevel;

  /// Decodes an effort level; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$EffortLevelFromJson);
}

/// A model offered by a harness node, with its supported [levels].
@freezed
sealed class CatalogModel with _$CatalogModel {
  /// Creates a catalog model entry.
  const factory({
    required String id,
    required String label,
    @Default(<EffortLevel>[]) List<EffortLevel> levels,
    @Default(true) bool levelsKnown,
  }) = _CatalogModel;

  /// Decodes a catalog model; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$CatalogModelFromJson);
}

/// Models and reasoning/effort levels offered by a harness node type.
@freezed
sealed class ModelCatalog with _$ModelCatalog {
  /// Creates a model catalog.
  const factory({
    required String nodeType,
    required List<CatalogModel> models,
    String? defaultModelId,
  }) = _ModelCatalog;

  const new _();

  /// Decodes a model catalog; throws a [FormatException] on a bad shape.
  factory fromJson(JsonMap json) => parseJson(json, _$ModelCatalogFromJson);

  /// Returns the effort levels for [modelId], or for [defaultModelId] when
  /// [modelId] is null. Returns an empty list if not found.
  List<EffortLevel> levelsFor(String? modelId) {
    final targetId = modelId ?? defaultModelId;
    if (targetId == null) return const [];
    for (final model in models) {
      if (model.id == targetId) return model.levels;
    }
    return const [];
  }

  /// Whether [value] is offered as a model id in this catalog.
  bool offersModel(String value) => models.any((m) => m.id == value);

  /// Whether [value] is offered as an effort level for [modelId] (or
  /// [defaultModelId] when [modelId] is null).
  bool offersEffort(String? modelId, String value) =>
      levelsFor(modelId).any((l) => l.id == value);
}

/// Reason a [ModelCatalogResponse] is unavailable.
enum ModelCatalogUnavailableReason {
  /// The harness has no ACP adapter or the adapter is missing/outdated.
  @JsonValue('adapter_missing')
  adapterMissing,

  /// The harness reported an authentication error during the probe.
  @JsonValue('not_signed_in')
  notSignedIn,

  /// The ACP probe failed for a non-auth reason.
  @JsonValue('probe_failed')
  probeFailed,

  /// The harness returned no model options or zero model values.
  @JsonValue('empty')
  empty,
}

/// Response from reading a harness node's model catalog.
@Freezed(unionKey: 'status')
sealed class ModelCatalogResponse with _$ModelCatalogResponse {
  /// The catalog was successfully read.
  const factory available({
    required ModelCatalog catalog,
    @Default(false) bool stale,
    @Default(false) bool refreshing,
  }) = ModelCatalogAvailable;

  /// A listing is currently in flight for [nodeType] with no saved catalog yet.
  const factory listing({required String nodeType}) = ModelCatalogListing;

  /// No catalog is available for [nodeType] due to [reason].
  const factory unavailable({
    required String nodeType,
    required ModelCatalogUnavailableReason reason,
    String? message,
  }) = ModelCatalogUnavailable;

  /// Decodes a model catalog response; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$ModelCatalogResponseFromJson);
}

/// Response from probing a single model's supported [EffortLevel]s on demand.
@Freezed(unionKey: 'status')
sealed class ModelEffortsResponse with _$ModelEffortsResponse {
  /// The effort levels were successfully read for [modelId].
  const factory available({
    required String nodeType,
    required String modelId,
    @Default(<EffortLevel>[]) List<EffortLevel> levels,
  }) = ModelEffortsAvailable;

  /// Effort levels could not be read for [modelId] due to [reason].
  const factory unavailable({
    required String nodeType,
    required String modelId,
    required ModelCatalogUnavailableReason reason,
    String? message,
  }) = ModelEffortsUnavailable;

  /// Decodes a model efforts response; throws a [FormatException] on a bad
  /// shape.
  factory fromJson(JsonMap json) =>
      parseJson(json, _$ModelEffortsResponseFromJson);
}
