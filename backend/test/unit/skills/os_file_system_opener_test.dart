import 'dart:io';

import 'package:agentic_hive_backend/src/data/skills/os_file_system_opener.dart';
import 'package:agentic_hive_backend/src/domain/skills/file_system_opener.dart';
import 'package:test/test.dart';

void main() {
  late List<List<Object?>> launches;
  setUp(() => launches = []);

  FileSystemOpener opener(String os) => fileSystemOpenerFor(
    os,
    environment: const {'SystemRoot': r'D:\Windows'},
    launch: (executable, arguments, {workingDirectory}) async =>
        launches.add([executable, arguments, workingDirectory]),
  );

  test('Windows opens odd paths with system programs only', () async {
    const file = r'C:\my, skills\a & b\SKILL.md';
    await opener('windows').openContainingFolder(file);
    await opener('windows').openTextFile(file);
    expect(launches, [
      [
        r'D:\Windows\explorer.exe',
        ['.'],
        r'C:\my, skills\a & b',
      ],
      [
        r'D:\Windows\System32\notepad.exe',
        [file],
        null,
      ],
    ]);
  });

  test('Linux and macOS pass the path as one argument', () async {
    const file = '/my, skills/x.app/SKILL.md';
    for (final os in ['linux', 'macos']) {
      await opener(os).openContainingFolder(file);
      await opener(os).openTextFile(file);
    }
    expect(launches, [
      [
        'xdg-open',
        ['/my, skills/x.app'],
        null,
      ],
      [
        'xdg-open',
        [file],
        null,
      ],
      [
        '/usr/bin/open',
        ['-R', file],
        null,
      ],
      [
        '/usr/bin/open',
        ['-t', file],
        null,
      ],
    ]);
  });

  test('a program that cannot start is a failure', () async {
    final result = await fileSystemOpenerFor(
      'linux',
      launch: (executable, arguments, {workingDirectory}) =>
          throw ProcessException(executable, arguments, 'missing'),
    ).openTextFile('/a/SKILL.md');
    expect(result.isFailure, isTrue);
  });
}
