import 'dart:async';

import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

/// Announces to screen readers that [setting] changed to [value].
void announceChatSetting(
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
