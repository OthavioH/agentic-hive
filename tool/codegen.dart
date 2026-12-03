import 'dart:io';

Future<void> main() async {
  const steps = <_CodegenStep>[
    _CodegenStep(
      label: 'flutter pub get (workspace root)',
      executable: 'flutter',
      arguments: ['pub', 'get'],
    ),
    _CodegenStep(
      label: 'flutter gen-l10n (frontend)',
      executable: 'flutter',
      arguments: ['gen-l10n'],
      workingDirectory: 'frontend',
    ),
    // --workspace builds every package of the workspace in one process; it
    // runs from shared/ only because the root does not depend on build_runner.
    _CodegenStep(
      label: 'build_runner (whole workspace)',
      executable: 'dart',
      arguments: [
        'run',
        'build_runner',
        'build',
        '--workspace',
        '--delete-conflicting-outputs',
      ],
      workingDirectory: 'shared',
    ),
  ];

  for (final step in steps) {
    final result = await Process.run(
      step.executable,
      step.arguments,
      workingDirectory: step.workingDirectory,
      runInShell: Platform.isWindows,
    );
    final code = result.exitCode;
    if (code == 0) {
      stdout.writeln('==> ${step.label}: ok');
    } else {
      stdout
        ..writeln('==> ${step.label}')
        ..write('${result.stdout}${result.stderr}');
      stderr.writeln('Step "${step.label}" failed with exit code $code.');
      exit(code);
    }
  }

  stdout.writeln('Codegen completed successfully.');
}

final class _CodegenStep {
  const new({
    required this.label,
    required this.executable,
    required this.arguments,
    this.workingDirectory,
  });

  final String label;
  final String executable;
  final List<String> arguments;
  final String? workingDirectory;
}
