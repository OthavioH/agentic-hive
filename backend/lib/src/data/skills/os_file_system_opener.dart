import 'dart:io';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/skills/file_system_opener.dart';
import 'package:path/path.dart' as p;

/// Starts an executable detached; replaced in tests.
typedef DetachedLauncher = Future<void> Function(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
});

Future<void> _launchDetached(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
}) => Process.start(
  executable,
  arguments,
  workingDirectory: workingDirectory,
  mode: ProcessStartMode.detached,
);

/// Creates the [FileSystemOpener] for [operatingSystem] (a value of
/// `Platform.operatingSystem`).
FileSystemOpener fileSystemOpenerFor(
  String operatingSystem, {
  Map<String, String> environment = const {},
  DetachedLauncher launch = _launchDetached,
}) => switch (operatingSystem) {
  'windows' => WindowsFileSystemOpener(
    systemRoot: environment['SystemRoot'] ?? r'C:\Windows',
    launch: launch,
  ),
  'linux' => LinuxFileSystemOpener(launch: launch),
  'macos' => MacOSFileSystemOpener(launch: launch),
  _ => throw UnsupportedError('Unsupported platform: $operatingSystem'),
};

/// The [FileSystemOpener] of the running process.
FileSystemOpener currentFileSystemOpener() => fileSystemOpenerFor(
  Platform.operatingSystem,
  environment: Platform.environment,
);

/// Windows: Explorer for folders and Notepad for files.
///
/// Notepad only displays text, while the file association of `.md` could be
/// any program. System programs start by full path so that a file planted in
/// the working directory is never picked up.
final class WindowsFileSystemOpener implements FileSystemOpener {
  /// Creates a [WindowsFileSystemOpener].
  const new({required this._systemRoot, required this._launch});

  final String _systemRoot;
  final DetachedLauncher _launch;

  @override
  Future<Result<void>> openContainingFolder(String filePath) => _guard(
    // Explorer splits its command line at commas, so the folder goes in as the
    // working directory instead of as an argument.
    () => _launch(p.windows.join(_systemRoot, 'explorer.exe'), const <String>[
      '.',
    ], workingDirectory: p.windows.dirname(filePath)),
  );

  @override
  Future<Result<void>> openTextFile(String filePath) => _guard(
    () => _launch(
      p.windows.join(_systemRoot, 'System32', 'notepad.exe'),
      <String>[filePath],
    ),
  );
}

/// Linux: `xdg-open`.
final class LinuxFileSystemOpener implements FileSystemOpener {
  /// Creates a [LinuxFileSystemOpener].
  const new({required this._launch});

  final DetachedLauncher _launch;

  @override
  Future<Result<void>> openContainingFolder(String filePath) =>
      _guard(() => _launch('xdg-open', <String>[p.posix.dirname(filePath)]));

  @override
  Future<Result<void>> openTextFile(String filePath) =>
      _guard(() => _launch('xdg-open', <String>[filePath]));
}

/// macOS: `open`, limited to revealing the file in Finder and to the default
/// text editor. A plain `open <folder>` would launch a folder named `*.app`.
final class MacOSFileSystemOpener implements FileSystemOpener {
  /// Creates a [MacOSFileSystemOpener].
  const new({required this._launch});

  final DetachedLauncher _launch;

  @override
  Future<Result<void>> openContainingFolder(String filePath) =>
      _guard(() => _launch('/usr/bin/open', <String>['-R', filePath]));

  @override
  Future<Result<void>> openTextFile(String filePath) =>
      _guard(() => _launch('/usr/bin/open', <String>['-t', filePath]));
}

Future<Result<void>> _guard(Future<void> Function() launch) async {
  try {
    await launch();
    return const Success<void>(null);
  } on ProcessException catch (e) {
    return FailureResult(
      UnexpectedFailure('Could not open it: ${e.message}', cause: e),
    );
  }
}
