import 'dart:convert';
import 'dart:typed_data';

import 'package:agentic_hive_backend/src/core/failure.dart';
import 'package:agentic_hive_backend/src/core/result.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_mcp_sign_in_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_service.dart';
import 'package:agentic_hive_backend/src/domain/harnesses/harness_skill_service.dart';
import 'package:agentic_hive_backend/src/http/failure_response.dart';
import 'package:agentic_hive_backend/src/http/json_response.dart';
import 'package:agentic_hive_backend/src/http/request_context.dart';
import 'package:agentic_hive_shared/agentic_hive_shared.dart';
import 'package:shelf/shelf.dart';

/// HTTP handlers for `/api/v1/harnesses` endpoints.
final class HarnessesHandler {
  /// Creates a harnesses HTTP handler.
  const new({
    required this._harnessService,
    this._mcpSignInService,
    this._skillService,
  });

  /// Query parameter controlling whether hand-edited skill files are
  /// overwritten during `POST /api/v1/harnesses/<id>/skill/install`.
  static const overwriteModifiedQueryParameter = 'overwriteModified';

  /// Maximum body size accepted for MCP server create/update requests.
  static const int maxMcpServerBodyBytes = 256 * 1024;

  final HarnessService _harnessService;
  final HarnessMcpSignInService? _mcpSignInService;
  final HarnessSkillService? _skillService;

