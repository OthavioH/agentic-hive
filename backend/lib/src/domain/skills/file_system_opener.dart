import 'package:agentic_hive_backend/src/core/result.dart';

/// Shows local text files to the user with the operating system's own tools.
///
/// Implementations never go through a shell and never run the file, whatever
/// it or its folder is called (ADR 0012).
abstract interface class FileSystemOpener {
  /// Shows the folder that holds [filePath] in the file manager.
  Future<Result<void>> openContainingFolder(String filePath);

  /// Opens [filePath] in a text editor.
  Future<Result<void>> openTextFile(String filePath);
}
