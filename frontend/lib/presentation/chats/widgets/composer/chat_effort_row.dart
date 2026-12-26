import 'dart:async';

import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/announce_chat_setting.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_model_catalog_view.dart';
import 'package:agentic_hive_frontend/presentation/workflows/controllers/model_catalog_controller.dart';
import 'package:agentic_hive_frontend/presentation/workflows/widgets/node_config_forms/model_effort_picker.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Builds the effort row of the composer settings.
///
/// Not a widget: the menu builds its rows only while open, and the efforts
/// must load before that.
Widget chatEffortRow(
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
  final effortLabel = catalogView.effortLabel(model, effort);
  if (locked) {
    return HiveMenuItem(
      label: l10n.chatEffortLabel,
      value: effortLabel ?? l10n.chatEffortDefault,
      disabledReason: lockedReason,
    );
  }

  if (!NodeTypeChange.supportedFields(catalogView.nodeType)
      .contains('effort')) {
    return HiveMenuItem(
      label: l10n.chatEffortLabel,
      value: l10n.chatEffortDefault,
      disabledReason: l10n.chatEffortNotSupported,
    );
  }

  if (catalogView.isLoading) {
    return HiveMenuSubmenu<String?>(
      label: l10n.chatEffortLabel,
      loading: true,
      loadingLabel: l10n.chatLoadingModels,
    );
  }

  if (catalog == null) {
    return HiveMenuSubmenu<String?>(
      label: l10n.chatEffortLabel,
      value: effort ?? l10n.chatEffortDefault,
      errorText: catalogView.unavailableReason,
      retryLabel: l10n.chatRetry,
      onRetry: () => unawaited(catalogView.refresh(ref)),
      searchHint: l10n.chatTypeEffort,
      freeTextLabel: l10n.chatUseValue,
      onFreeText: (value) {
        announceChatSetting(context, l10n, l10n.chatEffortLabel, value);
        onChanged(model, value);
      },
    );
  }

  final targetId = model ?? catalog.defaultModelId;
  CatalogModel? targetModel;
  for (final m in catalog.models) {
    if (m.id == targetId) {
      targetModel = m;
      break;
    }
  }
  if (targetModel != null && !targetModel.levelsKnown) {
    final effortsAsync = ref.watch(
      modelEffortsProvider(catalogView.nodeType, targetModel.id),
    );
    final effortsResp = effortsAsync.value;
    if (effortsAsync.isLoading ||
        effortsResp == null ||
        effortsResp is ModelEffortsAvailable) {
      return HiveMenuSubmenu<String?>(
        label: l10n.chatEffortLabel,
        loading: true,
        loadingLabel: l10n.chatLoadingModels,
      );
    }
    if (effortsResp case ModelEffortsUnavailable(
      :final reason,
      :final message,
    )) {
      final copy = modelCatalogUnavailableCopy(
        l10n,
        catalogView.harnessName,
        ModelCatalogResponse.unavailable(
          nodeType: catalogView.nodeType,
          reason: reason,
          message: message,
        ),
      );
      return HiveMenuSubmenu<String?>(
        label: l10n.chatEffortLabel,
        value: effort ?? l10n.chatEffortDefault,
        errorText: copy,
        retryLabel: l10n.chatRetry,
        onRetry: () => ref.invalidate(
          modelEffortsProvider(catalogView.nodeType, targetModel!.id),
        ),
        searchHint: l10n.chatTypeEffort,
        freeTextLabel: l10n.chatUseValue,
        onFreeText: (value) {
          announceChatSetting(context, l10n, l10n.chatEffortLabel, value);
          onChanged(model, value);
        },
      );
    }
  }

  final levels = catalog.levelsFor(model);
  final effortOffered = effort == null || catalog.offersEffort(model, effort);
  if (levels.isEmpty && effort == null) {
    return HiveMenuItem(
      label: l10n.chatEffortLabel,
      value: l10n.chatEffortDefault,
      disabledReason: l10n.chatEffortNotSupported,
    );
  }

  return HiveMenuSubmenu<String?>(
    label: l10n.chatEffortLabel,
    value: effortLabel ?? l10n.chatEffortDefault,
    selected: effort,
    options: <HiveSelectOption<String?>>[
      HiveSelectOption<String?>(value: null, label: l10n.chatEffortDefault),
      for (final level in levels)
        HiveSelectOption<String?>(value: level.id, label: level.label),
      if (!effortOffered)
        HiveSelectOption<String?>(
          value: effort,
          label: l10n.chatNotOffered(effort),
          icon: HiveIcons.alert,
        ),
    ],
    onSelected: (nextEffort) {
      final label = nextEffort == null
          ? l10n.chatEffortDefault
          : levels
                .firstWhere(
                  (l) => l.id == nextEffort,
                  orElse: () => EffortLevel(id: nextEffort, label: nextEffort),
                )
                .label;
      announceChatSetting(context, l10n, l10n.chatEffortLabel, label);
      onChanged(model, nextEffort);
    },
  );
}
