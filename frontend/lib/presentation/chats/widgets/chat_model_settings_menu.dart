import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_options_provider.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_agent_row.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_effort_row.dart';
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

    final summaryLabel = chatModelSummary(
      harness: harnessId?.displayName ?? l10n.chatHarnessDefault,
      model: catalogView.modelLabel(model),
      effort: catalogView.effortLabel(model, effort),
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
        if (harnessId != null)
          chatEffortRow(
            context,
            ref,
            catalogView: catalogView,
            model: model,
            effort: effort,
            locked: locked,
            onChanged: onModelEffortChanged,
          ),
        chatAgentRow(
          context,
          agents: options?.agents ?? const <AgentSummary>[],
          agentId: agentId,
          locked: locked,
          onChanged: onAgentChanged,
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
