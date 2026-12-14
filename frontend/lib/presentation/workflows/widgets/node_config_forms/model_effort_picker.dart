import 'dart:async';

import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/workflows/controllers/model_catalog_controller.dart';
import 'package:agentic_hive_frontend/presentation/workflows/node_visuals.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Returns localized copy explaining why a model catalog is unavailable for
/// [harnessName].
String modelCatalogUnavailableCopy(
  AppLocalizations l10n,
  String harnessName,
  ModelCatalogResponse response,
) {
  return switch (response) {
    ModelCatalogAvailable() => l10n.modelEffortEmpty(harnessName),
    ModelCatalogListing() => l10n.modelEffortLoading(harnessName),
    ModelCatalogUnavailable(:final reason, :final message) =>
      message != null && message.trim().isNotEmpty
          ? message.trim()
          : switch (reason) {
              ModelCatalogUnavailableReason.adapterMissing =>
                l10n.modelEffortAdapterMissing(harnessName),
              ModelCatalogUnavailableReason.notSignedIn =>
                l10n.modelEffortNotSignedIn(harnessName),
              ModelCatalogUnavailableReason.probeFailed =>
                l10n.modelEffortProbeFailed(harnessName),
              ModelCatalogUnavailableReason.empty => l10n.modelEffortEmpty(
                harnessName,
              ),
            },
  };
}

/// Model and Effort picker backed by [modelCatalogControllerProvider].
///
/// Renders `HiveSelect` dropdowns when a non-empty catalog is available (or
/// disabled selects while loading), and falls back to free-text `HiveTextField`
/// inputs with an explanatory message when no catalog is available.
class ModelEffortPicker extends ConsumerStatefulWidget {
  /// Creates a [ModelEffortPicker].
  const new({
    required this.nodeType,
    required this.model,
    required this.effort,
    required this.onChanged,
    required this.keyPrefix,
    required this.modelLabel,
    required this.effortLabel,
    this.modelErrorText,
    this.enabled = true,
    super.key,
  });

  /// Canonical `WorkflowNode.type` whose catalog is queried.
  final String nodeType;

  /// Currently stored model id, or null for harness default.
  final String? model;

  /// Currently stored effort level id, or null for harness default.
  final String? effort;

  /// Emits `(model, effort)` on user edits.
  final void Function(String? model, String? effort) onChanged;

  /// Prefix used to build deterministic widget keys.
  final String keyPrefix;

  /// Visible label for the Model field.
  final String modelLabel;

  /// Visible label for the Effort field.
  final String effortLabel;

  /// Optional external validation error for the Model field.
  final String? modelErrorText;

  /// Whether user edits are enabled.
  final bool enabled;

  @override
  ConsumerState<ModelEffortPicker> createState() => _ModelEffortPickerState();
}

