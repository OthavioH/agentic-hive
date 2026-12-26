import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/updates/app_release.dart';

/// Source of the published releases of Agentic Hive.
abstract interface class ReleaseRepository {
  /// Lists the published releases (pre-releases included, drafts excluded).
  Future<Result<List<AppRelease>>> listReleases();
}
