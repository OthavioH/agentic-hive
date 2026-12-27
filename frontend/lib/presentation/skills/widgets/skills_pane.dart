import 'dart:async';

import 'package:agentic_hive_frontend/domain/skills/skills_repository.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/skills/controllers/skills_controller.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Searchable list of the skills of [scope], with their origin, a switch where
/// the harness has one, and buttons to open them.
///
/// The parent bounds the height; the rows scroll inside it.
class SkillsPane extends ConsumerStatefulWidget {
  /// Creates a [SkillsPane].
  const new({
    required this.scope,
    this.lockedReason,
    this.autofocusSearch = false,
    this.showRefresh = false,
    super.key,
  });

  /// Whose skills to show.
  final SkillsScope scope;

  /// When non-null, disables the switches and explains why.
  final String? lockedReason;

  /// Whether the search field takes the focus when first shown.
  final bool autofocusSearch;

  /// Whether a refresh button sits next to the search field.
  final bool showRefresh;

  @override
  ConsumerState<SkillsPane> createState() => _SkillsPaneState();
}

class _SkillsPaneState extends ConsumerState<SkillsPane> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final mutedColor = context.hiveColors.onSurfaceMuted;
    final muted = context.hiveTypography.body.copyWith(color: mutedColor);
    final provider = skillsControllerProvider(widget.scope);
    final controller = ref.read(provider.notifier);

    return ref
        .watch(provider)
        .when(
          loading: () => Padding(
            padding: EdgeInsets.symmetric(vertical: spacing.space4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                HiveSpinner(size: spacing.space2, color: mutedColor),
                SizedBox(width: spacing.space1),
                Text(l10n.skillsLoading, style: muted),
              ],
            ),
          ),
          error: (error, _) => HiveEmptyState(
            icon: HiveIcons.alert,
            title: l10n.skillsErrorTitle,
            message: error is StateError ? error.message : '$error',
            action: HiveButton(
              label: l10n.chatRetry,
              variant: HiveButtonVariant.secondary,
              onPressed: () => ref.invalidate(provider),
            ),
          ),
          data: (state) {
            final response = state.response;
            final harness = response.harnessId.displayName;
            final query = _query.trim();
            final visible = <SkillInfo>[
              for (final skill in response.skills)
                if (_matches(skill, query.toLowerCase(), l10n)) skill,
            ];
            final reach = response.skills
                .map((skill) => skill.reach)
                .nonNulls
                .firstOrNull;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (reach != null) ...<Widget>[
                  _ReachNote(reach: reach),
                  SizedBox(height: spacing.space1),
                ],
                if (response.message case final note?) ...<Widget>[
                  HiveBanner(
                    tone: HiveFeedbackTone.warning,
                    density: HiveBannerDensity.compact,
                    title: note,
                  ),
                  SizedBox(height: spacing.space1),
                ],
                if (state.actionError case final failure?) ...<Widget>[
                  HiveBanner(
                    key: const Key('skills_action_error'),
                    tone: HiveFeedbackTone.danger,
                    density: HiveBannerDensity.compact,
                    liveRegion: true,
                    title: failure.message,
                  ),
                  SizedBox(height: spacing.space1),
                ],
                if (widget.lockedReason case final reason?) ...<Widget>[
                  HiveBanner(
                    key: const Key('skills_locked_banner'),
                    tone: HiveFeedbackTone.warning,
                    density: HiveBannerDensity.compact,
                    title: reason,
                  ),
                  SizedBox(height: spacing.space1),
                ],
                SizedBox(height: spacing.space1),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: HiveTextField(
                        key: const Key('skills_search_field'),
                        hint: l10n.skillsSearchHint,
                        semanticLabel: l10n.skillsSearchHint,
                        showLabel: false,
                        leadingIcon: HiveIcons.search,
                        autofocus: widget.autofocusSearch,
                        onChanged: (next) => setState(() => _query = next),
                      ),
                    ),
                    if (widget.showRefresh) ...<Widget>[
                      SizedBox(width: spacing.space1),
                      HiveIconButton(
                        key: const Key('skills_refresh'),
                        icon: HiveIcons.refresh,
                        semanticLabel: l10n.skillsRefresh(harness),
                        loading: state.isRefreshing,
                        onPressed: () => unawaited(controller.refresh()),
                      ),
                    ],
                  ],
                ),
                SizedBox(height: spacing.space2),
                if (visible.isEmpty)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: spacing.space2),
                    child: Text(
                      response.skills.isEmpty
                          ? l10n.skillsEmpty(harness)
                          : l10n.skillsSearchEmpty(query),
                      style: muted,
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: visible.length,
                      separatorBuilder: (_, _) =>
                          SizedBox(height: spacing.space1),
                      itemBuilder: (context, index) {
                        final skill = visible[index];
                        return _SkillRow(
                          key: ValueKey<String>('skill_row_${skill.id}'),
                          skill: skill,
                          harness: harness,
                          toggling: state.togglingIds.contains(skill.id),
                          lockedReason: widget.lockedReason,
                          onToggle: (enabled) => unawaited(
                            controller.setEnabled(skill.id, enabled: enabled),
                          ),
                          onOpen: (target) =>
                              unawaited(controller.open(skill.id, target)),
                        );
                      },
                    ),
                  ),
              ],
            );
          },
        );
  }
}

