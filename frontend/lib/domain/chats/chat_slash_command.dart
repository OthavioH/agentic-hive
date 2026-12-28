import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Identifier for built-in Agentic Hive slash commands (ADR 0047).
enum HiveSlashCommandId {
  /// Opens MCP server management (`#608`).
  mcp,

  /// Opens skills management (`#611`).
  skills,

  /// Opens the harness/model menu.
  model,

  /// Opens the reasoning effort menu.
  effort,

  /// Opens the agent menu.
  agent,

  /// Starts a new chat.
  newChat,

  /// Opens the review changes panel (`#616`).
  changes,
}

/// Static registration entry for a built-in Hive slash command.
final class HiveSlashCommandSpec {
  /// Creates a command specification.
  const new({required this.id, required this.name});

  /// Stable command identifier.
  final HiveSlashCommandId id;

  /// Command name without the leading slash.
  final String name;
}

/// Canonical Hive slash commands from ADR 0047, in display order.
///
/// Every command listed here is registered and reserved against harness
/// name clashes; commands whose target is not built yet are omitted from
/// the visible menu until a handler is supplied for their [HiveSlashCommandId].
const List<HiveSlashCommandSpec> hiveSlashCommands = <HiveSlashCommandSpec>[
  HiveSlashCommandSpec(id: HiveSlashCommandId.mcp, name: 'mcp'),
  HiveSlashCommandSpec(id: HiveSlashCommandId.skills, name: 'skills'),
  HiveSlashCommandSpec(id: HiveSlashCommandId.model, name: 'model'),
  HiveSlashCommandSpec(id: HiveSlashCommandId.effort, name: 'effort'),
  HiveSlashCommandSpec(id: HiveSlashCommandId.agent, name: 'agent'),
  HiveSlashCommandSpec(id: HiveSlashCommandId.newChat, name: 'new'),
  HiveSlashCommandSpec(id: HiveSlashCommandId.changes, name: 'changes'),
];

/// Lowercase command names reserved by Hive so harness commands cannot shadow
/// them.
final Set<String> hiveSlashCommandNames = Set<String>.unmodifiable(<String>{
  for (final cmd in hiveSlashCommands) cmd.name.toLowerCase(),
});

/// Normalizes a command name for clash detection by trimming, stripping a
/// leading `/`, and lowercasing.
String normalizeSlashCommandName(String raw) {
  final trimmed = raw.trim();
  final stripped = trimmed.startsWith('/') ? trimmed.substring(1) : trimmed;
  return stripped.toLowerCase();
}

/// Normalizes a command name for prefix/substring matching, also stripping a
/// leading `$` used by Codex for skills.
String _searchableCommandName(String raw) {
  final normalized = normalizeSlashCommandName(raw);
  return normalized.startsWith(r'$') ? normalized.substring(1) : normalized;
}

/// Returns the prompt text sent to the harness for [command], preserving the
/// harness command name verbatim.
String slashCommandText(ChatAvailableCommand command) =>
    command.name.startsWith('/') ? command.name : '/${command.name}';

/// Extracts the slash-command filter query before [cursorOffset], or returns
/// `null` when the input is not currently editing a leading `/command` token.
String? extractSlashQuery(String text, int cursorOffset) {
  if (cursorOffset < 1 || cursorOffset > text.length) return null;
  if (!text.startsWith('/') || text.startsWith('//')) return null;
  final prefix = text.substring(0, cursorOffset);
  if (RegExp(r'\s').hasMatch(prefix)) return null;
  return prefix.substring(1);
}

/// Returns the matching [HiveSlashCommandId] when [text] (trimmed) is an exact
/// invocation of an available Hive command, or `null` otherwise.
HiveSlashCommandId? matchExactHiveSlashCommand(
  String text,
  Set<HiveSlashCommandId> availableHiveCommands,
) {
  final trimmed = text.trim();
  if (!trimmed.startsWith('/') || trimmed.contains(RegExp(r'\s'))) {
    return null;
  }
  final target = normalizeSlashCommandName(trimmed);
  for (final spec in hiveSlashCommands) {
    if (availableHiveCommands.contains(spec.id) &&
        spec.name.toLowerCase() == target) {
      return spec.id;
    }
  }
  return null;
}

/// One resolved entry displayed in the slash command menu.
sealed class SlashMenuEntry {
  const new();

  /// Stable identifier for UI keys and selection tracking.
  String get id;

