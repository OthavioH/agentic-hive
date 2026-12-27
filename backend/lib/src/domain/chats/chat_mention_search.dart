import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';

/// Searches files and folders inside a chat's working directory for `@`
/// mentions.
///
/// Implementations must never return entries outside the requested folder,
/// including through symbolic links, and must exclude git-ignored paths when
/// the folder is inside a git repository.
abstract interface class ChatMentionSearch {
  /// Default maximum number of results returned per search.
  static const int defaultLimit = 50;

  /// Hard upper bound on results returned per search.
  static const int maxLimit = 200;

  /// Searches [folderPath] for files and folders matching [query], returning
  /// at most [limit] ranked candidates.
  Future<Result<ChatMentionsResponse>> searchFolder(
    String folderPath, {
    String query = '',
    int limit = defaultLimit,
  });
}

/// Scores how well [haystack] (with basename [label]) matches a lowercase
/// [query], returning `null` when it does not match. Lower scores rank first.
int? scoreMentionMatch({
  required String haystack,
  required String label,
  required String query,
}) {
  if (query.isEmpty) return 0;
  final lowerLabel = label.toLowerCase();
  final lowerPath = haystack.toLowerCase();
  if (lowerLabel == query) return 0;
  if (lowerLabel.startsWith(query)) return 1;
  if (lowerPath.startsWith(query)) return 2;
  if (lowerLabel.contains(query)) return 3;
  if (lowerPath.contains(query)) return 4;
  if (_isSubsequence(query, lowerPath)) return 5;
  return null;
}

bool _isSubsequence(String needle, String haystack) {
  var ni = 0;
  for (var hi = 0; hi < haystack.length && ni < needle.length; hi++) {
    if (haystack.codeUnitAt(hi) == needle.codeUnitAt(ni)) {
      ni++;
    }
  }
  return ni == needle.length;
}
