import 'dart:convert';
import 'dart:io';

import 'package:agentic_hive_frontend/core/result/result.dart';
import 'package:agentic_hive_frontend/domain/updates/app_release.dart';
import 'package:agentic_hive_frontend/domain/updates/release_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'github_release_repository.g.dart';

/// [ReleaseRepository] reading the GitHub Releases of the project.
///
/// Uses the releases list, not `/releases/latest`, because that endpoint
/// skips pre-releases.
final class GitHubReleaseRepository implements ReleaseRepository {
  /// Creates a [GitHubReleaseRepository].
  new({HttpClient Function()? clientFactory})
    : _clientFactory = clientFactory ?? HttpClient.new;

  static final Uri _releasesUri = Uri.https(
    'api.github.com',
    '/repos/OthavioH/agentic-hive/releases',
    <String, String>{'per_page': '20'},
  );

  static const int _timeoutSeconds = 10;
  static const Duration _timeout = Duration(seconds: _timeoutSeconds);

  final HttpClient Function() _clientFactory;

  @override
  Future<Result<List<AppRelease>>> listReleases() async {
    final client = _clientFactory()..connectionTimeout = _timeout;
    try {
      final request = await client.getUrl(_releasesUri).timeout(_timeout);
      request.headers
        ..set(HttpHeaders.acceptHeader, 'application/vnd.github+json')
        // GitHub rejects API requests without a User-Agent.
        ..set(HttpHeaders.userAgentHeader, 'agentic-hive');
      final response = await request.close().timeout(_timeout);
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_timeout);
      if (response.statusCode != HttpStatus.ok) {
        return FailureResult(
          NetworkFailure('GitHub answered HTTP ${response.statusCode}.'),
        );
      }
      return Success(parseGitHubReleases(body));
    } on Object catch (error) {
      return FailureResult(
        NetworkFailure('Could not read releases from GitHub.', cause: error),
      );
    } finally {
      client.close(force: true);
    }
  }
}

/// Parses a GitHub releases list [body], skipping drafts and entries whose
/// page is not an `https://github.com/` URL, and keeping only assets that
/// download from `https://github.com/`.
///
/// Throws a [FormatException] when [body] is not a JSON list.
List<AppRelease> parseGitHubReleases(String body) {
  final decoded = jsonDecode(body);
  if (decoded is! List<Object?>) {
    throw const FormatException('GitHub releases response is not a list.');
  }
  return <AppRelease>[
    for (final entry in decoded)
      if (entry case <String, Object?>{
        'tag_name': final String tag,
        'html_url': final String page,
        'draft': false,
      })
        if (_githubUrl(page) case final Uri url)
          AppRelease(
            version: tag.startsWith('v') ? tag.substring(1) : tag,
            url: url,
            assets: _assets(entry['assets']),
          ),
  ];
}

Map<String, Uri> _assets(Object? raw) => <String, Uri>{
  if (raw is List<Object?>)
    for (final asset in raw)
      if (asset case <String, Object?>{
        'name': final String name,
        'browser_download_url': final String download,
      })
        if (_githubUrl(download) case final Uri url) name: url,
};

// Pages are opened in the browser and downloads go into a shell command, so
// only GitHub https links are trusted.
Uri? _githubUrl(String raw) {
  final url = Uri.tryParse(raw);
  if (url == null || url.scheme != 'https' || url.host != 'github.com') {
    return null;
  }
  return url;
}

/// Provides the [ReleaseRepository].
@Riverpod(keepAlive: true)
ReleaseRepository releaseRepository(Ref ref) => GitHubReleaseRepository();
