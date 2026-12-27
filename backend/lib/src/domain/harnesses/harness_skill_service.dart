import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_skill_manager.dart';
import 'package:agentic_hive_backend/src/domain/skills/file_system_opener.dart';
import 'package:agentic_hive_backend/src/logging/log_event.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:logging/logging.dart';

/// Lists, switches and opens skills for the Harnesses page (without a folder)
/// and for chats (with theirs) (ADR 0047).
final class HarnessSkillService {
  /// Creates a skill service.
  new({
    required this._managers,
    required this._harnesses,
    required this._opener,
    this._onSkillsChanged,
  });

  static final Logger _log = Logger('harnesses');

  final HarnessSkillManagerRegistry _managers;
  final HarnessService _harnesses;
  final FileSystemOpener _opener;
  final Future<void> Function(HarnessId id)? _onSkillsChanged;
  Future<void> _lastWrite = Future<void>.value();

  /// Lists the skills of [harnessId].
  Future<Result<HarnessSkillsResponse>> list(
    HarnessId harnessId, {
    String? folderPath,
  }) async {
    final manager = _managers[harnessId];
    if (manager == null) return FailureResult(_unsupported(harnessId));
    return await manager.listSkills(
      executablePath: await _executablePath(harnessId),
      folderPath: folderPath,
    );
  }

  /// Switches the skill [skillId] and returns the refreshed list.
  Future<Result<HarnessSkillsResponse>> setEnabled(
    HarnessId harnessId,
    String skillId, {
    required bool enabled,
    String? folderPath,
  }) async {
    final manager = _managers[harnessId];
    if (manager == null) return FailureResult(_unsupported(harnessId));
    final executablePath = await _executablePath(harnessId);

    // One write at a time: each one rewrites a whole configuration file.
    final write = _lastWrite.then(
      (_) => manager.setSkillEnabled(
        skillId: skillId,
        enabled: enabled,
        executablePath: executablePath,
        folderPath: folderPath,
      ),
    );
    _lastWrite = write.then<void>((_) {}, onError: (_) {});
    if (await write case FailureResult<void>(:final failure)) {
      return FailureResult(failure);
    }
    _log.info(
      LogEvent(
        'harness.skill.toggled',
        fields: <String, Object?>{
          'harnessId': harnessId.wireName,
          'skillId': skillId,
          'enabled': enabled,
        },
      ),
    );
    await _onSkillsChanged?.call(harnessId);
    return await manager.listSkills(
      executablePath: executablePath,
      folderPath: folderPath,
    );
  }

  /// Opens the folder or the `SKILL.md` of [skillId], looked up among freshly
  /// discovered skills so that a client can never name a path.
  Future<Result<void>> open(
    HarnessId harnessId,
    String skillId,
    SkillOpenTarget target, {
    String? folderPath,
  }) async {
    final listed = await list(harnessId, folderPath: folderPath);
    if (listed case FailureResult<HarnessSkillsResponse>(:final failure)) {
      return FailureResult(failure);
    }
    final skill = listed.valueOrNull!.skills
        .where((skill) => skill.id == skillId)
        .firstOrNull;
    if (skill == null) {
      return const FailureResult(
        NotFoundFailure('This skill no longer exists. Refresh the list.'),
      );
    }
    return switch (target) {
      SkillOpenTarget.folder => await _opener.openContainingFolder(
        skill.skillFilePath,
      ),
      SkillOpenTarget.skillFile => await _opener.openTextFile(
        skill.skillFilePath,
      ),
    };
  }

  static Failure _unsupported(HarnessId id) =>
      ConflictFailure('Skills are not supported for ${id.displayName}.');

  Future<String?> _executablePath(HarnessId id) async {
    final cached = _harnesses.cachedInfo(id);
    if (cached != null) return cached.executablePath;
    final listed = await _harnesses.listHarnesses();
    return listed.valueOrNull
        ?.where((info) => info.id == id)
        .firstOrNull
        ?.executablePath;
  }
}
