import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/skills/widgets/skills_pane.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// The user's own skills of a harness, on its card (ADR 0047).
///
/// Starts closed, and reads the skills only when opened: there can be
/// hundreds of them.
class HarnessSkillsSection extends StatefulWidget {
  /// Creates a [HarnessSkillsSection].
  const new({required this.harnessId, super.key});

  /// Harness whose skills are managed.
  final HarnessId harnessId;

  @override
  State<HarnessSkillsSection> createState() => _HarnessSkillsSectionState();
}

class _HarnessSkillsSectionState extends State<HarnessSkillsSection> {
  bool _opened = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return HiveCollapsibleSection(
      key: ValueKey<String>('harness_skills_${widget.harnessId.wireName}'),
      title: l10n.skillsTitle,
      subtitle: l10n.skillsSubtitle,
      onExpansionChanged: (_) => setState(() => _opened = true),
      child: _opened
          ? ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: context.hiveSpacing.space8 * 8,
              ),
              child: SkillsPane(
                scope: (harnessId: widget.harnessId, chatId: null),
                showRefresh: true,
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}
