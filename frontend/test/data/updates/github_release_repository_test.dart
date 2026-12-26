import 'dart:convert';

import 'package:agentic_hive_frontend/data/updates/github_release_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseGitHubReleases', () {
    test('keeps published releases and pre-releases, strips the v', () {
      final releases = parseGitHubReleases(
        jsonEncode(<Object?>[
          <String, Object?>{
            'tag_name': 'v0.7.0',
            'html_url':
                'https://github.com/OthavioH/agentic-hive/releases/tag/v0.7.0',
            'draft': false,
            'prerelease': true,
          },
          <String, Object?>{
            'tag_name': 'v0.6.0',
            'html_url':
                'https://github.com/OthavioH/agentic-hive/releases/tag/v0.6.0',
            'draft': false,
            'prerelease': false,
          },
        ]),
      );

      expect(releases.map((r) => r.version), <String>['0.7.0', '0.6.0']);
      expect(
        releases.first.url.toString(),
        'https://github.com/OthavioH/agentic-hive/releases/tag/v0.7.0',
      );
    });

    test('skips drafts, malformed entries and non-GitHub links', () {
      final releases = parseGitHubReleases(
        jsonEncode(<Object?>[
          <String, Object?>{
            'tag_name': 'v0.8.0',
            'html_url': 'https://github.com/o/r/releases/tag/v0.8.0',
            'draft': true,
          },
          <String, Object?>{
            'tag_name': 'v0.9.0',
            'html_url': 'https://evil.example/releases/v0.9.0',
            'draft': false,
          },
          <String, Object?>{
            'tag_name': 'v1.0.0',
            'html_url': 'http://github.com/o/r/releases/tag/v1.0.0',
            'draft': false,
          },
          <String, Object?>{'tag_name': 'v1.1.0', 'draft': false},
          'not an object',
        ]),
      );

      expect(releases, isEmpty);
    });

    test('keeps only assets that download from GitHub', () {
      final releases = parseGitHubReleases(
        jsonEncode(<Object?>[
          <String, Object?>{
            'tag_name': 'v0.7.0',
            'html_url': 'https://github.com/o/r/releases/tag/v0.7.0',
            'draft': false,
            'assets': <Object?>[
              <String, Object?>{
                'name': 'agentic-hive-0.7.0-linux-x64.deb',
                'browser_download_url':
                    'https://github.com/o/r/releases/download/v0.7.0/'
                    'agentic-hive-0.7.0-linux-x64.deb',
              },
              <String, Object?>{
                'name': 'evil.deb',
                'browser_download_url': 'https://evil.example/evil.deb',
              },
              <String, Object?>{'name': 'no-url.deb'},
            ],
          },
        ]),
      );

      expect(releases.single.assets.keys, <String>[
        'agentic-hive-0.7.0-linux-x64.deb',
      ]);
    });

    test('throws FormatException when the body is not a list', () {
      expect(
        () => parseGitHubReleases('{"message": "rate limited"}'),
        throwsFormatException,
      );
    });
  });
}
