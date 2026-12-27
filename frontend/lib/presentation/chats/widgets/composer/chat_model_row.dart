import 'dart:async';

import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/announce_chat_setting.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_model_catalog_view.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Builds the model row of the composer settings.
Widget chatModelRow(
  BuildContext context,
  WidgetRef ref, {
  required ChatModelCatalogView catalogView,
  required String? model,
  required String? effort,
  required bool locked,
  required void Function(String? model, String? effort) onChanged,
}) {
  final l10n = AppLocalizations.of(context)!;
  final lockedReason = locked ? l10n.chatSelectorLockedReason : null;
  final catalog = catalogView.catalog;
  final modelOffered = model == null || (catalog?.offersModel(model) ?? false);

  return HiveMenuSubmenu<String?>(
    label: l10n.chatModelLabel,
    value: catalogView.modelLabel(model) ?? l10n.chatHarnessDefault,
    searchHint: l10n.chatSearchModels,
    emptyLabel: l10n.chatNoModelsMatch,
    disabledReason: lockedReason,
    loading: !locked && catalogView.isLoading,
    loadingLabel: locked ? null : l10n.chatLoadingModels,
    updatingLabel: !locked && catalogView.updating
        ? l10n.modelCatalogUpdating
        : null,
    errorText:
        locked ||
            catalogView.isLoading ||
            (catalog != null && catalogView.refreshFailure == null)
        ? null
        : catalogView.unavailableReason,
    retryLabel: l10n.chatRetry,
    onRetry:
        locked ||
            catalogView.isLoading ||
            (catalog != null && catalogView.refreshFailure == null)
        ? null
        : () => unawaited(catalogView.refresh(ref)),
    selected: model,
    closeOnActivate: false,
    options: catalog == null
        ? const <HiveSelectOption<String?>>[]
        : <HiveSelectOption<String?>>[
            HiveSelectOption<String?>(
              value: null,
              label: l10n.chatHarnessDefault,
            ),
            for (final m in catalog.models)
              HiveSelectOption<String?>(value: m.id, label: m.label),
            if (!modelOffered)
              HiveSelectOption<String?>(
                value: model,
                label: l10n.chatNotOffered(model),
                icon: HiveIcons.alert,
              ),
          ],
    onSelected: locked || catalog == null
        ? null
        : (newModel) {
            final nextEffort =
                effort != null && catalog.offersEffort(newModel, effort)
                ? effort
                : null;
            final label = newModel == null
                ? l10n.chatHarnessDefault
                : catalog.models
                      .firstWhere(
                        (m) => m.id == newModel,
                        orElse: () =>
                            CatalogModel(id: newModel, label: newModel),
                      )
                      .label;
            announceChatSetting(context, l10n, l10n.chatModelLabel, label);
            onChanged(newModel, nextEffort);
          },
    onFreeText: locked || catalogView.isLoading || catalog != null
        ? null
        : (value) {
            announceChatSetting(context, l10n, l10n.chatModelLabel, value);
            onChanged(value, effort);
          },
    freeTextLabel: locked || catalogView.isLoading || catalog != null
        ? null
        : l10n.chatUseValue,
  );
}
