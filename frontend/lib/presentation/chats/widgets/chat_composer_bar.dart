import 'dart:async';

import 'package:agentic_hive_frontend/domain/chats/chat_attachment_drafts.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_mention_query.dart';
import 'package:agentic_hive_frontend/domain/chats/chat_slash_command.dart';
import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_commands_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_composer_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_mentions_controller.dart';
import 'package:agentic_hive_frontend/presentation/chats/controllers/chat_options_provider.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/chat_model_settings_menu.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_agent_menu.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_attach_button.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_attachment_cards.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_attachment_error_banner.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_attachment_input.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_composer_action.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_effort_menu.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_mention_chips.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_mention_menu.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_model_catalog_view.dart';
import 'package:agentic_hive_frontend/presentation/chats/widgets/composer/chat_slash_command_menu.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Takes a message from the composer and returns whether it was accepted.
typedef ChatMessageSubmit = Future<bool> Function(
  String text,
  List<ChatAttachmentDraft> attachments,
);

/// Unified chat composer built on [HiveChatComposer] with attachment cards,
/// attachment error banner, toolbar menus, slash commands, keyboard shortcuts,
/// and Send/Stop.
class ChatComposerBar extends ConsumerStatefulWidget {
  /// Creates a [ChatComposerBar].
  const new({
    required this.chatKey,
    required this.workspaceId,
    required this.harnessId,
    required this.model,
    required this.effort,
    required this.agentId,
    required this.fullPermissions,
    required this.locked,
    required this.isTurnActive,
    required this.isSending,
    required this.isStopping,
    required this.offline,
    required this.readOnly,
    required this.hintText,
    required this.onHarnessChanged,
    required this.onModelEffortChanged,
    required this.onAgentChanged,
    required this.onFullPermissionsChanged,
    required this.onSend,
    required this.onStop,
    this.chatId,
    this.worktreeId,
    this.workspaceRow,
    this.onNewChat,
    this.onOpenMcp,
    this.onOpenSkills,
    this.onOpenChanges,
    this.onSteer,
    this.onQueue,
    this.steeringSupported = false,
    this.queueing = false,
    this.reviewCommentCards = const <HiveAttachmentCard>[],
    this.enabled = true,
    super.key,
  });

  /// Key for [chatComposerControllerProvider] (chat id or `'new'`).
  final String chatKey;

  /// Active chat id when chatting in an existing chat; `null` for New Chat.
  final String? chatId;

  /// Optional worktree id selected on New Chat for `@` mention search.
  final String? worktreeId;

  /// Workspace id for scoping agents.
  final String? workspaceId;

  /// Selected harness id.
  final HarnessId? harnessId;

  /// Selected model id.
  final String? model;

  /// Selected effort level.
  final String? effort;

  /// Selected agent id.
  final String? agentId;

  /// Whether full permissions are enabled.
  final bool fullPermissions;

  /// Whether a turn is running or a send is in flight.
  final bool locked;

  /// Whether a turn is currently running or waiting.
  final bool isTurnActive;

  /// Whether a send call is in flight.
  final bool isSending;

  /// Whether a stop call is in flight.
  final bool isStopping;

  /// Whether the backend WebSocket is disconnected.
  final bool offline;

  /// Whether the chat folder is missing (read-only).
  final bool readOnly;

  /// Placeholder text shown in the composer input.
  final String hintText;

  /// Optional borderless workspace row rendered below the composer card.
  final Widget? workspaceRow;

  /// Called when `/new` is invoked.
  final VoidCallback? onNewChat;

  /// Called when `/mcp` is invoked (wired in `#608`).
  final VoidCallback? onOpenMcp;

  /// Called when `/skills` is invoked (wired in `#611`).
  final VoidCallback? onOpenSkills;

  /// Called when `/changes` is invoked (wired in `#616`).
  final VoidCallback? onOpenChanges;

  /// Whether the composer and toolbar controls are enabled.
  final bool enabled;

  /// Called when the user selects a harness.
  final ValueChanged<HarnessId?> onHarnessChanged;

  /// Called when the user updates model or effort.
  final void Function(String? model, String? effort) onModelEffortChanged;

  /// Called when the user selects an agent.
  final ValueChanged<String?> onAgentChanged;

