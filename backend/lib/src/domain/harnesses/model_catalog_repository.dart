import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// How a [SavedModelCatalog] was obtained (ADR 0045).
enum ModelCatalogSource {
  /// Listed directly from the harness CLI/files without starting ACP.
  native,

  /// Probed over ACP (`initialize`, `newSession`, `setConfigOption`).
  acp,

  /// Observed from a live chat/run session.
  session,
}

/// File metadata of the harness executable used when a catalog was listed.
final class ExecutableFingerprint {
  /// Creates an executable fingerprint.
  const new({required this.path, required this.modifiedAt, required this.size});

  /// Resolved path to the executable.
  final String path;

  /// Last-modified timestamp in UTC.
  final DateTime modifiedAt;

  /// File size in bytes.
  final int size;
}

/// A persisted [ModelCatalog] along with provenance and freshness metadata.
final class SavedModelCatalog {
  /// Creates a saved model catalog record.
  const new({
    required this.catalog,
    required this.source,
    required this.listedAt,
    required this.fingerprint,
  });

  /// The saved catalog.
  final ModelCatalog catalog;

  /// How the catalog was listed.
  final ModelCatalogSource source;

  /// UTC timestamp when the listing completed.
  final DateTime listedAt;

  /// Executable fingerprint at listing time, or null when unavailable.
  final ExecutableFingerprint? fingerprint;
}

/// Persistence contract for saved [ModelCatalog]s per harness node type.
abstract interface class ModelCatalogRepository {
  /// Loads the saved catalog for [nodeType], or null when none exists.
  Future<Result<SavedModelCatalog?>> find(String nodeType);

  /// Inserts or replaces the saved catalog for [SavedModelCatalog.catalog].
  Future<Result<void>> save(SavedModelCatalog saved);
}
