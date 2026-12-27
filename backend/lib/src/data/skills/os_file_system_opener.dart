import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/skills/file_system_opener.dart';

/// Creates the [FileSystemOpener] for [operatingSystem] (a value of
/// `Platform.operatingSystem`).
FileSystemOpener fileSystemOpenerFor(String operatingSystem) =>
    switch (operatingSystem) {
      'windows' => const WindowsFileSystemOpener(),
      'linux' => const LinuxFileSystemOpener(),
      'macos' => const MacOSFileSystemOpener(),
      _ => throw UnsupportedError('Unsupported platform: $operatingSystem'),
    };

/// The [FileSystemOpener] of the running process.
FileSystemOpener currentFileSystemOpener() =>
    fileSystemOpenerFor(Platform.operatingSystem);

/// Windows implementation using `explorer.exe` for folders and
/// `rundll32.exe url.dll,FileProtocolHandler` for files without a shell.
final class WindowsFileSystemOpener implements FileSystemOpener {
  /// Creates a [WindowsFileSystemOpener].
  const new();

  @override
  Future<Result<void>> openFolder(String directoryPath) =>
      _launchDetached('explorer.exe', <String>[directoryPath]);

  @override
  Future<Result<void>> openFile(String filePath) => _launchDetached(
    'rundll32.exe',
    <String>['url.dll,FileProtocolHandler', filePath],
  );
}

/// Linux implementation using `xdg-open` without a shell.
final class LinuxFileSystemOpener implements FileSystemOpener {
  /// Creates a [LinuxFileSystemOpener].
  const new();

  @override
  Future<Result<void>> openFolder(String directoryPath) =>
      _launchDetached('xdg-open', <String>[directoryPath]);

  @override
  Future<Result<void>> openFile(String filePath) =>
      _launchDetached('xdg-open', <String>[filePath]);
}

/// macOS implementation using `open` without a shell.
final class MacOSFileSystemOpener implements FileSystemOpener {
  /// Creates a [MacOSFileSystemOpener].
  const new();

  @override
  Future<Result<void>> openFolder(String directoryPath) =>
      _launchDetached('open', <String>[directoryPath]);

  @override
  Future<Result<void>> openFile(String filePath) =>
      _launchDetached('open', <String>[filePath]);
}

Future<Result<void>> _launchDetached(
  String executable,
  List<String> arguments,
) async {
  try {
    await Process.start(
      executable,
      arguments,
      mode: ProcessStartMode.detached,
    );
    return const Success<void>(null);
  } on ProcessException catch (e) {
    return FailureResult(
      UnexpectedFailure('Failed to open path: ${e.message}', cause: e),
    );
  } on FileSystemException catch (e) {
    return FailureResult(
      UnexpectedFailure('Failed to open path: ${e.message}', cause: e),
    );
  }
}
