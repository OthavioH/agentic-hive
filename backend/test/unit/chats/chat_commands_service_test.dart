import 'dart:async';
import 'dart:io';

import 'package:acp_client/acp_client.dart';
import 'package:agentic_hive_backend/src/domain/chats/chat_commands_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/acp_harness_profile.dart';
import 'package:agentic_hive_backend/src/domain/skills/skill_discovery_service.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:test/test.dart';

void main() {
  group('toChatAvailableCommand', () {
    test('keeps command name verbatim and classifies skills', () {
      final harness = toChatAvailableCommand(
        const AcpAvailableCommand(
          name: 'review',
          description: 'Review diff',
          inputHint: 'PR number',
        ),
      );
      expect(harness.name, 'review');
      expect(harness.inputHint, 'PR number');
      expect(harness.group, ChatCommandGroup.harness);

      final airSkill = toChatAvailableCommand(
        const AcpAvailableCommand(
          name: 'tdd',
          description: 'TDD workflow',
          kind: 'skill',
          skillPath: '/home/u/.claude/skills/tdd/SKILL.md',
        ),
      );
      expect(airSkill.group, ChatCommandGroup.skills);
      expect(airSkill.skillPath, '/home/u/.claude/skills/tdd/SKILL.md');

      final pathOnlySkill = toChatAvailableCommand(
        const AcpAvailableCommand(
          name: 'deploy',
          description: 'Deploy',
          skillPath: '/home/u/.codex/skills/deploy/SKILL.md',
        ),
      );
      expect(pathOnlySkill.group, ChatCommandGroup.skills);

      final codexSkill = toChatAvailableCommand(
        const AcpAvailableCommand(name: r'$my-skill', description: 'Skill'),
      );
      expect(codexSkill.name, r'$my-skill');
      expect(codexSkill.group, ChatCommandGroup.skills);
    });
  });

  group('DefaultChatCommandsService', () {
    test('caches, deduplicates concurrent reads, and respects TTLs', () async {
      var time = DateTime.utc(2026, 12, 27, 12);
      final completer = Completer<List<AcpAvailableCommand>>();
      final profile = _FakeProfile(
        HarnessId.claudeCode,
        onRead: (_) => completer.future,
      );
      final service = DefaultChatCommandsService(
        profiles: [profile],
        now: () => time,
      );
      addTearDown(service.dispose);

      // Two concurrent reads trigger only one probe.
      final f1 = service.read(
        harnessId: HarnessId.claudeCode,
        workingDirectory: '/tmp/ws',
      );
      final f2 = service.read(
        harnessId: HarnessId.claudeCode,
        workingDirectory: '/tmp/ws',
      );
      expect(profile.readCount, 1);

      completer.complete(const [
        AcpAvailableCommand(name: 'compact', description: 'Compact'),
      ]);
      final r1 = await f1;
      final r2 = await f2;
      expect(r1.map((c) => c.name), ['compact']);
      expect(r2.map((c) => c.name), ['compact']);

      // Fresh cache hit does not probe again.
      time = time.add(const Duration(minutes: 4));
      await service.read(
        harnessId: HarnessId.claudeCode,
        workingDirectory: '/tmp/ws',
      );
      expect(profile.readCount, 1);

      // Expired cache triggers a new probe returning empty.
      profile.onRead = (_) async => const [];
      time = time.add(const Duration(minutes: 2));
      final empty = await service.read(
        harnessId: HarnessId.claudeCode,
        workingDirectory: '/tmp/ws',
      );
      expect(empty, isEmpty);
      expect(profile.readCount, 2);

      // Empty result is cached for emptyCacheTtl.
      time = time.add(const Duration(seconds: 15));
      await service.read(
        harnessId: HarnessId.claudeCode,
        workingDirectory: '/tmp/ws',
      );
      expect(profile.readCount, 2);

      // After emptyCacheTtl expires, it probes again.
      time = time.add(const Duration(seconds: 20));
      await service.read(
        harnessId: HarnessId.claudeCode,
        workingDirectory: '/tmp/ws',
      );
      expect(profile.readCount, 3);

      // record() immediately updates cache without probing.
      service.record(HarnessId.claudeCode, '/tmp/ws', const [
        ChatAvailableCommand(name: 'recorded', description: 'Live'),
      ]);
      expect(
        service.cached(HarnessId.claudeCode, '/tmp/ws')?.single.name,
        'recorded',
      );
      expect(profile.readCount, 3);
    });

    test(
      'null workingDirectory shares cache key and cleans up temp dir',
      () async {
        String? probedDir;
        final profile = _FakeProfile(
          HarnessId.codex,
          onRead: (cwd) async {
            probedDir = cwd;
            return const [
              AcpAvailableCommand(name: 'init', description: 'Init'),
            ];
          },
        );
        final service = DefaultChatCommandsService(profiles: [profile]);
        addTearDown(service.dispose);

        final first = await service.read(harnessId: HarnessId.codex);
        final second = await service.read(harnessId: HarnessId.codex);
        expect(first.single.name, 'init');
        expect(second.single.name, 'init');
        expect(profile.readCount, 1);
        expect(probedDir, isNotNull);
        expect(Directory(probedDir!).existsSync(), isFalse);
      },
    );

    test('dispose stops new probes', () async {
      final profile = _FakeProfile(
        HarnessId.antigravity,
        onRead: (_) async => const [
          AcpAvailableCommand(name: 'help', description: 'Help'),
        ],
      );
      final service = DefaultChatCommandsService(profiles: [profile])
        ..dispose();
      final res = await service.read(
        harnessId: HarnessId.antigravity,
        workingDirectory: '/tmp/ws',
      );
      expect(res, isEmpty);
      expect(profile.readCount, 0);
    });

    test('re-merges fresh skills without re-probing harness cache', () async {
      var skills = const <DiscoveredSkill>[
        DiscoveredSkill(
          name: 'alpha',
          description: 'First',
          directoryPath: '/tmp/ws/.agents/skills/alpha',
          skillFilePath: '/tmp/ws/.agents/skills/alpha/SKILL.md',
          origin: DiscoveredSkillOrigin.workspace,
        ),
      ];
      final profile = _FakeProfile(
        HarnessId.claudeCode,
        onRead: (_) async => const [
          AcpAvailableCommand(name: 'compact', description: 'Compact'),
        ],
      );
      final service = DefaultChatCommandsService(
        profiles: [profile],
        skillDiscovery: _FakeSkillDiscovery(() => skills),
      );
      addTearDown(service.dispose);

      final first = await service.read(
        harnessId: HarnessId.claudeCode,
        workingDirectory: '/tmp/ws',
      );
      expect(first.map((c) => c.name), ['compact', 'alpha']);
      expect(profile.readCount, 1);

      skills = const <DiscoveredSkill>[
        DiscoveredSkill(
          name: 'beta',
          description: 'Added later',
          directoryPath: '/tmp/ws/.agents/skills/beta',
          skillFilePath: '/tmp/ws/.agents/skills/beta/SKILL.md',
          origin: DiscoveredSkillOrigin.workspace,
        ),
      ];
      final second = await service.read(
        harnessId: HarnessId.claudeCode,
        workingDirectory: '/tmp/ws',
      );
      expect(second.map((c) => c.name), ['compact', 'beta']);
      expect(profile.readCount, 1);
      expect(
        service
            .cachedHarnessCommands(HarnessId.claudeCode, '/tmp/ws')
            ?.map((c) => c.name),
        ['compact'],
      );
      expect(
        service.cached(HarnessId.claudeCode, '/tmp/ws')?.map((c) => c.name),
        ['compact', 'beta'],
      );
    });
  });
}

final class _FakeSkillDiscovery implements SkillDiscoveryService {
  new(this._skills);

  final List<DiscoveredSkill> Function() _skills;

  @override
  List<DiscoveredSkill> discover({
    String? workspaceDirectory,
    HarnessId? harnessId,
  }) => _skills();
}

final class _FakeProfile implements AcpHarnessProfile {
  new(this.harnessId, {required this.onRead});

  @override
  final HarnessId harnessId;

  Future<List<AcpAvailableCommand>> Function(String cwd) onRead;
  int readCount = 0;

  @override
  Future<List<AcpAvailableCommand>> readAvailableCommands({
    required String workingDirectory,
    Duration timeout = const Duration(seconds: 15),
    Duration waitForCommands = const Duration(seconds: 3),
    Duration settle = const Duration(milliseconds: 100),
  }) {
    readCount++;
    return onRead(workingDirectory);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
