import 'package:agentic_hive_frontend/domain/chats/chat_review_tree.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/review/chat_review_format.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Searchable hierarchical tree of changed files with status badges and line
/// counts.
class ChatReviewFileTree extends StatefulWidget {
  /// Creates a [ChatReviewFileTree].
  const new({
    required this.files,
    required this.selectedPath,
    required this.searchQuery,
    required this.collapsedDirs,
    required this.onSearchChanged,
    required this.onToggleDir,
    required this.onSelectFile,
    super.key,
  });

  /// Changed files reported by the backend.
  final List<ChatReviewFile> files;

  /// Currently selected file path, if any.
  final String? selectedPath;

  /// Current case-insensitive substring filter.
  final String searchQuery;

  /// Directory paths manually collapsed by the user.
  final Set<String> collapsedDirs;

  /// Called when the search field value changes.
  final ValueChanged<String> onSearchChanged;

  /// Called when a folder node is toggled.
  final ValueChanged<String> onToggleDir;

  /// Called when a file row is selected.
  final ValueChanged<ChatReviewFile> onSelectFile;

  @override
  State<ChatReviewFileTree> createState() => _ChatReviewFileTreeState();
}

class _ChatReviewFileTreeState extends State<ChatReviewFileTree> {
  late final TextEditingController _searchController = TextEditingController(
    text: widget.searchQuery,
  );

  @override
  void didUpdateWidget(ChatReviewFileTree oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.searchQuery != _searchController.text) {
      _searchController.value = TextEditingValue(
        text: widget.searchQuery,
        selection: TextSelection.collapsed(offset: widget.searchQuery.length),
      );
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;

    final nodes = buildChatReviewTree(
      widget.files,
      query: widget.searchQuery,
      collapsedDirs: widget.collapsedDirs,
    );
    final isFiltering = widget.searchQuery.trim().isNotEmpty;
    final matchedCount = countFilteredReviewFiles(
      widget.files,
      widget.searchQuery,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: EdgeInsets.all(spacing.space1),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              HiveTextField(
                key: const Key('chat_review_search_field'),
                controller: _searchController,
                semanticLabel: l10n.chatReviewSearchLabel,
                hintText: l10n.chatReviewSearchHint,
                leadingIcon: HiveIcons.search,
                trailing: isFiltering
                    ? HiveIconButton(
                        key: const Key('chat_review_clear_search'),
                        icon: HiveIcons.close,
                        size: HiveButtonSize.small,
                        semanticLabel: l10n.chatReviewClearSearch,
                        onPressed: () {
                          _searchController.clear();
                          widget.onSearchChanged('');
                        },
                      )
                    : null,
                onChanged: widget.onSearchChanged,
              ),
              if (isFiltering) ...<Widget>[
                SizedBox(height: spacing.spaceHalf),
                Text(
                  l10n.chatReviewFilteredFilesCount(
                    matchedCount,
                    widget.files.length,
                  ),
                  style: typography.bodySmall.copyWith(
                    color: colors.onSurfaceMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: nodes.isEmpty
              ? SingleChildScrollView(
                  child: HiveEmptyState(
                    compact: true,
                    icon: HiveIcons.search,
                    title: l10n.chatReviewNoMatchesTitle,
                    message: l10n.chatReviewNoMatchesMessage(
                      widget.searchQuery.trim(),
                    ),
                    action: HiveButton(
                      label: l10n.chatReviewClearSearch,
                      variant: HiveButtonVariant.secondary,
                      size: HiveButtonSize.small,
                      onPressed: () {
                        _searchController.clear();
                        widget.onSearchChanged('');
                      },
                    ),
                  ),
                )
              : ListView.builder(
                  key: const Key('chat_review_file_tree_list'),
                  padding: EdgeInsets.only(
                    left: spacing.spaceHalf,
                    right: spacing.spaceHalf,
                    bottom: spacing.space1,
                  ),
                  itemCount: nodes.length,
                  itemBuilder: (context, index) => switch (nodes[index]) {
                    final ChatReviewTreeFolder folder => HiveTreeItem(
                      key: ValueKey<String>('review_dir:${folder.path}'),
                      label: folder.label,
                      indentLevel: folder.depth,
                      expanded: folder.expanded,
                      leading: HiveIcon(
                        HiveIcons.folder,
                        size: spacing.space2,
                        color: colors.onSurfaceMuted,
                      ),
                      trailing: HiveBadge(
                        label: '${folder.fileCount}',
                        semanticLabel: l10n.chatReviewFilesCount(
                          folder.fileCount,
                        ),
                      ),
                      expandSemanticLabel: folder.expanded
                          ? l10n.chatReviewCollapseFolder(folder.label)
                          : l10n.chatReviewExpandFolder(folder.label),
                      onToggleExpand: () => widget.onToggleDir(folder.path),
                      onPressed: () => widget.onToggleDir(folder.path),
                    ),
                    final ChatReviewTreeFile leaf => _FileTreeRow(
                      leaf: leaf,
                      selected: leaf.file.path == widget.selectedPath,
                      onPressed: () => widget.onSelectFile(leaf.file),
                    ),
                  },
                ),
        ),
      ],
    );
  }
}

class _FileTreeRow extends StatelessWidget {
  const new({
    required this.leaf,
    required this.selected,
    required this.onPressed,
  });