  /// Called when the user toggles full permissions.
  final ValueChanged<bool> onFullPermissionsChanged;

  /// Called with the message text and staged attachments when sending. Returns
  /// whether the message was taken; otherwise it goes back into the draft.
  final ChatMessageSubmit onSend;

  /// Called like [onSend] by Enter while [isTurnActive] and
  /// [steeringSupported].
  final ChatMessageSubmit? onSteer;

  /// Called like [onSend] by Ctrl+Enter or Cmd+Enter while [queueing], or by
  /// Enter while [isTurnActive] and not [steeringSupported].
  final ChatMessageSubmit? onQueue;

  /// Whether the active harness supports steering the running turn.
  final bool steeringSupported;

  /// Whether a new message has to wait: a turn is running, a message is being
  /// sent, or others are queued.
  final bool queueing;

  /// Called when clicking Stop while a turn is active.
  final VoidCallback onStop;

  /// Unsent review comments, which go with the next message.
  final List<HiveAttachmentCard> reviewCommentCards;

  @override
  ConsumerState<ChatComposerBar> createState() => _ChatComposerBarState();
}

class _ChatComposerBarState extends ConsumerState<ChatComposerBar>
    with ChatAttachmentInput {
  final TextEditingController _textController = TextEditingController();
  final MenuController _modelMenuController = MenuController();
  final MenuController _effortMenuController = MenuController();
  final MenuController _agentMenuController = MenuController();

  int _selectedCommandIndex = 0;
  String? _lastSlashQuery;
  String? _dismissedText;

  int _selectedMentionIndex = 0;
  String _debouncedMentionQuery = '';
  String? _lastMentionQuery;
  String? _dismissedMentionText;
  Timer? _mentionDebounce;

  // Snapshot kept in sync during build so keyboard handlers act on the exact
  // menu entries visible on screen.
  bool _slashMenuOpen = false;
  bool _mentionMenuOpen = false;
  ChatMentionQuery? _activeMentionToken;
  List<ChatMentionCandidate> _mentionItems = const <ChatMentionCandidate>[];
  List<ChatMentionCandidate> _lastNonEmptyMentionItems =
      const <ChatMentionCandidate>[];
  SlashMenuGroups _slashGroups = const SlashMenuGroups(
    hive: <HiveSlashMenuEntry>[],
    skills: <CommandSlashMenuEntry>[],
    harness: <CommandSlashMenuEntry>[],
  );
  Map<HiveSlashCommandId, VoidCallback> _hiveActions =
      const <HiveSlashCommandId, VoidCallback>{};

  @override
  late final FocusNode inputFocusNode = FocusNode(
    onKeyEvent: _handleInputKeyEvent,
  );

  @override
  void initState() {
    super.initState();
    _textController.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _mentionDebounce?.cancel();
    _textController
      ..removeListener(_onTextChanged)
      ..dispose();
    inputFocusNode.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    final text = _textController.text;
    if (_dismissedText != null && text != _dismissedText) {
      _dismissedText = null;
    }
    if (_dismissedMentionText != null && text != _dismissedMentionText) {
      _dismissedMentionText = null;
    }
    final query = _currentSlashQuery();
    if (query != _lastSlashQuery) {
      _lastSlashQuery = query;
      _selectedCommandIndex = 0;
    }
    final mention = _currentMentionQuery();
    final mentionQuery = mention?.query;
    if (mentionQuery != _lastMentionQuery) {
      _lastMentionQuery = mentionQuery;
      _selectedMentionIndex = 0;
      _mentionDebounce?.cancel();
      if (mentionQuery == null || mentionQuery.isEmpty) {
        _debouncedMentionQuery = '';
      } else {
        final debounce = mounted
            ? context.hiveMotion.short
            : HiveMotionTokens.standard.short;
        _mentionDebounce = Timer(debounce, () {
          if (!mounted) return;
          setState(() => _debouncedMentionQuery = mentionQuery);
        });
      }
    }
    if (mounted) setState(() {});
  }

  String? _currentSlashQuery() {
    if (!widget.enabled || widget.readOnly) return null;
    final value = _textController.value;
    if (value.composing.isValid) return null;
    final selection = value.selection;
    final cursor = selection.isValid && selection.isCollapsed
        ? selection.baseOffset
        : value.text.length;
    return extractSlashQuery(value.text, cursor);
  }

  ChatMentionQuery? _currentMentionQuery() {
    if (!widget.enabled || widget.readOnly) return null;
    final value = _textController.value;
    if (value.composing.isValid) return null;
    final selection = value.selection;
    final cursor = selection.isValid && selection.isCollapsed
        ? selection.baseOffset
        : value.text.length;
    return extractMentionQuery(value.text, cursor);
  }

  void _openMenuAfterClear(MenuController controller) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!controller.isOpen) controller.open();
    });
  }

  Map<HiveSlashCommandId, VoidCallback> _buildHiveActions({
    required bool hasEffortMenu,
  }) => <HiveSlashCommandId, VoidCallback>{
    HiveSlashCommandId.mcp: ?widget.onOpenMcp,
    HiveSlashCommandId.skills: ?widget.onOpenSkills,
    HiveSlashCommandId.model: () => _openMenuAfterClear(_modelMenuController),
    if (hasEffortMenu)
      HiveSlashCommandId.effort: () =>
          _openMenuAfterClear(_effortMenuController),
    HiveSlashCommandId.agent: () => _openMenuAfterClear(_agentMenuController),
    HiveSlashCommandId.newChat: ?widget.onNewChat,
    HiveSlashCommandId.changes: ?widget.onOpenChanges,
  };

  bool get _canSendNow =>
      widget.enabled &&
      !widget.isTurnActive &&
      !widget.isSending &&
      !widget.offline &&
      !widget.readOnly;

  void _activateCommand(SlashMenuEntry entry, {required bool completeOnly}) {
    switch (entry) {
      case HiveSlashMenuEntry(:final spec):
        if (completeOnly) {
          final text = entry.displayLabel;
          _dismissedText = text;
          _textController.value = TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          );
          return;
        }
        _runHiveCommand(spec.id);
      case CommandSlashMenuEntry(:final command):
        final hasHint =
            command.inputHint != null && command.inputHint!.isNotEmpty;
        if (completeOnly || hasHint || !_canSendNow) {
          final text = '${slashCommandText(command)} ';
          _dismissedText = text;
          _textController.value = TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          );
          inputFocusNode.requestFocus();
          return;
        }
        _dismissedText = null;
        _selectedCommandIndex = 0;
        unawaited(_submit(widget.onSend, slashCommandText(command)));
    }
  }

  /// Empties the draft and hands [text] and the attachments to [take], putting
  /// them back before anything typed meanwhile when they were not accepted.
  Future<void> _submit(ChatMessageSubmit take, String text) async {
    final chatKey = widget.chatKey;
    final composer = chatComposerControllerProvider(chatKey);
    final attachments = List<ChatAttachmentDraft>.of(
      ref.read(composer).attachments,
    );
    _textController.clear();
    ref.read(composer.notifier).clear();
    final accepted = await take(text, attachments);
    if (accepted || !mounted || widget.chatKey != chatKey) return;
    final typed = _textController.text;
    final restored = <String>[
      text,
      typed,
    ].where((t) => t.isNotEmpty).join('\n');
    _textController.value = TextEditingValue(
      text: restored,
      selection: TextSelection.collapsed(offset: restored.length),
    );
    ref.read(composer.notifier).setAttachments(<ChatAttachmentDraft>[
      ...attachments,
      ...ref.read(composer).attachments,
    ]);
  }

  void _runHiveCommand(HiveSlashCommandId id) {
    final action = _hiveActions[id];
    if (action == null) return;
    _dismissedText = null;
    _selectedCommandIndex = 0;
    _textController.clear();
    if (id == HiveSlashCommandId.newChat) {
      ref.read(chatComposerControllerProvider(widget.chatKey).notifier).clear();
    }
    action();
  }

  void _moveSelection(int delta) {
    final count = _slashGroups.all.length;
    if (count == 0) return;
    setState(() {
      _selectedCommandIndex = (_selectedCommandIndex + delta) % count;
      if (_selectedCommandIndex < 0) _selectedCommandIndex += count;
    });
  }

  void _moveMentionSelection(int delta) {
    final count = _mentionItems.length;
    if (count == 0) return;
    setState(() {
      _selectedMentionIndex = (_selectedMentionIndex + delta) % count;
      if (_selectedMentionIndex < 0) _selectedMentionIndex += count;
    });
  }

  void _acceptMention(ChatMentionCandidate candidate) {
    final token = _activeMentionToken ?? _currentMentionQuery();
    ref
        .read(chatComposerControllerProvider(widget.chatKey).notifier)
        .addMention(candidate);
    _dismissedMentionText = null;
    _selectedMentionIndex = 0;
    _debouncedMentionQuery = '';
    _lastMentionQuery = null;
    _mentionDebounce?.cancel();
    if (token != null) {
      final updated = removeMentionToken(_textController.text, token);
      _textController.value = TextEditingValue(
        text: updated.text,
        selection: TextSelection.collapsed(offset: updated.cursorOffset),
      );
    }
    inputFocusNode.requestFocus();
  }

  KeyEventResult _handleInputKeyEvent(FocusNode node, KeyEvent event) {
    final isKeyDownOrRepeat = event is KeyDownEvent || event is KeyRepeatEvent;
    if (!isKeyDownOrRepeat) return KeyEventResult.ignored;

    if (_slashMenuOpen) {
      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
        _moveSelection(1);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
        _moveSelection(-1);
        return KeyEventResult.handled;
      }
    } else if (_mentionMenuOpen) {
      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
        _moveMentionSelection(1);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
        _moveMentionSelection(-1);
        return KeyEventResult.handled;
      }
    }

    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    if (_slashMenuOpen) {
      if (event.logicalKey == LogicalKeyboardKey.escape) {
        setState(() => _dismissedText = _textController.text);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.tab) {
        final entries = _slashGroups.all;
        if (entries.isNotEmpty) {
          final index = _selectedCommandIndex.clamp(0, entries.length - 1);
          _activateCommand(entries[index], completeOnly: true);
          return KeyEventResult.handled;
        }
      }
    } else if (_mentionMenuOpen) {
      if (event.logicalKey == LogicalKeyboardKey.escape) {
        setState(() => _dismissedMentionText = _textController.text);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.tab) {
        if (_mentionItems.isNotEmpty) {
          final index = _selectedMentionIndex.clamp(
            0,
            _mentionItems.length - 1,
          );
          _acceptMention(_mentionItems[index]);
          return KeyEventResult.handled;
        }
      }
    }

    final isPaste =
        event.logicalKey == LogicalKeyboardKey.keyV &&
        (HardwareKeyboard.instance.isControlPressed ||
            HardwareKeyboard.instance.isMetaPressed);
    if (isPaste) {
      unawaited(paste());
      return KeyEventResult.handled;
    }

    if (event.logicalKey != LogicalKeyboardKey.enter &&
        event.logicalKey != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    if (HardwareKeyboard.instance.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    if (_textController.value.composing.isValid) {
      return KeyEventResult.ignored;
    }

    if (_slashMenuOpen) {
      final entries = _slashGroups.all;
      if (entries.isNotEmpty) {
        final index = _selectedCommandIndex.clamp(0, entries.length - 1);
        _activateCommand(entries[index], completeOnly: false);
        return KeyEventResult.handled;
      }
    } else if (_mentionMenuOpen) {
      if (_mentionItems.isNotEmpty) {
        final index = _selectedMentionIndex.clamp(0, _mentionItems.length - 1);
        _acceptMention(_mentionItems[index]);
        return KeyEventResult.handled;
      }
    }

    final exactHive = matchExactHiveSlashCommand(
      _textController.text,
      _hiveActions.keys.toSet(),
    );
    if (exactHive != null) {
      _runHiveCommand(exactHive);
      return KeyEventResult.handled;
    }

    _submitIfReady(
      queue:
          HardwareKeyboard.instance.isControlPressed ||
          HardwareKeyboard.instance.isMetaPressed,
    );
    return KeyEventResult.handled;
  }

  void _submitIfReady({bool queue = false}) {
    final exactHive = matchExactHiveSlashCommand(
      _textController.text,
      _hiveActions.keys.toSet(),
    );
    if (exactHive != null) {
      _runHiveCommand(exactHive);
      return;
    }
    final ChatMessageSubmit? target;
    if (queue && widget.queueing && widget.onQueue != null) {
      target = widget.onQueue;
    } else if (widget.isTurnActive) {
      target = widget.steeringSupported && widget.onSteer != null
          ? widget.onSteer
          : widget.onQueue;
    } else {
      target = null;
    }
    final canSubmit = target == null
        ? _canSendNow
        : widget.enabled && !widget.offline && !widget.readOnly;
    if (!canSubmit) return;
    final text = _textController.text;
    final composer = ref.read(chatComposerControllerProvider(widget.chatKey));
    if (text.trim().isEmpty &&
        composer.attachments.isEmpty &&
        composer.mentions.isEmpty &&
        widget.reviewCommentCards.isEmpty) {
      return;
    }
    final composedText = composeMessageWithMentions(text, composer.mentions);
    unawaited(_submit(target ?? widget.onSend, composedText));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spacing = context.hiveSpacing;
    final composer = ref.watch(chatComposerControllerProvider(widget.chatKey));
    final composerNotifier = ref.read(
      chatComposerControllerProvider(widget.chatKey).notifier,
    );

    final options = ref
        .watch(chatOptionsProvider(workspaceId: widget.workspaceId))
        .asData
        ?.value;
    final harnessId = widget.harnessId;
    final effortMenu = harnessId == null
        ? null
        : chatEffortMenu(
            context,
            ref,
            catalogView: ChatModelCatalogView.watch(ref, l10n, harnessId),
            model: widget.model,
            effort: widget.effort,
            locked: widget.locked,
            enabled: widget.enabled,
            onChanged: widget.onModelEffortChanged,
            controller: _effortMenuController,
          );

    _hiveActions = _buildHiveActions(hasEffortMenu: effortMenu != null);

    final slashQuery = _currentSlashQuery();
    final shouldShowMenu =
        slashQuery != null && _dismissedText != _textController.text;
    _slashMenuOpen = shouldShowMenu;

    final commandsAsync = widget.enabled && !widget.readOnly && !widget.offline
        ? ref.watch(
            chatCommandsProvider(
              chatId: widget.chatId,
              harnessId: harnessId,
              workspaceId: widget.workspaceId,
            ),
          )
        : null;
    final availableCommands =
        commandsAsync?.asData?.value ?? const <ChatAvailableCommand>[];
    final commandsLoading = commandsAsync?.isLoading ?? false;

    final groups = shouldShowMenu
        ? buildSlashMenuGroups(
            availableHiveCommands: _hiveActions.keys.toSet(),
            commands: availableCommands,
            query: slashQuery,
            hiveDescription: (id) => hiveSlashCommandDescription(l10n, id),
          )
        : const SlashMenuGroups(
            hive: <HiveSlashMenuEntry>[],
            skills: <CommandSlashMenuEntry>[],
            harness: <CommandSlashMenuEntry>[],
          );
    _slashGroups = groups;

    final entryCount = groups.all.length;
    final clampedIndex = entryCount == 0
        ? 0
        : _selectedCommandIndex.clamp(0, entryCount - 1);

    final mentionToken = shouldShowMenu ? null : _currentMentionQuery();
    final shouldShowMentionMenu =
        mentionToken != null &&
        _dismissedMentionText != _textController.text &&
        !widget.offline;
    _mentionMenuOpen = shouldShowMentionMenu;
    _activeMentionToken = mentionToken;

    final mentionsAsync = shouldShowMentionMenu
        ? ref.watch(
            chatMentionsProvider(
              chatId: widget.chatId,
              workspaceId: widget.workspaceId,
              worktreeId: widget.worktreeId,
              query: _debouncedMentionQuery,
            ),
          )
        : null;
    final fetchedMentionItems = mentionsAsync?.asData?.value.items;
    if (fetchedMentionItems != null) {
      _lastNonEmptyMentionItems = fetchedMentionItems;
    } else if (!shouldShowMentionMenu) {
      _lastNonEmptyMentionItems = const <ChatMentionCandidate>[];
    }
    final mentionItems = shouldShowMentionMenu
        ? (fetchedMentionItems ?? _lastNonEmptyMentionItems)
        : const <ChatMentionCandidate>[];
    final mentionsLoading =
        (mentionsAsync?.isLoading ?? false) ||
        (shouldShowMentionMenu && mentionToken.query != _debouncedMentionQuery);
    _mentionItems = mentionItems;

    final clampedMentionIndex = mentionItems.isEmpty
        ? 0
        : _selectedMentionIndex.clamp(0, mentionItems.length - 1);

    final toolbar = <Widget>[
      ChatAttachButton(
        onPressed:
            !widget.enabled ||
                widget.readOnly ||
                widget.offline ||
                widget.isSending
            ? null
            : () => unawaited(pickFiles()),
      ),
      ChatModelSettingsMenu(
        workspaceId: widget.workspaceId,
        harnessId: harnessId,
        model: widget.model,
        effort: widget.effort,
        fullPermissions: widget.fullPermissions,
        locked: widget.locked,
        enabled: widget.enabled,
        controller: _modelMenuController,
        onHarnessChanged: widget.onHarnessChanged,
        onModelEffortChanged: widget.onModelEffortChanged,
        onFullPermissionsChanged: widget.onFullPermissionsChanged,
      ),
      if (effortMenu != null) HiveToolbarCollapsible(child: effortMenu),
      HiveToolbarCollapsible(
        child: chatAgentMenu(
          context,
          agents: options?.agents ?? const <AgentSummary>[],
          agentId: widget.agentId,
          locked: widget.locked,
          enabled: widget.enabled,
          controller: _agentMenuController,
          onChanged: widget.onAgentChanged,
        ),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (composer.attachmentError case final error?) ...<Widget>[
          ChatAttachmentErrorBanner(error),
          SizedBox(height: spacing.space1),
        ],
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _textController,
          builder: (context, value, _) {
            final action = chatComposerAction(
              l10n,
              isTurnActive: widget.isTurnActive,
              isSending: widget.isSending,
              isStopping: widget.isStopping,
              offline: widget.offline,
              readOnly: widget.readOnly,
              canSend:
                  widget.enabled &&
                  (value.text.trim().isNotEmpty ||
                      composer.attachments.isNotEmpty ||
                      composer.mentions.isNotEmpty ||
                      widget.reviewCommentCards.isNotEmpty),
              onSend: _submitIfReady,
              onStop: widget.onStop,
            );

            final Widget? overlay;
            if (shouldShowMenu) {
              overlay = buildChatSlashCommandMenu(
                l10n: l10n,
                groups: groups,
                harnessId: harnessId,
                selectedIndex: clampedIndex,
                loading: commandsLoading,
                onHighlightChanged: (i) =>
                    setState(() => _selectedCommandIndex = i),
                onSelected: (entry) =>
                    _activateCommand(entry, completeOnly: false),
              );
            } else if (shouldShowMentionMenu) {
              overlay = buildChatMentionMenu(
                l10n: l10n,
                items: mentionItems,
                hasWorkspace: widget.workspaceId != null,
                selectedIndex: clampedMentionIndex,
                loading: mentionsLoading,
                onHighlightChanged: (i) =>
                    setState(() => _selectedMentionIndex = i),
                onSelected: _acceptMention,
              );
            } else {
              overlay = null;
            }

            return KeyedSubtree(
              key: const Key('chat_composer_input'),
              child: HiveChatComposer(
                controller: _textController,
                focusNode: inputFocusNode,
                semanticLabel: widget.hintText,
                hintText: widget.hintText,
                enabled: widget.enabled && !widget.readOnly,
                attachments: <HiveAttachmentCard>[
                  ...widget.reviewCommentCards,
                  ...chatAttachmentCards(
                    l10n,
                    composer.attachments,
                    onRemoveAt: composerNotifier.removeAttachmentAt,
                  ),
                ],
                mentions: chatMentionChips(
                  l10n,
                  composer.mentions,
                  onRemoveAt: composerNotifier.removeMentionAt,
                ),
                toolbar: toolbar,
                footer: widget.workspaceRow,
                overlay: overlay,
                onOverlayDismissed: () => setState(() {
                  if (shouldShowMenu) {
                    _dismissedText = _textController.text;
                  } else if (shouldShowMentionMenu) {
                    _dismissedMentionText = _textController.text;
                  }
                }),
                action: action,
              ),
            );
          },
        ),
      ],
    );
  }
}
