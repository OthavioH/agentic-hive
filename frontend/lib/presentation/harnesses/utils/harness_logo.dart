import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';

/// Returns the brand [HiveIconData] for [id].
HiveIconData harnessLogo(HarnessId id) => switch (id) {
  HarnessId.claudeCode => HiveIcons.harnessClaudeCode,
  HarnessId.codex => HiveIcons.harnessCodex,
  HarnessId.geminiCli => HiveIcons.harnessGeminiCli,
  HarnessId.antigravity => HiveIcons.harnessAntigravity,
};
