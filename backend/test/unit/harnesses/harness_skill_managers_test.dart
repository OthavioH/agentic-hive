import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_backend/src/config/platform_paths.dart';
import 'package:agentic_hive_backend/src/data/harnesses/antigravity_skill_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/claude_code_skill_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/codex_skill_config.dart';
import 'package:agentic_hive_backend/src/data/harnesses/codex_skill_manager.dart';
import 'package:agentic_hive_backend/src/data/harnesses/gemini_cli_skill_manager.dart';
import 'package:agentic_hive_backend/src/data/skills/local_agents_skill_discovery_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_skill_manager.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/process_runner.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory tempDir;
  late String home;
  late String folder;
  late PlatformPaths paths;

  setUp(() {
    tempDir = Directory(
      Directory.systemTemp
          .createTempSync('skill managers, ')
          .resolveSymbolicLinksSync(),
    );
    home = p.join(tempDir.path, 'home');
    folder = p.join(tempDir.path, 'repo');
    Directory(home).createSync();
    Directory(p.join(folder, '.git')).createSync(recursive: true);
    paths = platformPathsFor(
      Platform.operatingSystem,
      environment: <String, String>{'HOME': home, 'USERPROFILE': home},
    );
  });

  tearDown(() => tempDir.deleteSync(recursive: true));

  File write(String root, String relative, String contents) =>
      File(p.joinAll([root, ...relative.split('/')]))
        ..createSync(recursive: true)
        ..writeAsStringSync(contents);

  void writeSkill(String root, String relative, {String? name}) => write(
    root,
    '$relative/SKILL.md',
    '---\nname: ${name ?? p.posix.basename(relative)}\n'
        'description: About it\n---\n',
  );

  Object? readJson(String root, String relative) => jsonDecode(
    File(p.joinAll([root, ...relative.split('/')])).readAsStringSync(),
  );

  Future<List<SkillInfo>> list(
    HarnessSkillManager manager, {
    String? folderPath,
  }) async => (await manager.listSkills(
    executablePath: 'cli',
    folderPath: folderPath,
  )).valueOrNull!.skills;

  Future<SkillInfo> find(
    HarnessSkillManager manager,
    String name, {
    String? folderPath,
  }) async => (await list(
    manager,
    folderPath: folderPath,
  )).singleWhere((skill) => skill.name == name);

  Future<bool> toggle(
    HarnessSkillManager manager,
    String name, {
    required bool enabled,
    String? folderPath,
  }) async => (await manager.setSkillEnabled(
    skillId: (await find(manager, name, folderPath: folderPath)).id,
    enabled: enabled,
    executablePath: 'cli',
    folderPath: folderPath,
  )).isSuccess;

  group('Claude Code', () {
    late ClaudeCodeSkillManager manager;
    setUp(() => manager = ClaudeCodeSkillManager(platformPaths: paths));

    test('a chat switches by folder name in the local settings only', () async {
      writeSkill(home, '.claude/skills/folder-name', name: 'other-name');
      final settings = write(
        folder,
        '.claude/settings.local.json',
        '{"permissions":{"allow":["x"]},"skillOverrides":{"keep":"off"}}',
      );
      final before = settings.readAsStringSync();

      final skill = await find(manager, 'folder-name', folderPath: folder);
      expect(skill.origin, SkillOrigin.global);
      expect(skill.reach, McpServerReach.thisFolder);

      expect(
        await toggle(
          manager,
          'folder-name',
          enabled: false,
          folderPath: folder,
        ),
        isTrue,
      );
      expect(readJson(folder, '.claude/settings.local.json'), {
        'permissions': {
          'allow': ['x'],
        },
        'skillOverrides': {'keep': 'off', 'folder-name': 'off'},
      });
      expect(File('${settings.path}.bak').readAsStringSync(), before);
      expect(
        File(p.join(home, '.claude', 'settings.json')).existsSync(),
        false,
      );
      expect(
        (await find(manager, 'folder-name', folderPath: folder)).enabled,
        isFalse,
      );
      expect((await find(manager, 'folder-name')).enabled, isTrue);

      await toggle(manager, 'folder-name', enabled: true, folderPath: folder);
      expect(readJson(folder, '.claude/settings.local.json'), {
        'permissions': {
          'allow': ['x'],
        },
        'skillOverrides': {'keep': 'off'},
      });
    });

    test('a chat turns back on what the user settings turned off', () async {
      writeSkill(home, '.claude/skills/review');
      expect((await find(manager, 'review')).reach, McpServerReach.allFolders);
      await toggle(manager, 'review', enabled: false);
      expect(readJson(home, '.claude/settings.json'), {
        'skillOverrides': {'review': 'off'},
      });
      expect(
        (await find(manager, 'review', folderPath: folder)).enabled,
        isFalse,
      );

      await toggle(manager, 'review', enabled: true, folderPath: folder);
      expect(readJson(folder, '.claude/settings.local.json'), {
        'skillOverrides': {'review': 'on'},
      });
      expect(
        (await find(manager, 'review', folderPath: folder)).enabled,
        isTrue,
      );
    });

    test('has no switch for plugin and .agents skills', () async {
      writeSkill(folder, '.agents/skills/shared');
      final plugin = p.join(home, 'plugin');
      writeSkill(plugin, 'skills/helper');
      writeSkill(plugin, 'tests/fixture');
      write(
        home,
        '.claude/plugins/installed_plugins.json',
        jsonEncode({
          'plugins': {
            'tools@market': [
              {'installPath': plugin},
            ],
          },
        }),
      );
      write(
        home,
        '.claude/settings.json',
        '{"enabledPlugins":{"tools@market":false}}',
      );

      final skills = await list(manager, folderPath: folder);
      expect(skills.map((s) => (s.name, s.origin, s.enabled, s.reach)), [
        ('helper', SkillOrigin.plugin, false, null),
        ('shared', SkillOrigin.workspace, true, null),
      ]);
      expect(skills.first.pluginName, 'tools');
      expect(
        await toggle(manager, 'shared', enabled: false, folderPath: folder),
        isFalse,
      );
    });

    test('leaves settings it cannot read untouched and says so', () async {
      writeSkill(home, '.claude/skills/review');
      final settings = write(home, '.claude/settings.json', '{ // broken');
      final response = await manager.listSkills(executablePath: null);
      expect(response.valueOrNull!.message, contains('settings.json'));
      expect(await toggle(manager, 'review', enabled: false), isFalse);
      expect(settings.readAsStringSync(), '{ // broken');
    });
  });

  group('Codex', () {
    late CodexSkillManager manager;
    setUp(
      () => manager = CodexSkillManager(
        platformPaths: paths,
        environment: const <String, String>{},
      ),
    );

    test('switches with one path rule and keeps the rest', () async {
      writeSkill(folder, '.agents/skills/deploy');
      writeSkill(home, '.codex/skills/.system/creator');
      const source = '# mine\nmodel = "x" # note\n\n[tui]\ntheme = "a"\n';
      final config = write(home, '.codex/config.toml', source);

      expect((await list(manager, folderPath: folder)).map((s) => s.name), [
        'creator',
        'deploy',
      ]);
      await toggle(manager, 'deploy', enabled: false, folderPath: folder);
      final off = config.readAsStringSync();
      expect(off, startsWith(source));
      expect(File('${config.path}.bak').readAsStringSync(), source);
      final skill = await find(manager, 'deploy', folderPath: folder);
      expect(skill.enabled, isFalse);
      expect(skill.reach, McpServerReach.allFolders);

      await toggle(manager, 'deploy', enabled: true, folderPath: folder);
      expect(config.readAsStringSync(), off.replaceFirst('false', 'true'));
      expect(
        (await find(manager, 'deploy', folderPath: folder)).enabled,
        isTrue,
      );
    });

    test('lists skills of configured plugins', () async {
      writeSkill(home, '.codex/plugins/cache/market/tools/1.0.0/skills/helper');
      write(
        home,
        '.codex/config.toml',
        '[plugins."tools@market"]\nenabled = true\n',
      );
      final skill = await find(manager, 'helper');
      expect(skill.origin, SkillOrigin.plugin);
      expect(skill.pluginName, 'tools');
      expect(await toggle(manager, 'helper', enabled: false), isTrue);
      expect((await find(manager, 'helper')).enabled, isFalse);
    });

    test('the last matching rule wins and inline rules are refused', () {
      final config = CodexSkillConfig.parse(
        '[[skills.config]]\nname = "a"\nenabled = false\n'
        '[[skills.config]]\npath = "/s/a/SKILL.md"\nenabled = true\n',
        p.posix,
      );
      expect(config.isEnabled('/s/a/SKILL.md', 'a'), isTrue);
      expect(config.isEnabled('/other/a/SKILL.md', 'a'), isFalse);
      expect(
        () => CodexSkillConfig.parse('skills = { config = [] }', p.posix),
        throwsFormatException,
      );
    });
  });

  group('Antigravity', () {
    test('excludes by folder name for every folder', () async {
      final manager = AntigravitySkillManager(
        platformPaths: paths,
        processRunner: _PluginRunner(
          jsonEncode([
            {'name': 'tools', 'path': p.join(home, 'plugin'), 'enabled': true},
          ]),
        ),
      );
      writeSkill(folder, '.agents/skills/folder', name: 'named');
      writeSkill(p.join(home, 'plugin'), 'skills/helper');
      write(
        home,
        '.gemini/config/skills.json',
        '{"entries":[{"path":"x"}],"exclude":["keep"]}',
      );

      expect((await find(manager, 'helper')).reach, isNull);
      expect(
        (await find(manager, 'named', folderPath: folder)).reach,
        McpServerReach.allFolders,
      );
      await toggle(manager, 'named', enabled: false, folderPath: folder);
      expect(readJson(home, '.gemini/config/skills.json'), {
        'entries': [
          {'path': 'x'},
        ],
        'exclude': ['keep', 'folder'],
      });
      expect(
        (await find(manager, 'named', folderPath: folder)).enabled,
        isFalse,
      );
      await toggle(manager, 'named', enabled: true, folderPath: folder);
      expect(
        (readJson(home, '.gemini/config/skills.json')! as Map)['exclude'],
        ['keep'],
      );
    });
  });

  group('Gemini CLI', () {
    test('disables by name in the user settings', () async {
      final manager = GeminiCliSkillManager(platformPaths: paths);
      writeSkill(home, '.gemini/skills/folder', name: 'named');
      write(home, '.gemini/settings.json', '{"theme":"a"}');
      await toggle(manager, 'named', enabled: false);
      expect(readJson(home, '.gemini/settings.json'), {
        'theme': 'a',
        'skills': {
          'disabled': ['named'],
        },
      });
      expect((await find(manager, 'named')).enabled, isFalse);
    });
  });

  group('containment', () {
    test('an unknown id and a path are not found', () async {
      writeSkill(home, '.claude/skills/review');
      final manager = ClaudeCodeSkillManager(platformPaths: paths);
      for (final id in ['nope', p.join(home, '.claude', 'skills', 'review')]) {
        final result = await manager.setSkillEnabled(
          skillId: id,
          enabled: false,
          executablePath: null,
        );
        expect(result.isFailure, isTrue);
      }
      expect(
        File(p.join(home, '.claude', 'settings.json')).existsSync(),
        false,
      );
    });

    test(
      'links may only lead to another skill folder of the harness',
      () async {
        writeSkill(home, '.agents/skills/linked');
        writeSkill(tempDir.path, 'outside/secret');
        final skills = Directory(p.join(home, '.claude', 'skills'))
          ..createSync(recursive: true);
        Link(p.join(skills.path, 'linked'))
            .createSync(p.join(home, '.agents', 'skills', 'linked'));
        Link(p.join(skills.path, 'secret'))
            .createSync(p.join(tempDir.path, 'outside', 'secret'));
        final found = await list(ClaudeCodeSkillManager(platformPaths: paths));
        expect(found.map((s) => s.name), ['linked']);
        expect(found.single.reach, McpServerReach.allFolders);
      },
    );
  });

  test(
    'the / menu leaves out what is off in the harness of the chat',
    () async {
      writeSkill(folder, '.agents/skills/deploy');
      final codex = CodexSkillManager(
        platformPaths: paths,
        environment: const <String, String>{},
      );
      final discovery = LocalAgentsSkillDiscoveryService(
        platformPaths: paths,
        managers: HarnessSkillManagerRegistry([
          codex,
          ClaudeCodeSkillManager(platformPaths: paths),
        ]),
      );
      await toggle(codex, 'deploy', enabled: false, folderPath: folder);

      Iterable<String> names(HarnessId id) => discovery
          .discover(workspaceDirectory: folder, harnessId: id)
          .map((skill) => skill.name);
      expect(names(HarnessId.codex), isEmpty);
      expect(names(HarnessId.claudeCode), ['deploy']);
    },
  );
}

final class _PluginRunner implements ProcessRunner {
  const new(this._stdout);

  final String _stdout;

  @override
  Future<ProcessRunResult> run(
    String executable,
    List<String> arguments, {
    required Duration timeout,
    String? workingDirectory,
    Map<String, String>? environment,
  }) async => ProcessRunResult(exitCode: 0, stdout: _stdout, stderr: '');
}
