import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_options_provider.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_full_permissions_row.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_harness_row.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_model_catalog_view.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_model_row.dart';
import 'package:agentic_hive_frontend/presentation/harnesses/utils/harness_logo.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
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

/// Composer toolbar chip and popover menu for Harness, Model, and Full
/// permissions.
class ChatModelSettingsMenu extends ConsumerWidget {
  /// Creates a [ChatModelSettingsMenu].
  const new({
    required this.workspaceId,
    required this.harnessId,
    required this.model,
    required this.effort,
    required this.fullPermissions,
    required this.locked,
    required this.onHarnessChanged,
    required this.onModelEffortChanged,
    required this.onFullPermissionsChanged,
    this.controller,
    this.enabled = true,
    super.key,
  });

  /// Workspace id used to load the options, or `null` for global scope.
  final String? workspaceId;

  /// Selected harness id.
  final HarnessId? harnessId;

  /// Selected model id, or `null` for harness default.
  final String? model;

  /// Selected effort level id, kept on a model change when still offered.
  final String? effort;

  /// Whether full permissions are enabled.
  final bool fullPermissions;

  /// Whether a turn is running or a send is in flight.
  final bool locked;

  /// Optional external menu controller (used by the `/model` command).
  final MenuController? controller;

  /// Whether the chip can be opened.
  final bool enabled;

  /// Called when the user selects a harness.
  final ValueChanged<HarnessId?> onHarnessChanged;

  /// Called when the user updates model or effort.
  final void Function(String? model, String? effort) onModelEffortChanged;

  /// Called when the user toggles full permissions.
  final ValueChanged<bool> onFullPermissionsChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final options = ref
        .watch(chatOptionsProvider(workspaceId: workspaceId))
        .asData
        ?.value;
    final catalogView = ChatModelCatalogView.watch(
      ref,
      l10n,
      harnessId ?? HarnessId.claudeCode,
    );

    return HiveMenuPanel(
      controller: controller,
      builder: (context, open, toggle, focusNode) => HiveToolChip(
        key: const Key('chat_model_chip'),
        icon: harnessId == null ? HiveIcons.model : harnessLogo(harnessId!),
        label: catalogView.modelLabel(model) ?? l10n.chatHarnessDefault,
        capped: false,
        semanticLabel: l10n.chatModelSettings,
        open: open,
        focusNode: focusNode,
        onPressed: enabled ? toggle : null,
      ),
      children: <Widget>[
        HiveMenuSectionHeader(l10n.chatModelSection),
        chatHarnessRow(
          context,
          availableHarnesses:
              options?.availableHarnesses ?? const <HarnessInfo>[],
          harnessId: harnessId,
          locked: locked,
          onChanged: onHarnessChanged,
        ),
        chatModelRow(
          context,
          ref,
          catalogView: catalogView,
          model: model,
          effort: effort,
          locked: locked,
          onChanged: onModelEffortChanged,
        ),
        const HiveMenuDivider(),
        chatFullPermissionsRow(
          context,
          fullPermissions: fullPermissions,
          locked: locked,
          onChanged: onFullPermissionsChanged,
        ),
      ],
    );
  }
}
