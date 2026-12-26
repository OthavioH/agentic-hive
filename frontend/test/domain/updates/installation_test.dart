import 'package:agentic_hive_frontend/domain/updates/app_release.dart';
import 'package:agentic_hive_frontend/domain/updates/installation.dart';
import 'package:flutter_test/flutter_test.dart';

AppRelease _releaseWith(Map<String, String> assets) => AppRelease(
  version: '0.7.0',
  url: Uri.parse('https://github.com/o/r/releases/tag/v0.7.0'),
  assets: <String, Uri>{
    for (final MapEntry(:key, :value) in assets.entries) key: Uri.parse(value),
  },
);

void main() {
  group('DebInstallation', () {
    test('downloads the .deb asset and installs it with apt', () {
      final command = const DebInstallation().upgradeCommand(
        _releaseWith(<String, String>{
          'agentic-hive-0.7.0-windows-x64-setup.exe':
              'https://github.com/a.exe',
          'agentic-hive-0.7.0-linux-x64.deb': 'https://github.com/b.deb',
        }),
      );

      expect(
        command,
        "wget -O agentic-hive-0.7.0-linux-x64.deb 'https://github.com/b.deb' "
        '&& sudo apt install ./agentic-hive-0.7.0-linux-x64.deb',
      );
    });

    test('gives no command without a .deb asset', () {
      expect(
        const DebInstallation().upgradeCommand(
          _releaseWith(<String, String>{
            'agentic-hive-0.7.0-linux-x64.tar.gz': 'https://github.com/a.tgz',
          }),
        ),
        isNull,
      );
    });

    test('rejects asset names with shell syntax', () {
      expect(
        const DebInstallation().upgradeCommand(
          _releaseWith(<String, String>{
            r'x;rm -rf $HOME-linux-x64.deb': 'https://github.com/b.deb',
          }),
        ),
        isNull,
      );
    });
  });

  test('ManualInstallation has no upgrade command', () {
    expect(
      const ManualInstallation().upgradeCommand(_releaseWith(const {})),
      isNull,
    );
  });
}
