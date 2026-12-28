import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/announce_chat_setting.dart';
import 'package:agentic_hive_frontend/presentation/harnesses/utils/harness_logo.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Builds the harness row of the composer settings.
Widget chatHarnessRow(
  BuildContext context, {
  required List<HarnessInfo> availableHarnesses,
  required HarnessId? harnessId,
  required bool locked,
  required ValueChanged<HarnessId?> onChanged,
}) {
  final l10n = AppLocalizations.of(context)!;
  final lockedReason = locked ? l10n.chatSelectorLockedReason : null;
  final harnessOptions = <HarnessInfo>[
    ...availableHarnesses,
    if (harnessId != null && !availableHarnesses.any((h) => h.id == harnessId))
      HarnessInfo(
        id: harnessId,
        displayName: harnessId.displayName,
        status: HarnessStatus.ready,
        checkedAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      ),
  ];

  return HiveMenuSubmenu<HarnessId>(
    label: l10n.chatHarnessLabel,
    icon: harnessId == null ? null : harnessLogo(harnessId),
    value: harnessId?.displayName,
    selected: harnessId,
    closeOnActivate: false,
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
            announceChatSetting(
              context,
              l10n,
              l10n.chatHarnessLabel,
              selected.displayName,
            );
            onChanged(selected);
          },
  );
}
