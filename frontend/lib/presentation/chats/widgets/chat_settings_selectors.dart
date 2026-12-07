import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_options_provider.dart';
import 'package:agentic_hive_frontend/presentation/workflows/widgets/node_config_forms/model_effort_picker.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Harness, Model/Effort, and Agent selectors for a chat or new-chat draft.
class ChatSettingsSelectors extends ConsumerWidget {
  /// Creates [ChatSettingsSelectors].
  const new({
    required this.workspaceId,
    required this.harnessId,
    required this.model,
    required this.effort,
    required this.agentId,
    required this.locked,
    required this.onHarnessChanged,
    required this.onModelEffortChanged,
    required this.onAgentChanged,
    this.keyPrefix = 'chat',
    super.key,
  });

  /// Workspace id used to scope agents, or `null` for global agents only.
  final String? workspaceId;

  /// Selected harness id.
  final HarnessId? harnessId;

  /// Selected model id, or `null` for harness default.
  final String? model;

  /// Selected effort level, or `null` for harness default.
  final String? effort;

  /// Selected agent id, or `null` for no agent.
  final String? agentId;

  /// Whether selectors are locked (for example while a turn is active).
  final bool locked;

  /// Called when the user selects a harness.
  final ValueChanged<HarnessId?> onHarnessChanged;

  /// Called when the user changes model or effort.
  final void Function(String? model, String? effort) onModelEffortChanged;

  /// Called when the user selects an agent (`null` = No Agent).
  final ValueChanged<String?> onAgentChanged;

  /// Key prefix for child fields.
  final String keyPrefix;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final optionsAsync = ref.watch(
      chatOptionsProvider(workspaceId: workspaceId),
    );
    final options = optionsAsync.asData?.value;
    final available = options?.availableHarnesses ?? const <HarnessInfo>[];
    final unavailable = options?.unavailableHarnesses ?? const <HarnessInfo>[];
    final agents = options?.agents ?? const <AgentSummary>[];

    final unavailableHint = unavailable.isEmpty
        ? null
        : unavailable
              .map(
                (h) => l10n.chatHarnessUnavailableHint(
                  h.displayName,
                  _adapterProgram(h.id),
                ),
              )
              .join(' ');

    final harnessOptions = <HiveSelectOption<HarnessId?>>[
      for (final h in available)
        HiveSelectOption<HarnessId?>(value: h.id, label: h.displayName),
      if (harnessId != null && !available.any((h) => h.id == harnessId))
        HiveSelectOption<HarnessId?>(
          value: harnessId,
          label: harnessId!.displayName,
        ),
    ];

    Widget wrapLocked(Widget child) {
      if (!locked) return child;
      return HiveTooltip(message: l10n.chatSelectorLockedReason, child: child);
    }

    final harnessField = wrapLocked(
      HiveSelect<HarnessId?>(
        key: Key('${keyPrefix}_harness_select'),
        label: l10n.chatHarnessLabel,
        semanticLabel: l10n.chatHarnessLabel,
        value: harnessId,
        helperText: unavailableHint,
        options: harnessOptions,
        onChanged: locked || harnessOptions.isEmpty ? null : onHarnessChanged,
      ),
    );

    final effectiveHarness = harnessId ?? HarnessId.claudeCode;
    final modelEffort = wrapLocked(
      ModelEffortPicker(
        nodeType: 'harness.${effectiveHarness.wireName}',
        model: model,
        effort: effort,
        enabled: !locked && harnessId != null,
        onChanged: onModelEffortChanged,
        keyPrefix: keyPrefix,
        modelLabel: l10n.chatModelLabel,
        effortLabel: l10n.chatEffortLabel,
      ),
    );

    final agentField = wrapLocked(
      HiveSelect<String?>(
        key: Key('${keyPrefix}_agent_select'),
        label: l10n.chatAgentLabel,
        semanticLabel: l10n.chatAgentLabel,
        value: agentId,
        options: <HiveSelectOption<String?>>[
          HiveSelectOption<String?>(value: null, label: l10n.chatNoAgent),
          for (final a in agents)
            HiveSelectOption<String?>(value: a.id, label: a.name),
        ],
        onChanged: locked ? null : onAgentChanged,
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 420) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(child: harnessField),
              SizedBox(width: spacing.space2),
              Expanded(flex: 2, child: modelEffort),
              SizedBox(width: spacing.space2),
              Expanded(child: agentField),
            ],
          );
        }
        return Wrap(
          spacing: spacing.space2,
          runSpacing: spacing.space2,
          children: <Widget>[
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: spacing.space8 * 7),
              child: harnessField,
            ),
            ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: spacing.space8 * 4,
                maxWidth: spacing.space8 * 8,
              ),
              child: modelEffort,
            ),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: spacing.space8 * 7),
              child: agentField,
            ),
          ],
        );
      },
    );
  }

  static String _adapterProgram(HarnessId id) => switch (id) {
    HarnessId.claudeCode => 'claude-agent-acp',
    HarnessId.codex => 'codex-acp',
    HarnessId.geminiCli => 'gemini',
    HarnessId.antigravity => 'antigravity',
  };
}
