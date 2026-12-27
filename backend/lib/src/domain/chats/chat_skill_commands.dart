import 'dart:io';

import 'package:agentic_hive_backend/src/domain/skills/skill_discovery_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;

final RegExp _leadingSlashInvocation = RegExp(
  r'^/([^\s/]+)(?:[ \t]+|\r?\n|$)([\s\S]*)$',
);

/// Normalizes a skill or slash-command name for deduplication across harnesses
/// (stripping leading `/` or Codex's `$` and lowercasing).
String normalizeSkillCommandKey(String raw) {
  var name = raw.trim();
  if (name.startsWith('/')) name = name.substring(1);
  if (name.startsWith(r'$')) name = name.substring(1);
  return name.toLowerCase();
}

/// Whether [a] and [b] refer to the same skill file path.
///
/// Resolves symbolic links when the files exist on disk, falling back to
/// normalized path equality for virtual paths in tests.
bool sameSkillPath(String a, String b, {p.Context? pathContext}) {
  final ctx = pathContext ?? p.context;
  return ctx.equals(
    _canonicalOrNormalized(a, ctx),
    _canonicalOrNormalized(b, ctx),
  );
}

String _canonicalOrNormalized(String path, p.Context ctx) {
  try {
    return ctx.normalize(File(path).resolveSymbolicLinksSync());
  } on FileSystemException {
    return ctx.normalize(path);
  }
}

/// Merges ACP-announced [harnessCommands] with discovered `.agents/skills`
/// [skills] without duplicate skill entries.
///
/// Precedence for duplicate skills is `workspace > global > harness`.
/// Non-skill harness commands are preserved unchanged in order.
List<ChatAvailableCommand> mergeCommandsWithSkills({
  required List<ChatAvailableCommand> harnessCommands,
  required List<DiscoveredSkill> skills,
  p.Context? pathContext,
}) {
  final skillsByKey = <String, DiscoveredSkill>{
    for (final skill in skills) normalizeSkillCommandKey(skill.name): skill,
  };
  final emittedSkillKeys = <String>{};
  final merged = <ChatAvailableCommand>[];

  for (final command in harnessCommands) {
    if (command.group != ChatCommandGroup.skills) {
      merged.add(command);
      continue;
    }
    final key = normalizeSkillCommandKey(command.name);
    if (key.isEmpty || !emittedSkillKeys.add(key)) continue;

    final discovered = skillsByKey[key];
    if (discovered == null) {
      merged.add(command);
      continue;
    }

    final workspaceOverridesHarness =
        discovered.origin == DiscoveredSkillOrigin.workspace &&
        command.skillPath != null &&
        !sameSkillPath(
          command.skillPath!,
          discovered.skillFilePath,
          pathContext: pathContext,
        );
    if (workspaceOverridesHarness) {
      merged.add(
        ChatAvailableCommand(
          name: discovered.name,
          description: discovered.description,
          inputHint: command.inputHint,
          group: ChatCommandGroup.skills,
          skillPath: discovered.skillFilePath,
        ),
      );
    } else {
      merged.add(
        ChatAvailableCommand(
          name: command.name,
          description: command.description.isNotEmpty
              ? command.description
              : discovered.description,
          inputHint: command.inputHint,
          group: ChatCommandGroup.skills,
          skillPath: command.skillPath ?? discovered.skillFilePath,
        ),
      );
    }
  }

  for (final skill in skills) {
    final key = normalizeSkillCommandKey(skill.name);
    if (key.isEmpty || !emittedSkillKeys.add(key)) continue;
    merged.add(
      ChatAvailableCommand(
        name: skill.name,
        description: skill.description,
        group: ChatCommandGroup.skills,
        skillPath: skill.skillFilePath,
      ),
    );
  }

  return List<ChatAvailableCommand>.unmodifiable(merged);
}

/// Resolves the outgoing ACP prompt text for [text].
///
/// When [text] invokes a discovered `.agents/skills` skill that the active
/// harness does not know (or where a workspace skill overrides a different
/// `skillPath` reported by the harness), returns instructions telling the agent
/// to read that skill's `SKILL.md` file (preserving any trailing arguments).
/// Otherwise returns [text] unchanged.
String resolveSkillPromptText({
  required String text,
  required List<DiscoveredSkill> skills,
  required List<ChatAvailableCommand>? harnessCommands,
  p.Context? pathContext,
}) {
  if (!text.startsWith('/') || text.startsWith('//') || skills.isEmpty) {
    return text;
  }
  final match = _leadingSlashInvocation.firstMatch(text);
  if (match == null) return text;

  final key = normalizeSkillCommandKey(match.group(1)!);
  final skill = skills
      .where((s) => normalizeSkillCommandKey(s.name) == key)
      .firstOrNull;
  if (skill == null) return text;

  final harnessSkill = harnessCommands
      ?.where(
        (cmd) =>
            cmd.group == ChatCommandGroup.skills &&
            normalizeSkillCommandKey(cmd.name) == key,
      )
      .firstOrNull;
  if (harnessSkill != null) {
    final harnessPath = harnessSkill.skillPath;
    if (harnessPath == null ||
        sameSkillPath(
          harnessPath,
          skill.skillFilePath,
          pathContext: pathContext,
        )) {
      return text;
    }
  }

  final args = match.group(2)!.trim();
  final instruction =
      'Use the skill "${skill.name}". Read its instructions from the file '
      'below using your file-reading tool and follow them:\n'
      '${skill.skillFilePath}';
  return args.isEmpty ? instruction : '$instruction\n\n$args';
}
