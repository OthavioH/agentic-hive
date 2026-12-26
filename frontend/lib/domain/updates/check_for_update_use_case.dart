import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/updates/app_release.dart';
import 'package:agentic_hive_frontend/domain/updates/release_repository.dart';

/// Finds a published release newer than the running app.
final class CheckForUpdateUseCase {
  /// Creates a [CheckForUpdateUseCase].
  const new(this._repository);

  final ReleaseRepository _repository;

  static final RegExp _versionPattern = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)$');

  /// Returns the newest release whose version is greater than
  /// [currentVersion], or `null` when the app is up to date or
  /// [currentVersion] is not `X.Y.Z`.
  Future<Result<AppRelease?>> call(String currentVersion) async {
    final current = _parse(currentVersion);
    if (current == null) return const Success<AppRelease?>(null);

    final result = await _repository.listReleases();
    return result.map((releases) {
      AppRelease? newest;
      var newestVersion = current;
      for (final release in releases) {
        final version = _parse(release.version);
        if (version != null && _compare(version, newestVersion) > 0) {
          newest = release;
          newestVersion = version;
        }
      }
      return newest;
    });
  }

  static List<int>? _parse(String raw) {
    final match = _versionPattern.firstMatch(raw.trim());
    if (match == null) return null;
    return <int>[for (var i = 1; i <= 3; i++) int.parse(match.group(i)!)];
  }

  static int _compare(List<int> a, List<int> b) {
    for (var i = 0; i < 3; i++) {
      if (a[i] != b[i]) return a[i].compareTo(b[i]);
    }
    return 0;
  }
}
