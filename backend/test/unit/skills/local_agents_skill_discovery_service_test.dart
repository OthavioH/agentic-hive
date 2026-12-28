import 'dart:io';

import 'package:agentic_hive_backend/src/config/platform_paths.dart';
import 'package:agentic_hive_backend/src/data/skills/local_agents_skill_discovery_service.dart';
import 'package:agentic_hive_backend/src/domain/skills/skill_discovery_service.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory tempDir;
  late Directory workspaceDir;
  late Directory homeDir;
  late LocalAgentsSkillDiscoveryService service;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('skill_discovery_');
    workspaceDir = Directory(p.join(tempDir.path, 'workspace'))..createSync();
    homeDir = Directory(p.join(tempDir.path, 'home'))..createSync();
    final paths = platformPathsFor(
      Platform.operatingSystem,
      environment: <String, String>{
        'HOME': homeDir.path,
        'USERPROFILE': homeDir.path,
      },
    );
    service = LocalAgentsSkillDiscoveryService(platformPaths: paths);
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  void writeSkill(String root, String folder, String contents) {
    final dir = Directory(p.join(root, '.agents', 'skills', folder))
      ..createSync(recursive: true);
    File(p.join(dir.path, 'SKILL.md')).writeAsStringSync(contents);
  }

  test('discovers workspace and global skills and workspace wins on clash', () {
    writeSkill(
      workspaceDir.path,
      'deploy',
      '---\nname: deploy\ndescription: Workspace deploy\n---\nBody\n',
    );
    writeSkill(
      homeDir.path,
      'deploy',
      '---\nname: DEPLOY\ndescription: Global deploy\n---\nGlobal body\n',
    );
    writeSkill(
      homeDir.path,
      'lint',
      '\uFEFF---\r\nname: "lint"\r\ndescription: >\r\n  Run linter\r\n'
          '  checks\r\n---\r\nBody\r\n',
    );
    writeSkill(
      workspaceDir.path,
      'minimal',
      '---\nname: minimal_1.0\n---\nNo description is fine\n',
    );

    final skills = service.discover(workspaceDirectory: workspaceDir.path);
    expect(skills.map((s) => s.name), ['deploy', 'lint', 'minimal_1.0']);

    final deploy = skills[0];
    expect(deploy.origin, DiscoveredSkillOrigin.workspace);
    expect(deploy.description, 'Workspace deploy');
    expect(
      p.equals(
        deploy.skillFilePath,
        File(
          p.join(workspaceDir.path, '.agents', 'skills', 'deploy', 'SKILL.md'),
        ).resolveSymbolicLinksSync(),
      ),
      isTrue,
    );

    final lint = skills[1];
    expect(lint.origin, DiscoveredSkillOrigin.global);
    expect(lint.description, 'Run linter checks');

    final minimal = skills[2];
    expect(minimal.origin, DiscoveredSkillOrigin.workspace);
    expect(minimal.description, isEmpty);
  });

  test('skips malformed skills without breaking valid ones', () {
    writeSkill(
      workspaceDir.path,
      'valid-skill',
      '---\nname: valid-skill\ndescription: Good\n---\nBody\n',
    );
    // Missing SKILL.md
    Directory(p.join(workspaceDir.path, '.agents', 'skills', 'missing-file'))
        .createSync(recursive: true);
    // Regular file directly in skills folder
    File(p.join(workspaceDir.path, '.agents', 'skills', 'stray.md'))
        .writeAsStringSync('---\nname: stray\n---\n');
    // Hidden directory
    writeSkill(
      workspaceDir.path,
      '.hidden',
      '---\nname: hidden\ndescription: Hidden\n---\n',
    );
    // Missing frontmatter
    writeSkill(workspaceDir.path, 'no-fm', '# Just markdown\n');
    // Unclosed frontmatter
    writeSkill(workspaceDir.path, 'unclosed', '---\nname: unclosed\n');
    // Invalid YAML
    writeSkill(workspaceDir.path, 'bad-yaml', '---\nname: [broken\n---\n');
    // Non-map YAML
    writeSkill(workspaceDir.path, 'list-yaml', '---\n- one\n- two\n---\n');
    // Missing name
    writeSkill(
      workspaceDir.path,
      'no-name',
      '---\ndescription: Missing name\n---\n',
    );
    // Non-string name
    writeSkill(workspaceDir.path, 'int-name', '---\nname: 123\n---\n');
    // Bad names
    for (final (folder, badName) in <(String, String)>[
      ('space-name', 'bad name'),
      ('slash-name', 'a/b'),
      ('traversal-name', '../escape'),
      ('dollar-name', r'$foo'),
      ('dash-name', '-leading'),
    ]) {
      writeSkill(
        workspaceDir.path,
        folder,
        '---\nname: "$badName"\ndescription: Bad\n---\n',
      );
    }
    // Non-string description
    writeSkill(
      workspaceDir.path,
      'bad-desc',
      '---\nname: bad-desc\ndescription:\n  - not\n  - string\n---\n',
    );
    // Invalid UTF-8
    final badUtf8Dir = Directory(
      p.join(workspaceDir.path, '.agents', 'skills', 'bad-utf8'),
    )..createSync(recursive: true);
    File(p.join(badUtf8Dir.path, 'SKILL.md')).writeAsBytesSync([0xFF, 0xFE]);

    final skills = service.discover(workspaceDirectory: workspaceDir.path);
    expect(skills.map((s) => s.name), ['valid-skill']);
  });

  test('skips files exceeding maxSkillFileBytes', () {
    writeSkill(
      workspaceDir.path,
      'huge',
      '---\nname: huge\ndescription: Too large\n---\n${'x' * 200}\n',
    );
    final paths = platformPathsFor(
      Platform.operatingSystem,
      environment: <String, String>{
        'HOME': homeDir.path,
        'USERPROFILE': homeDir.path,
      },
    );
    final strictService = LocalAgentsSkillDiscoveryService(
      platformPaths: paths,
      maxSkillFileBytes: 100,
    );
    expect(
      strictService.discover(workspaceDirectory: workspaceDir.path),
      isEmpty,
    );
  });

  test('handles missing workspace and missing home env gracefully', () {
    final pathsNoHome = platformPathsFor(
      Platform.operatingSystem,
      environment: const <String, String>{},
    );
    final noHomeService = LocalAgentsSkillDiscoveryService(
      platformPaths: pathsNoHome,
    );
    expect(
      noHomeService.discover(
        workspaceDirectory: p.join(tempDir.path, 'does-not-exist'),
      ),
      isEmpty,
    );
  });

  test('rejects symlinked skill dir and SKILL.md escaping root', () {
    final outsideDir = Directory(p.join(tempDir.path, 'outside'))..createSync();
    final outsideSkillDir = Directory(p.join(outsideDir.path, 'escaped'))
      ..createSync();
    final outsideSkillFile = File(p.join(outsideSkillDir.path, 'SKILL.md'))
      ..writeAsStringSync('---\nname: escaped\ndescription: Bad\n---\n');

    final skillsRoot = Directory(p.join(workspaceDir.path, '.agents', 'skills'))
      ..createSync(recursive: true);
    writeSkill(
      workspaceDir.path,
      'safe',
      '---\nname: safe\ndescription: Safe\n---\n',
    );

    final sneakyDir = Directory(p.join(skillsRoot.path, 'sneaky'))
      ..createSync();

    var createdAnyLink = false;
    try {
      Link(p.join(skillsRoot.path, 'escaped-link'))
          .createSync(outsideSkillDir.path);
      createdAnyLink = true;
    } on FileSystemException {
      // Windows without Developer Mode/admin cannot create file/dir symlinks.
    }
    try {
      Link(p.join(sneakyDir.path, 'SKILL.md'))
          .createSync(outsideSkillFile.path);
      createdAnyLink = true;
    } on FileSystemException {
      // Ignore if OS refuses unprivileged symlink creation.
    }

    if (!createdAnyLink) return;
    final skills = service.discover(workspaceDirectory: workspaceDir.path);
    expect(skills.map((s) => s.name), ['safe']);
  });
}
