import 'dart:convert';

import 'package:shelf/shelf.dart';

/// Key of the request id in `Request.context`.
const requestIdContextKey = 'agentic_hive.request_id';

/// Header that carries the request id back to the client.
const requestIdHeader = 'x-request-id';

/// The id assigned by the request id middleware, if it ran.
String? requestIdOf(Request request) =>
    request.context[requestIdContextKey] as String?;

/// Percent-decodes one UTF-8 URL path segment, returning `null` on invalid
/// encoding.
String? decodePathSegment(String raw) {
  final bytes = <int>[];
  for (var i = 0; i < raw.length; i++) {
    final code = raw.codeUnitAt(i);
    if (code == 0x25) {
      if (i + 2 >= raw.length) return null;
      final value = int.tryParse(raw.substring(i + 1, i + 3), radix: 16);
      if (value == null) return null;
      bytes.add(value);
      i += 2;
    } else if (code <= 0x7F) {
      bytes.add(code);
    } else {
      bytes.addAll(utf8.encode(raw[i]));
    }
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return null;
  }
}