  /// `GET /api/v1/harnesses`: returns the cached list of all harnesses.
  Future<Response> list(Request request) async {
    final result = await _harnessService.listHarnesses();
    return result.fold<Response>(
      onSuccess: (harnesses) =>
          jsonResponse(200, HarnessListResponse(harnesses: harnesses)),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }

  /// `POST /api/v1/harnesses/refresh`: re-runs detection for all harnesses.
  Future<Response> refreshAll(Request request) async {
    final result = await _harnessService.refreshAll();
    return result.fold<Response>(
      onSuccess: (harnesses) =>
          jsonResponse(200, HarnessListResponse(harnesses: harnesses)),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }

  /// `POST /api/v1/harnesses/<id>/refresh`: re-runs detection for one harness.
  Future<Response> refreshOne(Request request, String rawId) async {
    final id = HarnessId.tryParse(rawId);
    if (id == null) {
      return failureResponse(
        request,
        NotFoundFailure('Unknown harness "$rawId".'),
      );
    }
    final result = await _harnessService.refreshOne(id);
    return result.fold<Response>(
      onSuccess: (harness) => jsonResponse(200, harness),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }

  /// `POST /api/v1/harnesses/<id>/mcp/install`: installs or updates the Hive
  /// MCP server in one harness's user config and returns refreshed info.
  Future<Response> installMcp(Request request, String rawId) async {
    final id = HarnessId.tryParse(rawId);
    if (id == null) {
      return failureResponse(
        request,
        NotFoundFailure('Unknown harness "$rawId".'),
      );
    }
    final result = await _harnessService.installMcp(id);
    return result.fold<Response>(
      onSuccess: (harness) => jsonResponse(200, harness),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }

  /// `POST /api/v1/harnesses/<id>/skill/install`: installs or updates the
  /// Agentic Hive skill for one harness and returns refreshed info.
  Future<Response> installSkill(Request request, String rawId) async {
    final id = HarnessId.tryParse(rawId);
    if (id == null) {
      return failureResponse(
        request,
        NotFoundFailure('Unknown harness "$rawId".'),
      );
    }

    final rawFlag =
        request.url.queryParameters[overwriteModifiedQueryParameter];
    final bool overwriteModified;
    switch (rawFlag) {
      case null:
        overwriteModified = false;
      case 'true':
        overwriteModified = true;
      case 'false':
        overwriteModified = false;
      default:
        return failureResponse(
          request,
          const ValidationFailure(
            'overwriteModified must be true or false.',
            details: {'overwriteModified': 'Expected true or false.'},
          ),
        );
    }

    final result = await _harnessService.installSkill(
      id,
      overwriteModified: overwriteModified,
    );
    return result.fold<Response>(
      onSuccess: (harness) => jsonResponse(200, harness),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }

  /// `DELETE /api/v1/harnesses/<id>/skill`: removes the Agentic Hive skill
  /// for one harness (only when owned by Agentic Hive).
  Future<Response> removeSkill(Request request, String rawId) async {
    final id = HarnessId.tryParse(rawId);
    if (id == null) {
      return failureResponse(
        request,
        NotFoundFailure('Unknown harness "$rawId".'),
      );
    }
    final result = await _harnessService.removeSkill(id);
    return result.fold<Response>(
      onSuccess: (harness) => jsonResponse(200, harness),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }

  /// `GET /api/v1/harnesses/<id>/skills`: lists the user's own skills for one
  /// harness.
  Future<Response> listSkills(Request request, String rawId) =>
      _withSkills(request, rawId, (skills, id) => skills.list(id));

  /// `PUT /api/v1/harnesses/<id>/skills/<skillId>`: switches one skill in the
  /// harness's user configuration.
  Future<Response> setSkillEnabled(
    Request request,
    String rawId,
    String skillId,
  ) async {
    final parsed = await _readJson(
      request,
      SetSkillEnabledRequest.fromJson,
      invalidMessage: 'Invalid skill switch request payload.',
    );
    if (parsed.error != null) return parsed.error!;
    return await _withSkills(
      request,
      rawId,
      (skills, id) =>
          skills.setEnabled(id, skillId, enabled: parsed.value!.enabled),
    );
  }

  /// `POST /api/v1/harnesses/<id>/skills/<skillId>/open`: shows the skill's
  /// folder or `SKILL.md` on this computer.
  Future<Response> openSkill(
    Request request,
    String rawId,
    String skillId,
  ) async {
    final parsed = await _readJson(
      request,
      OpenSkillRequest.fromJson,
      invalidMessage: 'Invalid open skill request payload.',
    );
    if (parsed.error != null) return parsed.error!;
    return await _withSkills(
      request,
      rawId,
      (skills, id) async => (await skills.open(
        id,
        skillId,
        parsed.value!.target,
      )).map((_) => const {'opened': true}),
    );
  }

  Future<Response> _withSkills<T extends Object>(
    Request request,
    String rawId,
    Future<Result<T>> Function(HarnessSkillService skills, HarnessId id) action,
  ) async {
    final id = HarnessId.tryParse(rawId);
    if (id == null) {
      return failureResponse(
        request,
        NotFoundFailure('Unknown harness "$rawId".'),
      );
    }
    final skills = _skillService;
    if (skills == null) {
      return failureResponse(
        request,
        const ConflictFailure('Skills are not available.'),
      );
    }
    return (await action(skills, id)).fold<Response>(
      onSuccess: (value) => jsonResponse(200, value),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }

  /// `GET /api/v1/harnesses/<id>/mcp/servers`: lists user-level MCP servers
  /// for one harness with secrets masked.
  Future<Response> listMcpServers(Request request, String rawId) async {
    final id = HarnessId.tryParse(rawId);
    if (id == null) {
      return failureResponse(
        request,
        NotFoundFailure('Unknown harness "$rawId".'),
      );
    }
    final result = await _harnessService.listMcpServers(id);
    return result.fold<Response>(
      onSuccess: (response) => jsonResponse(200, response),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }

  /// `POST /api/v1/harnesses/<id>/mcp/servers`: adds an MCP server to one
  /// harness's user configuration.
  Future<Response> addMcpServer(Request request, String rawId) async {
    final id = HarnessId.tryParse(rawId);
    if (id == null) {
      return failureResponse(
        request,
        NotFoundFailure('Unknown harness "$rawId".'),
      );
    }
    final parsed = await _readSaveMcpServerRequest(request);
    if (parsed.error != null) return parsed.error!;
    final result = await _harnessService.addMcpServer(id, parsed.value!);
    return result.fold<Response>(
      onSuccess: (response) => jsonResponse(201, response),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }

  /// `PUT /api/v1/harnesses/<id>/mcp/servers/<name>`: updates an MCP server
  /// in one harness's user configuration.
  Future<Response> updateMcpServer(
    Request request,
    String rawId,
    String rawName,
  ) async {
    final id = HarnessId.tryParse(rawId);
    if (id == null) {
      return failureResponse(
        request,
        NotFoundFailure('Unknown harness "$rawId".'),
      );
    }
    final name = decodePathSegment(rawName);
    if (name == null) {
      return errorResponse(
        request,
        400,
        code: ApiErrorCode.badRequest,
        message: 'Invalid MCP server name encoding.',
      );
    }
    final parsed = await _readSaveMcpServerRequest(request);
    if (parsed.error != null) return parsed.error!;
    final result = await _harnessService.updateMcpServer(
      id,
      name,
      parsed.value!,
    );
    return result.fold<Response>(
      onSuccess: (response) => jsonResponse(200, response),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }

  /// `DELETE /api/v1/harnesses/<id>/mcp/servers/<name>`: removes an MCP server
  /// from one harness's user configuration.
  Future<Response> removeMcpServer(
    Request request,
    String rawId,
    String rawName,
  ) async {
    final id = HarnessId.tryParse(rawId);
    if (id == null) {
      return failureResponse(
        request,
        NotFoundFailure('Unknown harness "$rawId".'),
      );
    }
    final name = decodePathSegment(rawName);
    if (name == null) {
      return errorResponse(
        request,
        400,
        code: ApiErrorCode.badRequest,
        message: 'Invalid MCP server name encoding.',
      );
    }
    final result = await _harnessService.removeMcpServer(id, name);
    return result.fold<Response>(
      onSuccess: (response) => jsonResponse(200, response),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }

  /// `GET /api/v1/harnesses/<id>/mcp/sign-in`: returns active and latest
  /// completed MCP server sign-in states for one harness.
  Future<Response> listMcpSignInStates(Request request, String rawId) async {
    final id = HarnessId.tryParse(rawId);
    if (id == null) {
      return failureResponse(
        request,
        NotFoundFailure('Unknown harness "$rawId".'),
      );
    }
    final signIn = _mcpSignInService;
    if (signIn == null) {
      return jsonResponse(200, const HarnessMcpSignInListResponse());
    }
    return jsonResponse(
      200,
      HarnessMcpSignInListResponse(sessions: signIn.listStates(id)),
    );
  }

  /// `POST /api/v1/harnesses/<id>/mcp/servers/<name>/sign-in`: starts the
  /// harness CLI's browser sign-in flow asynchronously.
  Future<Response> startMcpSignIn(
    Request request,
    String rawId,
    String rawName,
  ) async {
    final id = HarnessId.tryParse(rawId);
    if (id == null) {
      return failureResponse(
        request,
        NotFoundFailure('Unknown harness "$rawId".'),
      );
    }
    final name = decodePathSegment(rawName);
    if (name == null) {
      return errorResponse(
        request,
        400,
        code: ApiErrorCode.badRequest,
        message: 'Invalid MCP server name encoding.',
      );
    }
    final signIn = _mcpSignInService;
    if (signIn == null) {
      return failureResponse(
        request,
        const ConflictFailure('MCP server sign-in is not available.'),
      );
    }
    final parsed = await _readOptionalStartSignInRequest(request);
    if (parsed.error != null) return parsed.error!;
    final result = await signIn.startSignIn(
      id,
      name,
      chatId: parsed.value?.chatId,
    );
    return result.fold<Response>(
      onSuccess: (state) => jsonResponse(202, state),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }

  /// `POST /api/v1/harnesses/<id>/mcp/servers/<name>/sign-in/cancel`: cancels
  /// an active MCP server sign-in and waits for confirmed process-tree exit.
  Future<Response> cancelMcpSignIn(
    Request request,
    String rawId,
    String rawName,
  ) async {
    final id = HarnessId.tryParse(rawId);
    if (id == null) {
      return failureResponse(
        request,
        NotFoundFailure('Unknown harness "$rawId".'),
      );
    }
    final name = decodePathSegment(rawName);
    if (name == null) {
      return errorResponse(
        request,
        400,
        code: ApiErrorCode.badRequest,
        message: 'Invalid MCP server name encoding.',
      );
    }
    final signIn = _mcpSignInService;
    if (signIn == null) {
      return failureResponse(
        request,
        const ConflictFailure('MCP server sign-in is not available.'),
      );
    }
    final result = await signIn.cancelSignIn(id, name);
    return result.fold<Response>(
      onSuccess: (state) => jsonResponse(200, state),
      onFailure: (failure) => failureResponse(request, failure),
    );
  }

  Future<({StartMcpSignInRequest? value, Response? error})>
  _readOptionalStartSignInRequest(Request request) async {
    final contentLength = request.contentLength;
    if (contentLength != null && contentLength > maxMcpServerBodyBytes) {
      return (
        value: null,
        error: errorResponse(
          request,
          400,
          code: ApiErrorCode.badRequest,
          message: 'Request body exceeds $maxMcpServerBodyBytes bytes.',
        ),
      );
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in request.read()) {
      if (builder.length + chunk.length > maxMcpServerBodyBytes) {
        return (
          value: null,
          error: errorResponse(
            request,
            400,
            code: ApiErrorCode.badRequest,
            message: 'Request body exceeds $maxMcpServerBodyBytes bytes.',
          ),
        );
      }
      builder.add(chunk);
    }
    final bytes = builder.takeBytes();
    if (bytes.isEmpty) {
      return (value: const StartMcpSignInRequest(), error: null);
    }
    final String raw;
    try {
      raw = utf8.decode(bytes);
    } on FormatException {
      return (
        value: null,
        error: errorResponse(
          request,
          400,
          code: ApiErrorCode.badRequest,
          message: 'Request body must be valid UTF-8 JSON.',
        ),
      );
    }
    if (raw.trim().isEmpty) {
      return (value: const StartMcpSignInRequest(), error: null);
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) {
        return (
          value: null,
          error: errorResponse(
            request,
            400,
            code: ApiErrorCode.badRequest,
            message: 'Request body must be a JSON object.',
          ),
        );
      }
      return (value: StartMcpSignInRequest.fromJson(decoded), error: null);
    } on FormatException {
      return (
        value: null,
        error: errorResponse(
          request,
          400,
          code: ApiErrorCode.badRequest,
          message: 'Invalid MCP sign-in request payload.',
        ),
      );
    }
  }

  Future<({SaveMcpServerRequest? value, Response? error})>
  _readSaveMcpServerRequest(Request request) => _readJson(
    request,
    SaveMcpServerRequest.fromJson,
    invalidMessage: 'Invalid MCP server request payload.',
  );

  Future<({T? value, Response? error})> _readJson<T extends Object>(
    Request request,
    T Function(JsonMap) fromJson, {
    required String invalidMessage,
  }) async {
    final contentLength = request.contentLength;
    if (contentLength != null && contentLength > maxMcpServerBodyBytes) {
      return (
        value: null,
        error: errorResponse(
          request,
          400,
          code: ApiErrorCode.badRequest,
          message: 'Request body exceeds $maxMcpServerBodyBytes bytes.',
        ),
      );
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in request.read()) {
      if (builder.length + chunk.length > maxMcpServerBodyBytes) {
        return (
          value: null,
          error: errorResponse(
            request,
            400,
            code: ApiErrorCode.badRequest,
            message: 'Request body exceeds $maxMcpServerBodyBytes bytes.',
          ),
        );
      }
      builder.add(chunk);
    }
    final String raw;
    try {
      raw = utf8.decode(builder.takeBytes());
    } on FormatException {
      return (
        value: null,
        error: errorResponse(
          request,
          400,
          code: ApiErrorCode.badRequest,
          message: 'Request body must be valid UTF-8 JSON.',
        ),
      );
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) {
        return (
          value: null,
          error: errorResponse(
            request,
            400,
            code: ApiErrorCode.badRequest,
            message: 'Request body must be a JSON object.',
          ),
        );
      }
      return (value: fromJson(decoded), error: null);
    } on FormatException {
      return (
        value: null,
        error: errorResponse(
          request,
          400,
          code: ApiErrorCode.badRequest,
          message: invalidMessage,
        ),
      );
    }
  }
}