bool _matches(SkillInfo skill, String query, AppLocalizations l10n) => <String>[
  skill.name,
  skill.description,
  skill.pluginName ?? '',
  _originLabel(skill.origin, l10n),
].any((text) => text.toLowerCase().contains(query));

String _originLabel(SkillOrigin origin, AppLocalizations l10n) =>
    switch (origin) {
      SkillOrigin.workspace => l10n.skillsOriginWorkspace,
      SkillOrigin.global => l10n.skillsOriginGlobal,
      SkillOrigin.plugin => l10n.skillsOriginPlugin,
    };

class _ReachNote extends StatelessWidget {
  const new({required this.reach});

  final McpServerReach reach;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    return HiveInsetPanel(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          HiveIcon(
            HiveIcons.info,
            size: spacing.space2,
            color: colors.onSurfaceMuted,
          ),
          SizedBox(width: spacing.space1),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(switch (reach) {
                  McpServerReach.thisFolder => l10n.skillsReachThisFolder,
                  McpServerReach.allFolders => l10n.skillsReachAllFolders,
                }, style: typography.label.copyWith(color: colors.onSurface)),
                SizedBox(height: spacing.spaceHalf),
                Text(
                  l10n.skillsNextMessageNote,
                  style: typography.bodySmall.copyWith(
                    color: colors.onSurfaceMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SkillRow extends StatelessWidget {
  const new({
    required this.skill,
    required this.harness,
    required this.toggling,
    required this.lockedReason,
    required this.onToggle,
    required this.onOpen,
    super.key,
  });

  final SkillInfo skill;
  final String harness;
  final bool toggling;
  final String? lockedReason;
  final ValueChanged<bool> onToggle;
  final ValueChanged<SkillOpenTarget> onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final muted = typography.bodySmall.copyWith(color: colors.onSurfaceMuted);
    final hasSwitch = skill.reach != null;
    final reason = lockedReason;
    final note = switch (skill) {
      SkillInfo(reach: _?) => null,
      SkillInfo(:final pluginName?) => l10n.skillsPluginNote(
        pluginName,
        harness,
      ),
      _ => l10n.skillsNotLoadedNote(harness),
    };
    final toggle = HiveSwitch(
      key: ValueKey<String>('skill_switch_${skill.id}'),
      value: skill.enabled,
      semanticLabel: l10n.skillsToggleLabel(skill.name),
      onChanged: toggling || reason != null ? null : onToggle,
    );

    return HiveInsetPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Wrap(
                  spacing: spacing.space1,
                  runSpacing: spacing.spaceHalf,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      skill.name,
                      style: typography.label.copyWith(color: colors.onSurface),
                    ),
                    HiveBadge(label: _originLabel(skill.origin, l10n)),
                    if (!hasSwitch && !skill.enabled)
                      HiveBadge(label: l10n.skillsOffBadge),
                  ],
                ),
              ),
              SizedBox(width: spacing.space1),
              HiveIconButton(
                key: ValueKey<String>('skill_open_folder_${skill.id}'),
                icon: HiveIcons.folder,
                semanticLabel: l10n.skillsOpenFolder(skill.name),
                size: HiveButtonSize.small,
                onPressed: () => onOpen(SkillOpenTarget.folder),
              ),
              SizedBox(width: spacing.spaceHalf),
              HiveIconButton(
                key: ValueKey<String>('skill_open_file_${skill.id}'),
                icon: HiveIcons.file,
                semanticLabel: l10n.skillsOpenFile(skill.name),
                size: HiveButtonSize.small,
                onPressed: () => onOpen(SkillOpenTarget.skillFile),
              ),
              if (hasSwitch) ...<Widget>[
                SizedBox(width: spacing.space1),
                if (reason == null)
                  toggle
                else
                  HiveTooltip(message: reason, child: toggle),
              ],
            ],
          ),
          if (skill.description.isNotEmpty) ...<Widget>[
            SizedBox(height: spacing.spaceHalf),
            Text(
              skill.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: muted,
            ),
          ],
          if (note != null) ...<Widget>[
            SizedBox(height: spacing.spaceHalf),
            Text(note, style: muted),
          ],
        ],
      ),
    );
  }
}
