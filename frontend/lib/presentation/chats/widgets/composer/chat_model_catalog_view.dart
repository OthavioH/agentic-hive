import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/workflows/controllers/model_catalog_controller.dart';
import 'package:agentic_hive_frontend/presentation/workflows/widgets/node_config_forms/model_effort_picker.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The model catalog of a harness, as the composer settings show it.
final class ChatModelCatalogView {
  const new _({
    required this.nodeType,
    required this.harnessName,
    required this.catalog,
    required this.isLoading,
    required this.updating,
    required this.refreshFailure,
    required this.unavailableReason,
  });

  /// Watches the catalog of [harness].
  factory watch(WidgetRef ref, AppLocalizations l10n, HarnessId harness) {
    final nodeType = 'harness.${harness.wireName}';
    final catalogAsync = ref.watch(modelCatalogControllerProvider(nodeType));
    final state = catalogAsync.value;
    final response = state?.response;
    final catalog = state?.catalog;
    final hasCatalogModels = catalog != null && catalog.models.isNotEmpty;
    final refreshFailure = state?.refreshFailure;
    final harnessName = harness.displayName;
    final String unavailableReason;
    if (hasCatalogModels && refreshFailure != null) {
      unavailableReason = modelCatalogUnavailableCopy(
        l10n,
        harnessName,
        refreshFailure,
      );
    } else if (response == null) {
      unavailableReason = l10n.modelEffortProbeFailed(harnessName);
    } else {
      unavailableReason = modelCatalogUnavailableCopy(
        l10n,
        harnessName,
        response,
      );
    }

    return ChatModelCatalogView._(
      nodeType: nodeType,
      harnessName: harnessName,
      catalog: hasCatalogModels ? catalog : null,
      isLoading:
          (catalogAsync.isLoading && state == null) ||
          response is ModelCatalogListing,
      updating: hasCatalogModels && (catalogAsync.isLoading || state!.updating),
      refreshFailure: refreshFailure,
      unavailableReason: unavailableReason,
    );
  }

  /// Node type of the harness, which keys its catalog.
  final String nodeType;

  /// Display name of the harness.
  final String harnessName;

  /// The catalog, or null while it offers no models.
  final ModelCatalog? catalog;

  /// Whether the first catalog is still loading.
  final bool isLoading;

  /// Whether a shown catalog is being refreshed.
  final bool updating;

  /// Why the last refresh of a shown catalog failed, if it did.
  final ModelCatalogUnavailable? refreshFailure;

  /// Localized reason why the catalog is unavailable or out of date.
  final String unavailableReason;

  /// Display label of [model], or null when none is chosen.
  String? modelLabel(String? model) {
    for (final m in catalog?.models ?? const <CatalogModel>[]) {
      if (m.id == model) return m.label;
    }
    return model;
  }

  /// Display label of [effort] for [model], or null when none is chosen.
  String? effortLabel(String? model, String? effort) {
    for (final level in catalog?.levelsFor(model) ?? const <EffortLevel>[]) {
      if (level.id == effort) return level.label;
    }
    return effort;
  }

  /// Reads the catalog again from the harness.
  Future<void> refresh(WidgetRef ref) =>
      ref.read(modelCatalogControllerProvider(nodeType).notifier).refresh();
}
