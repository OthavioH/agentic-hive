import 'dart:async';
import 'dart:convert';

import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_widgetbook/src/showcase.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgetbook/widgetbook.dart';

void _noop() {}

/// The text input states shown for `HiveTextField` and `HiveTextArea`.
enum _InputState {
  resting('Default', <WidgetState>{}),
  hovered('Hovered', <WidgetState>{WidgetState.hovered}),
  focused('Focused', <WidgetState>{WidgetState.focused}),
  error('Error', <WidgetState>{}),
  disabled('Disabled', <WidgetState>{});

  new(this.label, this.states);

  final String label;
  final Set<WidgetState> states;
}

Widget _inputWidth(BuildContext context, Widget child) =>
    SizedBox(width: context.hiveSpacing.space8 * 6, child: child);

/// `HiveTextField`: every state, filled, helper, search and playground.
WidgetbookComponent textFieldComponent() {
  return WidgetbookComponent(
    name: 'HiveTextField',
    useCases: <WidgetbookUseCase>[
      for (final state in _InputState.values)
        WidgetbookUseCase(
          name: state.label,
          builder: (context) => UseCaseFrame(
            child: _inputWidth(
              context,
              StatesPreview(
                states: state.states,
                builder: (controller) => HiveTextField(
                  label: 'Name',
                  hintText: 'Code reviewer',
                  helperText: 'Shown in the agent list and the editor.',
                  errorText: state == _InputState.error
                      ? 'Name is required'
                      : null,
                  enabled: state != _InputState.disabled,
                  statesController: controller,
                ),
              ),
            ),
          ),
        ),
      WidgetbookUseCase(
        name: 'Filled',
        builder: (context) =>
            UseCaseFrame(child: _inputWidth(context, const _FilledField())),
      ),
      WidgetbookUseCase(
        name: 'Search input',
        builder: (context) => UseCaseFrame(
          child: _inputWidth(
            context,
            const HiveTextField(
              semanticLabel: 'Search agents',
              hintText: 'Search by id, name, description or tag',
              leadingIcon: HiveIcons.search,
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Playground',
        builder: (context) => UseCaseFrame(
          child: _inputWidth(
            context,
            HiveTextField(
              label: context.knobs.string(label: 'Label', initialValue: 'Id'),
              hintText: context.knobs.string(
                label: 'Hint',
                initialValue: 'code-reviewer',
              ),
              helperText: context.knobs.stringOrNull(
                label: 'Helper',
                initialValue: 'Lowercase letters, digits, - and _',
              ),
              errorText: context.knobs.stringOrNull(label: 'Error'),
              enabled: context.knobs.boolean(
                label: 'Enabled',
                initialValue: true,
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

class _FilledField extends StatefulWidget {
  const new();

  @override
  State<_FilledField> createState() => _FilledFieldState();
}

class _FilledFieldState extends State<_FilledField> {
  final TextEditingController _controller = TextEditingController(
    text: 'Release checklist reviewer for the desktop app',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HiveTextField(label: 'Description', controller: _controller);
  }
}

const String _prompt = '''
# Code reviewer

You review pull requests for the Agentic Hive repository.

## Responsibilities
- Check that `dart analyze --fatal-infos` reports nothing.
- Flag literal colors, spacing and radii outside the design system.
''';

/// `HiveTextArea`: every state, body and mono roles, filled.
WidgetbookComponent textAreaComponent() {
  return WidgetbookComponent(
    name: 'HiveTextArea',
    useCases: <WidgetbookUseCase>[
      for (final state in _InputState.values)
        WidgetbookUseCase(
          name: state.label,
          builder: (context) => UseCaseFrame(
            child: _inputWidth(
              context,
              StatesPreview(
                states: state.states,
                builder: (controller) => HiveTextArea(
                  label: 'Description',
                  hintText: 'What this agent is for and when to pick it',
                  errorText: state == _InputState.error
                      ? 'Description is too long'
                      : null,
                  enabled: state != _InputState.disabled,
                  statesController: controller,
                ),
              ),
            ),
          ),
        ),
      WidgetbookUseCase(
        name: 'Mono prompt (filled)',
        builder: (context) =>
            UseCaseFrame(child: _inputWidth(context, const _PromptArea())),
      ),
    ],
  );
}

class _PromptArea extends StatefulWidget {
  const new();

  @override
  State<_PromptArea> createState() => _PromptAreaState();
}

class _PromptAreaState extends State<_PromptArea> {
  final TextEditingController _controller = TextEditingController(
    text: _prompt,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HiveTextArea(
      label: 'Prompt',
      mono: true,
      minLines: 8,
      maxLines: 12,
      controller: _controller,
    );
  }
}

/// `HiveChip`: removable and filter variants in every state.
WidgetbookComponent chipComponent() {
  return WidgetbookComponent(
    name: 'HiveChip',
    useCases: <WidgetbookUseCase>[
      for (final state in PreviewState.values)
        WidgetbookUseCase(
          name: 'Removable · ${state.label}',
          builder: (context) => UseCaseFrame(
            child: StatesPreview(
              states: state.states,
              builder: (controller) => HiveChip.removable(
                label: 'flutter-validation',
                removeSemanticLabel: 'Remove skill flutter-validation',
                removeStatesController: controller,
                onRemoved: state.isDisabled ? null : _noop,
              ),
            ),
          ),
        ),
      for (final selected in <bool>[false, true])
        for (final state in PreviewState.values)
          WidgetbookUseCase(
            name:
                'Filter · ${selected ? 'Selected' : 'Unselected'} · '
                '${state.label}',
            builder: (context) => UseCaseFrame(
              child: StatesPreview(
                states: state.states,
                builder: (controller) => HiveChip.filter(
                  label: 'backend',
                  selected: selected,
                  statesController: controller,
                  onSelected: state.isDisabled ? null : (_) {},
                ),
              ),
            ),
          ),
      WidgetbookUseCase(
        name: 'Tag editor',
        builder: (context) => const UseCaseFrame(child: _TagEditor()),
      ),
      WidgetbookUseCase(
        name: 'Tag filter row',
        builder: (context) => const UseCaseFrame(child: _TagFilters()),
      ),
      WidgetbookUseCase(
        name: 'Read-only · Default',
        builder: (context) => const UseCaseFrame(
          child: HiveChip.readOnly(label: 'login-mockup.png · 248 KB'),
        ),
      ),
      WidgetbookUseCase(
        name: 'Read-only · Removed',
        builder: (context) => const UseCaseFrame(
          child: HiveChip.readOnly(
            label: 'login-mockup.png · 248 KB',
            removed: true,
            semanticLabel: 'login-mockup.png, 248 KB, removed',
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Read-only · Long label',
        builder: (context) => UseCaseFrame(
          child: SizedBox(
            width: context.hiveSpacing.space8 * 3,
            child: const HiveChip.readOnly(
              label:
                  'Pasted image 1 - '
                  'checkout-flow-error-state-dark-theme.png · 1.2 MB',
              removed: true,
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Attachment list',
        builder: (context) => UseCaseFrame(
          child: Wrap(
            spacing: context.hiveSpacing.space1,
            runSpacing: context.hiveSpacing.space1,
            children: const <Widget>[
              HiveChip.readOnly(
                label: 'login-mockup.png · 248 KB',
                removed: true,
                semanticLabel: 'login-mockup.png, 248 KB, removed',
              ),
              HiveChip.readOnly(
                label: 'error-state.png · 112 KB',
                removed: true,
                semanticLabel: 'error-state.png, 112 KB, removed',
              ),
              HiveChip.readOnly(
                label: 'trace-log.txt · 18 KB',
                removed: true,
                semanticLabel: 'trace-log.txt, 18 KB, removed',
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

class _TagEditor extends StatefulWidget {
  const new();

  @override
  State<_TagEditor> createState() => _TagEditorState();
}

class _TagEditorState extends State<_TagEditor> {
  final List<String> _tags = <String>[
    'review',
    'dart',
    'design-system',
    'release-checklist-for-desktop-builds',
  ];

  @override
  Widget build(BuildContext context) {
    final spacing = context.hiveSpacing;
    return SizedBox(
      width: spacing.space8 * 6,
      child: Wrap(
        spacing: spacing.space1,
        runSpacing: spacing.space1,
        children: <Widget>[
          for (final tag in _tags)
            HiveChip.removable(
              label: tag,
              removeSemanticLabel: 'Remove tag $tag',
              onRemoved: () => setState(() => _tags.remove(tag)),
            ),
        ],
      ),
    );
  }
}

class _TagFilters extends StatefulWidget {
  const new();

  @override
  State<_TagFilters> createState() => _TagFiltersState();
}

class _TagFiltersState extends State<_TagFilters> {
  static const List<String> _all = <String>[
    'review',
    'backend',
    'frontend',
    'docs',
    'release',
  ];
  final Set<String> _selected = <String>{'backend'};

  @override
  Widget build(BuildContext context) {
    final spacing = context.hiveSpacing;
    return Wrap(
      spacing: spacing.space1,
      runSpacing: spacing.space1,
      children: <Widget>[
        for (final tag in _all)
          HiveChip.filter(
            label: tag,
            selected: _selected.contains(tag),
            onSelected: (on) =>
                setState(() => on ? _selected.add(tag) : _selected.remove(tag)),
          ),
      ],
    );
  }
}

const List<HiveSegment<String>> _promptViews = <HiveSegment<String>>[
  HiveSegment<String>(value: 'raw', label: 'Raw', icon: HiveIcons.edit),
  HiveSegment<String>(value: 'preview', label: 'Preview', icon: HiveIcons.runs),
];

/// `HiveSegmentedControl`: interactive, every segment state, disabled.
WidgetbookComponent segmentedControlComponent() {
  return WidgetbookComponent(
    name: 'HiveSegmentedControl',
    useCases: <WidgetbookUseCase>[
      WidgetbookUseCase(
        name: 'Interactive',
        builder: (context) => const UseCaseFrame(child: _PromptViewToggle()),
      ),
      for (final state in PreviewState.values)
        if (!state.isDisabled)
          WidgetbookUseCase(
            name: 'Unselected segment · ${state.label}',
            builder: (context) => UseCaseFrame(
              child: StatesPreview(
                states: state.states,
                builder: (controller) => HiveSegmentedControl<String>(
                  segments: _promptViews,
                  selected: 'raw',
                  semanticLabel: 'Prompt view',
                  statesControllers: <int, WidgetStatesController>{
                    1: controller,
                  },
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
      WidgetbookUseCase(
        name: 'Text only',
        builder: (context) => UseCaseFrame(
          child: HiveSegmentedControl<String>(
            segments: const <HiveSegment<String>>[
              HiveSegment<String>(value: 'all', label: 'All'),
              HiveSegment<String>(value: 'valid', label: 'Valid'),
              HiveSegment<String>(value: 'errors', label: 'With errors'),
            ],
            selected: 'all',
            semanticLabel: 'Agent filter',
            onChanged: (_) {},
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Disabled',
        builder: (context) => const UseCaseFrame(
          child: HiveSegmentedControl<String>(
            segments: _promptViews,
            selected: 'raw',
            semanticLabel: 'Prompt view',
            onChanged: null,
          ),
        ),
      ),
    ],
  );
}

class _PromptViewToggle extends StatefulWidget {
  const new();

  @override
  State<_PromptViewToggle> createState() => _PromptViewToggleState();
}

class _PromptViewToggleState extends State<_PromptViewToggle> {
  String _view = 'raw';

  @override
  Widget build(BuildContext context) {
    return HiveSegmentedControl<String>(
      segments: _promptViews,
      selected: _view,
      semanticLabel: 'Prompt view',
      onChanged: (value) => setState(() => _view = value),
    );
  }
}

List<Widget> _composerToolbar() => <Widget>[
  const HiveTooltip(
    message: 'Attach files',
    child: HiveIconButton(
      icon: HiveIcons.add,
      semanticLabel: 'Attach files',
      variant: HiveButtonVariant.secondary,
      size: HiveButtonSize.small,
      onPressed: _noop,
    ),
  ),
  const HiveToolChip(
    label: 'Opus 4.6',
    semanticLabel: 'Model settings',
    icon: HiveIcons.harnessClaudeCode,
    capped: false,
    onPressed: _noop,
  ),
  const HiveToolbarCollapsible(
    child: HiveToolChip(
      label: 'High',
      semanticLabel: 'Effort',
      tooltip: 'Effort',
      icon: HiveIcons.effort,
      onPressed: _noop,
    ),
  ),
  const HiveToolbarCollapsible(
    child: HiveToolChip(
      label: 'Agent',
      semanticLabel: 'Agent',
      tooltip: 'Agent',
      icon: HiveIcons.agents,
      onPressed: _noop,
    ),
  ),
  const HiveToolChip(
    label: 'agentic-hive',
    semanticLabel: 'Workspace',
    icon: HiveIcons.folder,
    onPressed: _noop,
  ),
];

/// `HiveAttachmentCard`: each kind, removable and read-only, plus the image
/// loading and broken states.
WidgetbookComponent attachmentCardComponent() {
  WidgetbookUseCase useCase(String name, HiveAttachmentCard card) =>
      WidgetbookUseCase(
        name: name,
        builder: (context) => UseCaseFrame(child: card),
      );
  return WidgetbookComponent(
    name: 'HiveAttachmentCard',
    useCases: <WidgetbookUseCase>[
      useCase(
        'Image · Removable',
        HiveAttachmentCard.image(
          fileName: 'login-mockup.png',
          image: sampleAttachmentImage,
          removeSemanticLabel: 'Remove login-mockup.png',
          onRemoved: _noop,
        ),
      ),
      useCase(
        'Image · Read-only',
        HiveAttachmentCard.image(
          fileName: 'login-mockup.png',
          image: sampleAttachmentImage,
        ),
      ),
      useCase(
        'Image · Loading',
        const HiveAttachmentCard.image(
          fileName: 'login-mockup.png',
          image: _LoadingImage(),
        ),
      ),
      useCase(
        'Image · Broken',
        HiveAttachmentCard.image(
          fileName: 'login-mockup.png',
          image: MemoryImage(Uint8List.fromList(<int>[0])),
          removeSemanticLabel: 'Remove login-mockup.png',
          onRemoved: _noop,
        ),
      ),
      useCase(
        'Video · Removable',
        const HiveAttachmentCard.video(
          fileName: 'login-bug.mp4',
          removeSemanticLabel: 'Remove login-bug.mp4',
          onRemoved: _noop,
        ),
      ),
      useCase(
        'Video · Read-only',
        const HiveAttachmentCard.video(fileName: 'login-bug.mp4'),
      ),
      useCase(
        'File · Removable',
        const HiveAttachmentCard.file(
          fileName: 'spec.md',
          removeSemanticLabel: 'Remove spec.md',
          onRemoved: _noop,
        ),
      ),
      useCase(
        'File · Read-only',
        const HiveAttachmentCard.file(fileName: 'spec.md'),
      ),
      useCase(
        'File · Long name',
        const HiveAttachmentCard.file(
          fileName: 'release-readiness-checklist-2026-12-final.pdf',
          removeSemanticLabel:
              'Remove release-readiness-checklist-2026-12-final.pdf',
          onRemoved: _noop,
        ),
      ),
    ],
  );
}

/// An image that never finishes loading.
class _LoadingImage extends ImageProvider<_LoadingImage> {
  const new();

  @override
  Future<_LoadingImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_LoadingImage>(this);

  @override
  ImageStreamCompleter loadImage(
    _LoadingImage key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(Completer<ImageInfo>().future);
}

/// A small login form mockup.
final ImageProvider sampleAttachmentImage = MemoryImage(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAJAAAABgAgMAAACPuhMyAAAADFBMVEX29/cfJiLG707IzcpU'
    '1JBVAAAAQ0lEQVR42mMMZSAMmBhGFY0qGgWDEjAimOh5+fWB0ZQ5CsgF/7GAA6PF4WgaH01P'
    'o+lpWNWcq7BIXmsYTSqjyXfIAwA9nC4XMZP9/wAAAABJRU5ErkJggg==',
  ),
);

/// `HiveChatComposer`: empty, ready, narrow, attachments, sending, stop,
/// stopping, offline, 1.5x text scale, and interactive states.
WidgetbookComponent chatComposerComponent() {
  return WidgetbookComponent(
    name: 'HiveChatComposer',
    useCases: <WidgetbookUseCase>[
      WidgetbookUseCase(
        name: 'Composer · Empty',
        builder: (context) => UseCaseFrame(
          child: _StaticComposer(
            hintText: 'Ask anything…',
            toolbar: _composerToolbar(),
            action: const HiveChatComposerSend(
              semanticLabel: 'Send',
              tooltip: 'Send message',
              disabledReason: 'Type a message to send',
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Composer · Ready',
        builder: (context) => UseCaseFrame(
          child: _StaticComposer(
            initialText: 'Explain the graph engine checkpoint flow.',
            hintText: 'Ask anything…',
            toolbar: _composerToolbar(),
            action: const HiveChatComposerSend(
              semanticLabel: 'Send',
              tooltip: 'Send message',
              onPressed: _noop,
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Composer · Narrow',
        builder: (context) => UseCaseFrame(
          child: SizedBox(
            width: context.hiveSpacing.space8 * 6,
            child: _StaticComposer(
              hintText: 'Ask anything…',
              toolbar: _composerToolbar(),
              action: const HiveChatComposerSend(
                semanticLabel: 'Send',
                tooltip: 'Send message',
                onPressed: _noop,
              ),
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Composer · Attachments',
        builder: (context) => UseCaseFrame(
          child: _StaticComposer(
            initialText: 'Review the login flow against the spec.',
            hintText: 'Reply…',
            attachments: <HiveAttachmentCard>[
              HiveAttachmentCard.image(
                fileName: 'login-mockup.png',
                image: sampleAttachmentImage,
                removeSemanticLabel: 'Remove login-mockup.png',
                onRemoved: _noop,
              ),
              const HiveAttachmentCard.video(
                fileName: 'login-bug.mp4',
                removeSemanticLabel: 'Remove login-bug.mp4',
                onRemoved: _noop,
              ),
              const HiveAttachmentCard.file(
                fileName: 'spec.md',
                removeSemanticLabel: 'Remove spec.md',
                onRemoved: _noop,
              ),
            ],
            toolbar: _composerToolbar(),
            action: const HiveChatComposerSend(
              semanticLabel: 'Send',
              tooltip: 'Send message',
              onPressed: _noop,
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Composer · Sending',
        builder: (context) => UseCaseFrame(
          child: _StaticComposer(
            initialText: 'Summarize the changes in this branch.',
            enabled: false,
            toolbar: _composerToolbar(),
            action: const HiveChatComposerSend(
              semanticLabel: 'Send',
              tooltip: 'Send message',
              onPressed: _noop,
              busy: true,
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Composer · Stop (streaming)',
        builder: (context) => UseCaseFrame(
          child: _StaticComposer(
            hintText: 'Reply…',
            toolbar: _composerToolbar(),
            action: const HiveChatComposerStop(
              semanticLabel: 'Stop',
              tooltip: 'Stop response',
              onPressed: _noop,
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Composer · Stopping',
        builder: (context) => UseCaseFrame(
          child: _StaticComposer(
            hintText: 'Reply…',
            toolbar: _composerToolbar(),
            action: const HiveChatComposerStop(
              semanticLabel: 'Stop',
              tooltip: 'Stop response',
              onPressed: _noop,
              busy: true,
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Composer · Offline',
        builder: (context) => UseCaseFrame(
          child: _StaticComposer(
            hintText: 'Ask anything…',
            toolbar: _composerToolbar(),
            action: const HiveChatComposerSend(
              semanticLabel: 'Send',
              tooltip: 'Send message',
              disabledReason: 'Backend offline…',
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Composer · 1.5× text',
        builder: (context) => UseCaseFrame(
          child: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.5)),
            child: _StaticComposer(
              hintText: 'Ask anything…',
              toolbar: _composerToolbar(),
              action: const HiveChatComposerSend(
                semanticLabel: 'Send',
                tooltip: 'Send message',
                onPressed: _noop,
              ),
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Composer · With workspace row',
        builder: (context) => UseCaseFrame(
          child: _StaticComposer(
            hintText: 'Ask anything…',
            toolbar: _composerToolbar().take(4).toList(),
            footer: const HiveWorkspaceRow(
              leading: HiveWorkspaceButton(
                workspaceIcon: HiveIcons.folder,
                workspaceName: 'agentic-hive',
                branch: 'feat/workspace-row',
                branchDetail: 'from main',
                semanticLabel: 'Workspace',
                onPressed: _noop,
              ),
              path: '/Users/developer/src/agentic-hive',
            ),
            action: const HiveChatComposerSend(
              semanticLabel: 'Send',
              tooltip: 'Send message',
              onPressed: _noop,
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Composer · Interactive',
        builder: (context) => const UseCaseFrame(child: _InteractiveComposer()),
      ),
    ],
  );
}

/// `HiveWorkspaceRow`: git, new worktree, non-git, global, read-only, and
/// narrow truncated states.
WidgetbookComponent workspaceRowComponent() {
  return WidgetbookComponent(
    name: 'HiveWorkspaceRow',
    useCases: <WidgetbookUseCase>[
      WidgetbookUseCase(
        name: 'Workspace row · Git',
        builder: (context) => UseCaseFrame(
          child: SizedBox(
            width: context.hiveSpacing.space8 * 10,
            child: const HiveWorkspaceRow(
              leading: HiveWorkspaceButton(
                workspaceIcon: HiveIcons.folder,
                workspaceName: 'agentic-hive',
                branch: 'main',
                semanticLabel: 'Workspace',
                onPressed: _noop,
              ),
              path: '/Users/developer/src/agentic-hive',
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Workspace row · New worktree',
        builder: (context) => UseCaseFrame(
          child: SizedBox(
            width: context.hiveSpacing.space8 * 10,
            child: const HiveWorkspaceRow(
              leading: HiveWorkspaceButton(
                workspaceIcon: HiveIcons.folder,
                workspaceName: 'agentic-hive',
                branch: 'feat/workspace-row',
                branchDetail: 'from main',
                semanticLabel: 'Workspace',
                onPressed: _noop,
              ),
              path: '/Users/developer/src/agentic-hive',
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Workspace row · No git',
        builder: (context) => UseCaseFrame(
          child: SizedBox(
            width: context.hiveSpacing.space8 * 10,
            child: const HiveWorkspaceRow(
              leading: HiveWorkspaceButton(
                workspaceIcon: HiveIcons.folder,
                workspaceName: 'notes',
                semanticLabel: 'Workspace',
                onPressed: _noop,
              ),
              path: '/Users/developer/Documents/notes',
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Workspace row · Global',
        builder: (context) => UseCaseFrame(
          child: SizedBox(
            width: context.hiveSpacing.space8 * 10,
            child: const HiveWorkspaceRow(
              leading: HiveWorkspaceButton(
                workspaceIcon: HiveIcons.global,
                workspaceName: 'Global',
                semanticLabel: 'Workspace',
                onPressed: _noop,
              ),
              path: 'No repository',
            ),
          ),
        ),
      ),
      WidgetbookUseCase(
        name: 'Workspace row · Read-only long path',
        builder: (context) => UseCaseFrame(
          child: SizedBox(
            width: context.hiveSpacing.space8 * 6,
            child: const HiveWorkspaceRow(
              leading: HiveWorkspaceButton(
                workspaceIcon: HiveIcons.folder,
                workspaceName: 'agentic-hive',
                branch: 'main',
                semanticLabel: 'A chat stays in its folder',
                tooltip: 'A chat stays in its folder',
              ),
              path:
                  '/Users/developer/work/organizations/acme/projects/'
                  'agentic-hive',
            ),
          ),
        ),
      ),
    ],
  );
}

class _StaticComposer extends StatefulWidget {
  const new({
    required this.action,
    this.initialText = '',
    this.hintText,
    this.enabled = true,
    this.attachments = const <HiveAttachmentCard>[],
    this.toolbar = const <Widget>[],
    this.footer,
  });

  final String initialText;
  final String? hintText;
  final bool enabled;
  final List<HiveAttachmentCard> attachments;
  final List<Widget> toolbar;
  final Widget? footer;
  final HiveChatComposerAction action;

  @override
  State<_StaticComposer> createState() => _StaticComposerState();
}

class _StaticComposerState extends State<_StaticComposer> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialText);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HiveChatComposer(
      controller: _controller,
      semanticLabel: 'Message input',
      hintText: widget.hintText,
      enabled: widget.enabled,
      attachments: widget.attachments,
      toolbar: widget.toolbar,
      footer: widget.footer,
      action: widget.action,
    );
  }
}

enum _ComposerPhase { idle, sending, streaming }

class _InteractiveComposer extends StatefulWidget {
  const new();

  @override
  State<_InteractiveComposer> createState() => _InteractiveComposerState();
}

class _InteractiveComposerState extends State<_InteractiveComposer> {
  final TextEditingController _controller = TextEditingController();
  _ComposerPhase _phase = _ComposerPhase.idle;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_onTextChanged)
      ..dispose();
    super.dispose();
  }

  void _onTextChanged() => setState(() {});

  Future<void> _send() async {
    setState(() => _phase = _ComposerPhase.sending);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;
    _controller.clear();
    setState(() => _phase = _ComposerPhase.streaming);
  }

  void _stop() => setState(() => _phase = _ComposerPhase.idle);

  @override
  Widget build(BuildContext context) {
    final canSend = _controller.text.trim().isNotEmpty;
    final HiveChatComposerAction action;
    switch (_phase) {
      case _ComposerPhase.idle:
        action = HiveChatComposerSend(
          semanticLabel: 'Send',
          tooltip: 'Send message',
          onPressed: canSend ? _send : null,
          disabledReason: 'Type a message to send',
        );
      case _ComposerPhase.sending:
        action = HiveChatComposerSend(
          semanticLabel: 'Send',
          tooltip: 'Send message',
          onPressed: _send,
          busy: true,
        );
      case _ComposerPhase.streaming:
        action = HiveChatComposerStop(
          semanticLabel: 'Stop',
          tooltip: 'Stop response',
          onPressed: _stop,
        );
    }

    return HiveChatComposer(
      controller: _controller,
      semanticLabel: 'Message input',
      hintText: _phase == _ComposerPhase.streaming ? 'Reply…' : 'Ask anything…',
      enabled: _phase != _ComposerPhase.sending,
      toolbar: _composerToolbar(),
      action: action,
    );
  }
}
