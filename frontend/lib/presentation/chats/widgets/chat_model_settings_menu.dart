import 'dart:async';

import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_options_provider.dart';
import 'package:agentic_hive_frontend/presentation/harnesses/utils/harness_logo.dart';
import 'package:agentic_hive_frontend/presentation/workflows/controllers/model_catalog_controller.dart';
import 'package:agentic_hive_frontend/presentation/workflows/widgets/node_config_forms/model_effort_picker.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Joins non-empty [harness], [model], and [effort] segments with `' · '`.
String chatModelSummary({
  required String harness,
  String? model,
  String? effort,
}) {
  return <String>[
    harness,
    if (model != null && model.isNotEmpty) model,
    if (effort != null && effort.isNotEmpty) effort,
  ].join(' · ');
}

/// Composer toolbar chip and popover menu for Harness, Model, Effort, Agent,
/// and Full permissions.
class ChatModelSettingsMenu extends ConsumerWidget {
  /// Creates a [ChatModelSettingsMenu].
  const new({
    required this.workspaceId,
    required this.harnessId,
    required this.model,
    required this.effort,
    required this.agentId,
    required this.fullPermissions,
    required this.locked,
    required this.onHarnessChanged,
    required this.onModelEffortChanged,
    required this.onAgentChanged,
    required this.onFullPermissionsChanged,
    this.enabled = true,
    super.key,
  });

  /// Workspace id used to scope agents, or `null` for global scope.
  final String? workspaceId;

  /// Selected harness id.
  final HarnessId? harnessId;

  /// Selected model id, or `null` for harness default.
  final String? model;

  /// Selected effort level id, or `null` for harness default.
  final String? effort;

  /// Selected agent id, or `null` for no agent.
  final String? agentId;

  /// Whether full permissions are enabled.
  final bool fullPermissions;

  /// Whether a turn is running or a send is in flight.
  final bool locked;

  /// Whether the chip can be opened.
  final bool enabled;

  /// Called when the user selects a harness.
  final ValueChanged<HarnessId?> onHarnessChanged;

  /// Called when the user updates model or effort.
  final void Function(String? model, String? effort) onModelEffortChanged;

  /// Called when the user selects an agent.
  final ValueChanged<String?> onAgentChanged;

  /// Called when the user toggles full permissions.
  final ValueChanged<bool> onFullPermissionsChanged;

