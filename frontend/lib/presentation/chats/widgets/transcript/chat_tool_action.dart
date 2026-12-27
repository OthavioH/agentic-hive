import 'package:agentic_hive_frontend/l10n/generated/app_localizations.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:design_system/design_system.dart';
import 'package:path/path.dart' as p;

/// What a tool call did, and how it reads in a row and in a group's summary.
///
/// Adding an action means adding a subclass and registering it in [all].
abstract base class ChatToolAction {
  /// Creates an action.
  const new();

  /// Every action, in the order a summary lists them. The last one accepts
  /// any call.
  static const List<ChatToolAction> all = <ChatToolAction>[
    _EditAction(),
    _CommandAction(),
    _ReadAction(),
    _SearchAction(),
    _FetchAction(),
    _McpAction(),
    _OtherAction(),
  ];

  /// The action of [call].
  static ChatToolAction of(ChatBlockToolCall call) =>
      all.firstWhere((action) => action.accepts(call));

  /// Icon of the action.
  HiveIconData get icon;

  /// Whether [call] is this action.
  bool accepts(ChatBlockToolCall call);

  /// Name of the action [call] took.
  String name(AppLocalizations l10n, ChatBlockToolCall call);

  /// What [call] acted on.
  String? target(ChatBlockToolCall call) =>
      call.title.isEmpty ? null : call.title;

  /// The full text of the target, for the expanded row. Empty when the row
  /// shows it another way.
  String input(ChatBlockToolCall call) => target(call) ?? '';

  /// Sums up [calls] of this action, such as `Edited 3 files`.
  String summary(AppLocalizations l10n, List<ChatBlockToolCall> calls);
}

/// Whether [call] is of an ACP tool [kind] and not an MCP call, which harnesses
/// also report under a kind.
bool _isKind(ChatBlockToolCall call, String kind) =>
    call.kind == kind && call.mcpTool == null;

/// A call on files, shown by their names and counted once per file.
abstract base class _FileAction extends ChatToolAction {
  const new();

  @override
  String? target(ChatBlockToolCall call) => call.paths.isEmpty
      ? super.target(call)
      : call.paths.map(p.basename).join(', ');

  @override
  String input(ChatBlockToolCall call) =>
      call.paths.isEmpty ? super.input(call) : '';

  int _files(List<ChatBlockToolCall> calls) => <String>{
    for (final call in calls)
      ...call.paths.isEmpty ? <String>[call.id] : call.paths,
  }.length;
}

final class _EditAction extends _FileAction {
  const new();

  @override
  HiveIconData get icon => HiveIcons.edit;

  @override
  bool accepts(ChatBlockToolCall call) => _isKind(call, 'edit');

  @override
  String name(AppLocalizations l10n, ChatBlockToolCall call) =>
      l10n.chatToolEdit;

  @override
  String summary(AppLocalizations l10n, List<ChatBlockToolCall> calls) =>
      l10n.chatToolsEdited(_files(calls));
}

final class _ReadAction extends _FileAction {
  const new();

  @override
  HiveIconData get icon => HiveIcons.watch;

  @override
  bool accepts(ChatBlockToolCall call) => _isKind(call, 'read');

  @override
  String name(AppLocalizations l10n, ChatBlockToolCall call) =>
      l10n.chatToolRead;

  @override
  String summary(AppLocalizations l10n, List<ChatBlockToolCall> calls) =>
      l10n.chatToolsRead(_files(calls));
}

final class _CommandAction extends ChatToolAction {
  const new();

  @override
  HiveIconData get icon => HiveIcons.terminal;

  @override
  bool accepts(ChatBlockToolCall call) => _isKind(call, 'execute');

  @override
  String name(AppLocalizations l10n, ChatBlockToolCall call) =>
      l10n.chatToolRun;

  @override
  String summary(AppLocalizations l10n, List<ChatBlockToolCall> calls) =>
      l10n.chatToolsRan(calls.length);
}

final class _SearchAction extends ChatToolAction {
  const new();

  @override
  HiveIconData get icon => HiveIcons.search;

  @override
  bool accepts(ChatBlockToolCall call) => _isKind(call, 'search');

  @override
  String name(AppLocalizations l10n, ChatBlockToolCall call) =>
      l10n.chatToolSearch;

  @override
  String summary(AppLocalizations l10n, List<ChatBlockToolCall> calls) =>
      l10n.chatToolsSearched(calls.length);
}

final class _FetchAction extends ChatToolAction {
  const new();

  @override
  HiveIconData get icon => HiveIcons.global;

  @override
  bool accepts(ChatBlockToolCall call) => _isKind(call, 'fetch');

  @override
  String name(AppLocalizations l10n, ChatBlockToolCall call) =>
      l10n.chatToolFetch;

  @override
  String summary(AppLocalizations l10n, List<ChatBlockToolCall> calls) =>
      l10n.chatToolsFetched(calls.length);
}

final class _McpAction extends ChatToolAction {
  const new();

  @override
  HiveIconData get icon => HiveIcons.mcpServer;

  @override
  bool accepts(ChatBlockToolCall call) => call.mcpTool != null;

  @override
  String name(AppLocalizations l10n, ChatBlockToolCall call) =>
      l10n.chatToolMcp;

  @override
  String target(ChatBlockToolCall call) =>
      '${call.mcpServer} · ${call.mcpTool}';

  @override
  String input(ChatBlockToolCall call) => '';

  @override
  String summary(AppLocalizations l10n, List<ChatBlockToolCall> calls) =>
      l10n.chatToolsMcp(calls.length);
}

/// Any other tool, under the name its harness gives it.
final class _OtherAction extends ChatToolAction {
  const new();

  @override
  HiveIconData get icon => HiveIcons.tool;

  @override
  bool accepts(ChatBlockToolCall call) => true;

  @override
  String name(AppLocalizations l10n, ChatBlockToolCall call) =>
      call.toolName ?? super.target(call) ?? l10n.chatToolOther;

  @override
  String? target(ChatBlockToolCall call) =>
      call.toolName == null || call.toolName == call.title
      ? null
      : super.target(call);

  @override
  String summary(AppLocalizations l10n, List<ChatBlockToolCall> calls) =>
      l10n.chatToolsUsed(calls.length);
}