class _ModelEffortPickerState extends ConsumerState<ModelEffortPicker> {
  final TextEditingController _modelController = TextEditingController();
  final TextEditingController _effortController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _modelController.text = widget.model ?? '';
    _effortController.text = widget.effort ?? '';
  }

  @override
  void didUpdateWidget(ModelEffortPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextModel = widget.model ?? '';
    if (_modelController.text != nextModel) {
      _modelController.text = nextModel;
    }
    final nextEffort = widget.effort ?? '';
    if (_effortController.text != nextEffort) {
      _effortController.text = nextEffort;
    }
  }

  @override
  void dispose() {
    _modelController.dispose();
    _effortController.dispose();
    super.dispose();
  }

  String? _nullIfEmpty(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final colors = context.hiveColors;
    final harnessName = resolveNodeTypeLabel(context, l10n, widget.nodeType);

    final catalogAsync = ref.watch(
      modelCatalogControllerProvider(widget.nodeType),
    );
    final state = catalogAsync.value;
    final response = state?.response;
    final isLoadingCatalog =
        (catalogAsync.isLoading && state == null) ||
        response == null ||
        response is ModelCatalogListing;
    final catalog = state?.catalog;
    final hasCatalogModels = catalog != null && catalog.models.isNotEmpty;
    final updating =
        hasCatalogModels && (catalogAsync.isLoading || state!.updating);
    final storedModel = widget.model;
    final storedEffort = widget.effort;

    final Widget modelField;
    final Widget effortField;
    String? unavailableMessage;
    var effortsLoading = false;
    VoidCallback? effortsRetry;

    if (response == null || response is ModelCatalogListing) {
      modelField = HiveSelect<String?>(
        key: Key('${widget.keyPrefix}_model'),
        label: widget.modelLabel,
        semanticLabel: widget.modelLabel,
        value: storedModel,
        errorText: widget.modelErrorText,
        options: <HiveSelectOption<String?>>[
          HiveSelectOption<String?>(
            value: null,
            label: l10n.nodeConfigHarnessDefaultHint,
          ),
          if (storedModel != null)
            HiveSelectOption<String?>(value: storedModel, label: storedModel),
        ],
        onChanged: null,
      );
      effortField = HiveSelect<String?>(
        key: Key('${widget.keyPrefix}_effort'),
        label: widget.effortLabel,
        semanticLabel: widget.effortLabel,
        value: storedEffort,
        options: <HiveSelectOption<String?>>[
          HiveSelectOption<String?>(
            value: null,
            label: l10n.nodeConfigHarnessDefaultHint,
          ),
          if (storedEffort != null)
            HiveSelectOption<String?>(value: storedEffort, label: storedEffort),
        ],
        onChanged: null,
      );
    } else if (response case ModelCatalogAvailable(:final catalog)
        when catalog.models.isNotEmpty) {
      final modelOffered =
          storedModel == null || catalog.offersModel(storedModel);
      final levels = catalog.levelsFor(storedModel);
      final effortOffered =
          storedEffort == null ||
          catalog.offersEffort(storedModel, storedEffort);

      modelField = HiveSelect<String?>(
        key: Key('${widget.keyPrefix}_model'),
        label: widget.modelLabel,
        semanticLabel: widget.modelLabel,
        value: storedModel,
        errorText: !modelOffered
            ? l10n.modelEffortModelNotOffered(storedModel)
            : widget.modelErrorText,
        options: <HiveSelectOption<String?>>[
          HiveSelectOption<String?>(
            value: null,
            label: l10n.nodeConfigHarnessDefaultHint,
          ),
          for (final model in catalog.models)
            HiveSelectOption<String?>(value: model.id, label: model.label),
          if (!modelOffered)
            HiveSelectOption<String?>(
              value: storedModel,
              label: l10n.modelEffortNotOfferedOption(storedModel),
              icon: HiveIcons.alert,
            ),
        ],
        onChanged: !widget.enabled
            ? null
            : (newModel) {
                final nextEffort =
                    storedEffort != null &&
                        catalog.offersEffort(newModel, storedEffort)
                    ? storedEffort
                    : null;
                widget.onChanged(newModel, nextEffort);
              },
      );

      final targetId = storedModel ?? catalog.defaultModelId;
      CatalogModel? targetModel;
      for (final m in catalog.models) {
        if (m.id == targetId) {
          targetModel = m;
          break;
        }
      }

      if (targetModel != null && !targetModel.levelsKnown) {
        final effortsAsync = ref.watch(
          modelEffortsProvider(widget.nodeType, targetModel.id),
        );
        final effortsResp = effortsAsync.value;
        if (effortsAsync.isLoading ||
            effortsResp == null ||
            effortsResp is ModelEffortsAvailable) {
          effortsLoading = true;
          effortField = HiveSelect<String?>(
            key: Key('${widget.keyPrefix}_effort'),
            label: widget.effortLabel,
            semanticLabel: widget.effortLabel,
            value: storedEffort,
            options: <HiveSelectOption<String?>>[
              HiveSelectOption<String?>(
                value: null,
                label: l10n.nodeConfigHarnessDefaultHint,
              ),
              if (storedEffort != null)
                HiveSelectOption<String?>(
                  value: storedEffort,
                  label: storedEffort,
                ),
            ],
            onChanged: null,
          );
        } else {
          final unavail = effortsResp as ModelEffortsUnavailable;
          unavailableMessage = modelCatalogUnavailableCopy(
            l10n,
            harnessName,
            ModelCatalogResponse.unavailable(
              nodeType: widget.nodeType,
              reason: unavail.reason,
              message: unavail.message,
            ),
          );
          effortsRetry = () => ref.invalidate(
            modelEffortsProvider(widget.nodeType, targetModel!.id),
          );
          effortField = HiveTextField(
            key: Key('${widget.keyPrefix}_effort'),
            label: widget.effortLabel,
            hint: l10n.nodeConfigHarnessDefaultHint,
            controller: _effortController,
            enabled: widget.enabled,
            onChanged: (value) => widget.onChanged(
              _nullIfEmpty(_modelController.text),
              _nullIfEmpty(value),
            ),
          );
        }
      } else {
        final disableEffortNoLevels = levels.isEmpty && storedEffort == null;
        effortField = HiveSelect<String?>(
          key: Key('${widget.keyPrefix}_effort'),
          label: widget.effortLabel,
          semanticLabel: widget.effortLabel,
          value: storedEffort,
          errorText: !effortOffered
              ? l10n.modelEffortEffortNotOffered(storedEffort)
              : null,
          helperText: disableEffortNoLevels ? l10n.modelEffortNoLevels : null,
          options: <HiveSelectOption<String?>>[
            HiveSelectOption<String?>(
              value: null,
              label: l10n.nodeConfigHarnessDefaultHint,
            ),
            for (final level in levels)
              HiveSelectOption<String?>(value: level.id, label: level.label),
            if (!effortOffered)
              HiveSelectOption<String?>(
                value: storedEffort,
                label: l10n.modelEffortNotOfferedOption(storedEffort),
                icon: HiveIcons.alert,
              ),
          ],
          onChanged: !widget.enabled || disableEffortNoLevels
              ? null
              : (newEffort) => widget.onChanged(storedModel, newEffort),
        );
      }

      if (unavailableMessage == null && state?.refreshFailure != null) {
        unavailableMessage = modelCatalogUnavailableCopy(
          l10n,
          harnessName,
          state!.refreshFailure!,
        );
      }
    } else {
      unavailableMessage = modelCatalogUnavailableCopy(
        l10n,
        harnessName,
        response,
      );
      modelField = HiveTextField(
        key: Key('${widget.keyPrefix}_model'),
        label: widget.modelLabel,
        hint: l10n.nodeConfigHarnessDefaultHint,
        errorText: widget.modelErrorText,
        controller: _modelController,
        enabled: widget.enabled,
        onChanged: (value) => widget.onChanged(
          _nullIfEmpty(value),
          _nullIfEmpty(_effortController.text),
        ),
      );
      effortField = HiveTextField(
        key: Key('${widget.keyPrefix}_effort'),
        label: widget.effortLabel,
        hint: l10n.nodeConfigHarnessDefaultHint,
        controller: _effortController,
        enabled: widget.enabled,
        onChanged: (value) => widget.onChanged(
          _nullIfEmpty(_modelController.text),
          _nullIfEmpty(value),
        ),
      );
    }

    final showStatus = isLoadingCatalog || updating || effortsLoading;
    final statusText = isLoadingCatalog || effortsLoading
        ? l10n.modelEffortLoading(harnessName)
        : l10n.modelCatalogUpdating;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        modelField,
        SizedBox(height: spacing.space2),
        effortField,
        if (unavailableMessage != null) ...<Widget>[
          SizedBox(height: spacing.space1),
          Semantics(
            key: Key('${widget.keyPrefix}_model_unavailable'),
            liveRegion: true,
            child: HiveFieldMessage(text: unavailableMessage),
          ),
        ],
        SizedBox(height: spacing.space1),
        Row(
          children: <Widget>[
            Expanded(
              child: showStatus
                  ? Semantics(
                      key: Key('${widget.keyPrefix}_model_status'),
                      liveRegion: true,
                      child: Row(
                        children: <Widget>[
                          HiveSpinner(
                            size: spacing.space2,
                            color: colors.onSurfaceMuted,
                          ),
                          SizedBox(width: spacing.space1),
                          Expanded(
                            child: Text(
                              statusText,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: context.hiveTypography.bodySmall.copyWith(
                                color: colors.onSurfaceMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            HiveIconButton(
              key: Key('${widget.keyPrefix}_model_refresh'),
              icon: HiveIcons.refresh,
              semanticLabel: l10n.modelEffortRefresh(harnessName),
              onPressed: isLoadingCatalog || updating
                  ? null
                  : () {
                      if (effortsRetry != null) {
                        effortsRetry();
                      } else {
                        unawaited(
                          ref
                              .read(
                                modelCatalogControllerProvider(widget.nodeType)
                                    .notifier,
                              )
                              .refresh(),
                        );
                      }
                    },
            ),
          ],
        ),
      ],
    );
  }
}