  /// Command name without the leading slash (except when a harness already
  /// includes one).
  String get name;

  /// Display text shown in the menu (with leading `/`).
  String get displayLabel => name.startsWith('/') ? name : '/$name';
}

/// Built-in Hive command entry.
final class HiveSlashMenuEntry extends SlashMenuEntry {
  /// Creates a Hive command entry.
  const new({required this.spec});

  /// Registered specification for this command.
  final HiveSlashCommandSpec spec;

  @override
  String get id => 'hive:${spec.id.name}';

  @override
  String get name => spec.name;
}

/// Skill or harness command entry announced through ACP (or `.agents/skills`).
final class CommandSlashMenuEntry extends SlashMenuEntry {
  /// Creates a skill/harness command entry.
  const new({required this.command});

  /// Underlying shared command definition.
  final ChatAvailableCommand command;

  @override
  String get id => '${command.group.name}:${command.name}';

  @override
  String get name => command.name;
}

/// Filtered, clash-resolved slash commands grouped for display.
final class SlashMenuGroups {
  /// Creates grouped slash menu entries.
  const new({required this.hive, required this.skills, required this.harness});

  /// Built-in Hive commands whose targets are available.
  final List<HiveSlashMenuEntry> hive;

  /// Skills announced by the harness (and later `.agents/skills`).
  final List<CommandSlashMenuEntry> skills;

  /// Harness-specific slash commands.
  final List<CommandSlashMenuEntry> harness;

  /// Flat ordered list matching the visual order for arrow-key navigation.
  List<SlashMenuEntry> get all => <SlashMenuEntry>[
    ...hive,
    ...skills,
    ...harness,
  ];

  /// Whether no group contains any entry.
  bool get isEmpty => hive.isEmpty && skills.isEmpty && harness.isEmpty;
}

/// Filters and merges Hive commands with [commands] announced by the harness.
///
/// Precedence on a name clash is `Hive > Skills > Harness`. All 7 registered
/// Hive command names win over harness commands even while their target is not
/// built yet; unbuilt Hive commands are omitted from [SlashMenuGroups.hive].
SlashMenuGroups buildSlashMenuGroups({
  required Set<HiveSlashCommandId> availableHiveCommands,
  required List<ChatAvailableCommand> commands,
  required String query,
  String Function(HiveSlashCommandId id)? hiveDescription,
}) {
  final lowerQuery = query.trim().toLowerCase();

  bool matches(String name, String description) {
    if (lowerQuery.isEmpty) return true;
    final searchable = _searchableCommandName(name);
    if (searchable.contains(lowerQuery)) return true;
    return description.toLowerCase().contains(lowerQuery);
  }

  List<T> sortByPrefix<T extends SlashMenuEntry>(List<T> entries) {
    if (lowerQuery.isEmpty || entries.length < 2) return entries;
    final prefix = <T>[];
    final other = <T>[];
    for (final entry in entries) {
      if (_searchableCommandName(entry.name).startsWith(lowerQuery)) {
        prefix.add(entry);
      } else {
        other.add(entry);
      }
    }
    return <T>[...prefix, ...other];
  }

  final hive = <HiveSlashMenuEntry>[
    for (final spec in hiveSlashCommands)
      if (availableHiveCommands.contains(spec.id) &&
          matches(spec.name, hiveDescription?.call(spec.id) ?? ''))
        HiveSlashMenuEntry(spec: spec),
  ];

  final seen = <String>{...hiveSlashCommandNames};
  final skills = <CommandSlashMenuEntry>[];
  final harness = <CommandSlashMenuEntry>[];

  for (final cmd in commands) {
    if (cmd.group != ChatCommandGroup.skills) continue;
    final key = normalizeSlashCommandName(cmd.name);
    if (key.isEmpty || !seen.add(key)) continue;
    if (matches(cmd.name, cmd.description)) {
      skills.add(CommandSlashMenuEntry(command: cmd));
    }
  }

  for (final cmd in commands) {
    if (cmd.group == ChatCommandGroup.skills) continue;
    final key = normalizeSlashCommandName(cmd.name);
    if (key.isEmpty || !seen.add(key)) continue;
    if (matches(cmd.name, cmd.description)) {
      harness.add(CommandSlashMenuEntry(command: cmd));
    }
  }

  return SlashMenuGroups(
    hive: sortByPrefix(hive),
    skills: sortByPrefix(skills),
    harness: sortByPrefix(harness),
  );
}
