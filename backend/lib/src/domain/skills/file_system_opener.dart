import 'package:agentic_hive_backend/src/core/result.dart';

/// Opens local folders and files with the operating system's default handler.
///
/// Implementations never invoke a shell and pass the path as a standalone
/// argument (ADR 0012).
abstract interface class FileSystemOpener {
  /// Opens [directoryPath] in the OS file manager.
  Future<Result<void>> openFolder(String directoryPath);

  /// Opens [filePath] in the OS default application for that file.
  Future<Result<void>> openFile(String filePath);
}