  void _announce(
    BuildContext context,
    AppLocalizations l10n,
    String setting,
    String value,
  ) {
    unawaited(
      SemanticsService.sendAnnouncement(
        View.of(context),
        l10n.chatSettingChanged(setting, value),
        Directionality.of(context),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final options = ref
        .watch(chatOptionsProvider(workspaceId: workspaceId))
        .asData
        ?.value;
    final availableHarnesses =
        options?.availableHarnesses ?? const <HarnessInfo>[];
    final agents = options?.agents ?? const <AgentSummary>[];

    final harnessOptions = <HarnessInfo>[
      ...availableHarnesses,
      if (harnessId != null &&
          !availableHarnesses.any((h) => h.id == harnessId))
        HarnessInfo(
          id: harnessId!,
          displayName: harnessId!.displayName,
          status: HarnessStatus.ready,
          checkedAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        ),
    ];

    final effectiveHarness = harnessId ?? HarnessId.claudeCode;
    final nodeType = 'harness.${effectiveHarness.wireName}';
    final catalogAsync = ref.watch(modelCatalogControllerProvider(nodeType));
    final state = catalogAsync.value;
    final response = state?.response;
    final isLoadingCatalog =
        (catalogAsync.isLoading && state == null) ||
        response is ModelCatalogListing;
    final catalog = state?.catalog;

    String? modelDisplayLabel;
    if (model != null) {
      modelDisplayLabel = model;
      if (catalog != null) {
        for (final m in catalog.models) {
          if (m.id == model) {
            modelDisplayLabel = m.label;
            break;
          }
        }
      }
    }

    String? effortDisplayLabel;
    if (effort != null) {
      effortDisplayLabel = effort;
      if (catalog != null) {
        for (final level in catalog.levelsFor(model)) {
          if (level.id == effort) {
            effortDisplayLabel = level.label;
            break;
          }
        }
      }
    }

    String? agentDisplayName;
    if (agentId != null) {
      for (final a in agents) {
        if (a.id == agentId) {
          agentDisplayName = a.name;
          break;
        }
      }
    }

    final hasCatalogModels = catalog != null && catalog.models.isNotEmpty;
    final updating =
        hasCatalogModels && (catalogAsync.isLoading || state!.updating);
    final refreshFailure = state?.refreshFailure;
    final lockedReason = locked ? l10n.chatSelectorLockedReason : null;
    final harnessName = effectiveHarness.displayName;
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

    final modelOffered =
        model == null || (catalog?.offersModel(model!) ?? false);

    final summaryLabel = chatModelSummary(
      harness: harnessId?.displayName ?? l10n.chatHarnessDefault,
      model: modelDisplayLabel,
      effort: effortDisplayLabel,
    );

    return HiveMenuPanel(
      builder: (context, open, toggle, focusNode) => HiveToolChip(
        key: const Key('chat_model_chip'),
        icon: harnessId == null ? HiveIcons.model : harnessLogo(harnessId!),
        label: summaryLabel,
        semanticLabel: l10n.chatModelSettings,
        open: open,
        focusNode: focusNode,
        onPressed: enabled ? toggle : null,
      ),
      children: <Widget>[
        HiveMenuSectionHeader(l10n.chatModelSection),
        HiveMenuSubmenu<HarnessId>(
          label: l10n.chatHarnessLabel,
          icon: harnessId == null ? null : harnessLogo(harnessId!),
          value: harnessId?.displayName,
          selected: harnessId,
          disabledReason: lockedReason,
          options: <HiveSelectOption<HarnessId>>[
            for (final h in harnessOptions)
              HiveSelectOption<HarnessId>(
                value: h.id,
                label: h.displayName,
                icon: harnessLogo(h.id),
              ),
          ],
          onSelected: locked
              ? null
              : (selected) {
                  _announce(
                    context,
                    l10n,
                    l10n.chatHarnessLabel,
                    selected.displayName,
                  );
                  onHarnessChanged(selected);
                },
        ),
        HiveMenuSubmenu<String?>(
          label: l10n.chatModelLabel,
          value: modelDisplayLabel ?? l10n.chatHarnessDefault,
          searchHint: l10n.chatSearchModels,
          emptyLabel: l10n.chatNoModelsMatch,
          disabledReason: lockedReason,
          loading: !locked && isLoadingCatalog,
          loadingLabel: locked ? null : l10n.chatLoadingModels,
          updatingLabel: !locked && updating ? l10n.modelCatalogUpdating : null,
          errorText:
              locked ||
                  isLoadingCatalog ||
                  (hasCatalogModels && refreshFailure == null)
              ? null
              : unavailableReason,
          retryLabel: l10n.chatRetry,
          onRetry:
              locked ||
                  isLoadingCatalog ||
                  (hasCatalogModels && refreshFailure == null)
              ? null
              : () => unawaited(
                  ref
                      .read(modelCatalogControllerProvider(nodeType).notifier)
                      .refresh(),
                ),
          selected: model,
          options: !hasCatalogModels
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
                      label: l10n.chatNotOffered(model!),
                      icon: HiveIcons.alert,
                    ),
                ],
          onSelected: locked || !hasCatalogModels
              ? null
              : (newModel) {
                  final nextEffort =
                      effort != null && catalog.offersEffort(newModel, effort!)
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
                  _announce(context, l10n, l10n.chatModelLabel, label);
                  onModelEffortChanged(newModel, nextEffort);
                },
          onFreeText: locked || isLoadingCatalog || hasCatalogModels
              ? null
              : (value) {
                  _announce(context, l10n, l10n.chatModelLabel, value);
                  onModelEffortChanged(value, effort);
                },
          freeTextLabel: locked || isLoadingCatalog || hasCatalogModels
              ? null
              : l10n.chatUseValue,
        ),
        if (harnessId != null)
          _effortRow(
            context: context,
            ref: ref,
            l10n: l10n,
            harnessName: harnessName,
            nodeType: nodeType,
            isLoadingCatalog: isLoadingCatalog,
            catalog: hasCatalogModels ? catalog : null,
            unavailableReason: unavailableReason,
            effortDisplayLabel: effortDisplayLabel,
            lockedReason: lockedReason,
          ),
        HiveMenuSubmenu<String?>(
          label: l10n.chatAgentLabel,
          value: agentDisplayName ?? l10n.chatNoAgent,
          selected: agentId,
          disabledReason: lockedReason,
          options: <HiveSelectOption<String?>>[
            HiveSelectOption<String?>(value: null, label: l10n.chatNoAgent),
            for (final a in agents)
              HiveSelectOption<String?>(value: a.id, label: a.name),
          ],
          onSelected: locked
              ? null
              : (selected) {
                  final name = selected == null
                      ? l10n.chatNoAgent
                      : agents
                            .firstWhere(
                              (a) => a.id == selected,
                              orElse: () => AgentSummary(
                                id: selected,
                                name: selected,
                                contentHash: '',
                                updatedAt: DateTime.fromMillisecondsSinceEpoch(
                                  0,
                                  isUtc: true,
                                ),
                              ),
                            )
                            .name;
                  _announce(context, l10n, l10n.chatAgentLabel, name);
                  onAgentChanged(selected);
                },
        ),
        const HiveMenuDivider(),
        HiveMenuSwitchRow(
          label: l10n.chatFullPermissions,
          value: fullPermissions,
          disabledReason: lockedReason,
          onChanged: locked
              ? null
              : (value) {
                  _announce(
                    context,
                    l10n,
                    l10n.chatFullPermissions,
                    value.toString(),
                  );
                  onFullPermissionsChanged(value);
                },
        ),
      ],
    );
  }