  final ChatReviewTreeFile leaf;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.hiveColors;
    final diffColors = context.hiveDiffColors;
    final spacing = context.hiveSpacing;
    final typography = context.hiveTypography;
    final file = leaf.file;
    final statusWord = reviewStatusLabel(l10n, file.status);
    final statusCode = reviewStatusCode(file.status);
    final statusTone = reviewStatusBadgeTone(file.status);

    final baseSemantic = file.oldPath != null
        ? l10n.chatReviewRenamedLabel(file.path, file.oldPath!)
        : l10n.chatReviewFileSemanticLabel(file.path, statusWord);
    final countSemantic = file.isBinary
        ? l10n.chatReviewBadgeBinary
        : file.statsTruncated
        ? ''
        : l10n.chatReviewFileCountsSemantic(file.addedLines, file.removedLines);
    final fullSemantic = countSemantic.isEmpty
        ? baseSemantic
        : '$baseSemantic, $countSemantic';

    final Widget trailing;
    if (file.isBinary) {
      trailing = HiveBadge(label: l10n.chatReviewBadgeBinary);
    } else if (file.statsTruncated) {
      trailing = Text(
        l10n.chatReviewStatsUnavailable,
        style: typography.mono.copyWith(color: colors.onSurfaceMuted),
      );
    } else {
      trailing = Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (file.addedLines > 0)
            Text(
              '+${file.addedLines}',
              style: typography.mono.copyWith(color: diffColors.addedText),
            ),
          if (file.addedLines > 0 && file.removedLines > 0)
            SizedBox(width: spacing.spaceHalf),
          if (file.removedLines > 0)
            Text(
              '-${file.removedLines}',
              style: typography.mono.copyWith(color: diffColors.removedText),
            ),
        ],
      );
    }

    return HiveTooltip(
      message: file.oldPath != null
          ? '${file.oldPath} → ${file.path} ($statusWord)'
          : '${file.path} ($statusWord)',
      child: HiveTreeItem(
        key: ValueKey<String>('review_file:${file.path}'),
        label: leaf.name,
        subtitle: file.oldPath != null
            ? l10n.chatReviewRenamedFrom(file.oldPath!)
            : null,
        indentLevel: leaf.depth,
        selected: selected,
        semanticLabel: fullSemantic,
        leading: HiveBadge(
          label: statusCode,
          tone: statusTone,
          semanticLabel: statusWord,
        ),
        trailing: trailing,
        onPressed: onPressed,
      ),
    );
  }
}
