import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/updates/app_release.dart';
import 'package:agentic_hive_frontend/domain/updates/check_for_update_use_case.dart';
import 'package:agentic_hive_frontend/domain/updates/release_repository.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeReleaseRepository implements ReleaseRepository {
  new(this.result);

  final Result<List<AppRelease>> result;
  int calls = 0;

  @override
  Future<Result<List<AppRelease>>> listReleases() async {
    calls++;
    return result;
  }
}

AppRelease _release(String version) => AppRelease(
  version: version,
  url: Uri.parse('https://github.com/o/r/releases/tag/v$version'),
);

void main() {
  group('CheckForUpdateUseCase', () {
    test('returns the newest release above the current version', () async {
      final repo = _FakeReleaseRepository(
        Success(<AppRelease>[
          _release('0.6.1'),
          _release('0.10.0'),
          _release('0.9.2'),
          _release('not-a-version'),
        ]),
      );

      final result = await CheckForUpdateUseCase(repo)('0.6.0');

      expect(result.valueOrNull?.version, '0.10.0');
    });

    test('returns null when no release is newer', () async {
      final repo = _FakeReleaseRepository(
        Success(<AppRelease>[_release('0.6.0'), _release('0.5.9')]),
      );

      final result = await CheckForUpdateUseCase(repo)('0.6.0');

      expect(result, isA<Success<AppRelease?>>());
      expect(result.valueOrNull, isNull);
    });

    test('skips the lookup when the current version is not X.Y.Z', () async {
      final repo = _FakeReleaseRepository(
        Success(<AppRelease>[_release('9.0.0')]),
      );

      final result = await CheckForUpdateUseCase(repo)('dev');

      expect(result.valueOrNull, isNull);
      expect(repo.calls, 0);
    });

    test('passes a repository failure through', () async {
      final repo = _FakeReleaseRepository(
        const FailureResult(NetworkFailure('offline')),
      );

      final result = await CheckForUpdateUseCase(repo)('0.6.0');

      expect(result.failureOrNull, isA<NetworkFailure>());
    });
  });
}