  Widget _effortRow({
    required BuildContext context,
    required WidgetRef ref,
    required AppLocalizations l10n,
    required String harnessName,
    required String nodeType,
    required bool isLoadingCatalog,
    required ModelCatalog? catalog,
    required String unavailableReason,
    required String? effortDisplayLabel,
    required String? lockedReason,
  }) {
    if (locked) {
      return HiveMenuItem(
        label: l10n.chatEffortLabel,
        value: effortDisplayLabel ?? l10n.chatEffortDefault,
        disabledReason: lockedReason,
      );
    }

    if (!NodeTypeChange.supportedFields(nodeType).contains('effort')) {
      return HiveMenuItem(
        label: l10n.chatEffortLabel,
        value: l10n.chatEffortDefault,
        disabledReason: l10n.chatEffortNotSupported,
      );
    }

    if (isLoadingCatalog) {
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
        errorText: unavailableReason,
        retryLabel: l10n.chatRetry,
        onRetry: () => unawaited(
          ref.read(modelCatalogControllerProvider(nodeType).notifier).refresh(),
        ),
        searchHint: l10n.chatTypeEffort,
        freeTextLabel: l10n.chatUseValue,
        onFreeText: (value) {
          _announce(context, l10n, l10n.chatEffortLabel, value);
          onModelEffortChanged(model, value);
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
        modelEffortsProvider(nodeType, targetModel.id),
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
          harnessName,
          ModelCatalogResponse.unavailable(
            nodeType: nodeType,
            reason: reason,
            message: message,
          ),
        );
        return HiveMenuSubmenu<String?>(
          label: l10n.chatEffortLabel,
          value: effort ?? l10n.chatEffortDefault,
          errorText: copy,
          retryLabel: l10n.chatRetry,
          onRetry: () =>
              ref.invalidate(modelEffortsProvider(nodeType, targetModel!.id)),
          searchHint: l10n.chatTypeEffort,
          freeTextLabel: l10n.chatUseValue,
          onFreeText: (value) {
            _announce(context, l10n, l10n.chatEffortLabel, value);
            onModelEffortChanged(model, value);
          },
        );
      }
    }

    final levels = catalog.levelsFor(model);
    final effortOffered =
        effort == null || catalog.offersEffort(model, effort!);
    if (levels.isEmpty && effort == null) {
      return HiveMenuItem(
        label: l10n.chatEffortLabel,
        value: l10n.chatEffortDefault,
        disabledReason: l10n.chatEffortNotSupported,
      );
    }

    return HiveMenuSubmenu<String?>(
      label: l10n.chatEffortLabel,
      value: effortDisplayLabel ?? l10n.chatEffortDefault,
      selected: effort,
      options: <HiveSelectOption<String?>>[
        HiveSelectOption<String?>(value: null, label: l10n.chatEffortDefault),
        for (final level in levels)
          HiveSelectOption<String?>(value: level.id, label: level.label),
        if (!effortOffered)
          HiveSelectOption<String?>(
            value: effort,
            label: l10n.chatNotOffered(effort!),
            icon: HiveIcons.alert,
          ),
      ],
      onSelected: (nextEffort) {
        final label = nextEffort == null
            ? l10n.chatEffortDefault
            : levels
                  .firstWhere(
                    (l) => l.id == nextEffort,
                    orElse: () =>
                        EffortLevel(id: nextEffort, label: nextEffort),
                  )
                  .label;
        _announce(context, l10n, l10n.chatEffortLabel, label);
        onModelEffortChanged(model, nextEffort);
      },
    );
  }
}
